#!/usr/bin/env python3
"""
AMIE Multi-Paradigm Neural Architectures for Fair Competition & Ablation.

Implements:
  1. GRUFlashbackNet: Recurrent mobility baseline (GRU + Flashback spatiotemporal
     attention weighting over hidden states + Repeat-Explore Dual Head).
  2. AMIEAttentiveNP: Our original AMIE Neural Architecture combining:
     - Shared Shanghai Metro 415-station Graph-Informed Embedding Table
     - Incremental O(1) Event Encoder
     - Gradient-Free Personal Latent User State z_user (Attentive Neural Process /
       DeepSets exponentially-decayed latent prototype — ZERO on-device backprop!)
     - Single-Query Weight-Tied Looped Cross-Attention conditioned on (q0, z_user)
     - Explicit REPEAT–EXPLORE Dual Prediction Head:
         * P_repeat(s): strictly over visited personal stations via pointer attention
         * P_explore(s): strictly over UNVISITED Shanghai stations via graph+z_user
         * Calibrated Repeat Probability Gate r in [0, 1] (0 at N=0)
         * P(s) = r * P_repeat(s) + (1 - r) * P_explore(s)
     - Offline-Only JEPA + LeJEPA-inspired Isotropic Variance Regularization (SIGReg):
         * Latent predictor predicts stop-grad EMA target station representation
         * DISCARDED completely at deployment (0 extra bytes, 0 extra FLOPs!)
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Dict, List, Optional

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from features_v3 import MEM_FEAT_DIM, NONE_STATION, QUERY_FEAT_DIM, REL_BIAS_DIM
from model_v3 import RMSNorm


@dataclass
class AMIEConfig:
    arch: str = "amie_anp"          # "amie_anp" or "gru_flashback"
    n_stations: int = 415
    graph_feat_dim: int = 32
    d_model: int = 48
    n_heads: int = 4
    ff_dim: int = 96
    n_loops: int = 2
    dropout: float = 0.15
    use_jepa: bool = True           # Offline-only JEPA + SIGReg auxiliary training objective
    use_user_latent: bool = True    # Gradient-free DeepSets/ANP personal latent z_user
    use_repeat_explore: bool = True # Explicit orthogonal Repeat vs Explore heads


def sigreg_isotropic_loss(z: torch.Tensor) -> torch.Tensor:
    """
    Lightweight LeJEPA-inspired isotropic covariance regularizer (VICReg/SIGReg family):
    encourages unit variance per latent dimension and low off-diagonal correlation
    so JEPA latent representations never collapse. Offline training only!
    """
    if z.size(0) < 4:
        return torch.zeros((), device=z.device, dtype=z.dtype)
    zc = z - z.mean(dim=0, keepdim=True)
    std = torch.sqrt(zc.var(dim=0, unbiased=False) + 1e-4)
    var_loss = F.relu(1.0 - std).mean()
    cov = (zc.t() @ zc) / max(1, z.size(0) - 1)
    d = cov.size(0)
    off_diag = cov - torch.diag(torch.diag(cov))
    cov_loss = (off_diag.pow(2).sum()) / max(1, d * (d - 1))
    return var_loss + 0.1 * cov_loss


class AMIEAttentiveNP(nn.Module):
    """
    AMIE Gradient-Free Meta-Trained Attentive Neural Process + Repeat-Explore Dual Head
    with optional offline-only JEPA + SIGReg auxiliary supervision.
    """

    def __init__(self, cfg: AMIEConfig, graph_features: np.ndarray):
        super().__init__()
        self.cfg = cfg
        d = cfg.d_model
        H = cfg.n_heads
        assert d % H == 0
        self.head_dim = d // H

        self.register_buffer("graph_features", torch.tensor(graph_features, dtype=torch.float32))

        # Shared Graph-Informed Station Representation (baked into 416 x d table on export!)
        self.station_id_emb = nn.Embedding(cfg.n_stations + 1, d)
        nn.init.normal_(self.station_id_emb.weight, mean=0.0, std=0.06)
        with torch.no_grad():
            self.station_id_emb.weight[NONE_STATION].zero_()
        self.graph_mlp = nn.Sequential(
            nn.Linear(cfg.graph_feat_dim, d),
            nn.SiLU(),
            nn.Linear(d, d),
        )
        self.station_norm = RMSNorm(d)

        # Shared Query & Episodic Event Encoders
        self.q_feat_proj = nn.Linear(QUERY_FEAT_DIM, d)
        self.q_origin_proj = nn.Linear(d, d, bias=False)
        self.q_last_proj = nn.Linear(d, d, bias=False)

        self.m_feat_proj = nn.Linear(MEM_FEAT_DIM, d)
        self.m_label_proj = nn.Linear(d, d, bias=False)
        self.m_other_proj = nn.Linear(d, d, bias=False)

        # Gradient-Free Personal Latent User State Encoder (ANP / DeepSets prototype z_user)
        self.user_proj = nn.Linear(d, d)
        self.user_norm = RMSNorm(d)
        self.user_to_q = nn.Linear(d, d, bias=False)

        # Single-Query Weight-Tied Looped Cross-Attention Block
        self.norm_q = RMSNorm(d)
        self.norm_ff = RMSNorm(d)
        self.wq = nn.Linear(d, d, bias=False)
        self.wk = nn.Linear(d, d, bias=False)
        self.wv = nn.Linear(d, d, bias=False)
        self.wo = nn.Linear(d, d, bias=False)
        self.w_up = nn.Linear(d, cfg.ff_dim, bias=False)
        self.w_down = nn.Linear(cfg.ff_dim, d, bias=False)

        self.step_emb = nn.Parameter(torch.randn(cfg.n_loops, d) * 0.03)
        alpha_in = torch.full((cfg.n_loops,), 0.45)
        alpha_in[0] = 0.0
        self.loop_input_alpha = nn.Parameter(alpha_in)
        self.loop_res_gain = nn.Parameter(torch.full((cfg.n_loops,), 1.0 / math.sqrt(max(1, cfg.n_loops))))
        self.rel_bias = nn.Parameter(torch.zeros(H, REL_BIAS_DIM))

        # Repeat-Explore Dual Prediction Head
        self.norm_out = RMSNorm(d)
        self.w_explore = nn.Linear(d, d, bias=False)
        self.w_explore_user = nn.Linear(d, d, bias=False)
        self.station_bias = nn.Parameter(torch.zeros(cfg.n_stations))
        self.same_line_scale = nn.Parameter(torch.tensor(0.65))

        self.w_repeat = nn.Linear(d, d, bias=False)
        self.repeat_log_temp = nn.Parameter(torch.tensor(math.log(1.35)))

        # Repeat Probability Gate r = P(repeat | h, z_user, summary_stats)
        self.gate_h = nn.Linear(d, 1)
        self.gate_user = nn.Linear(d, 1, bias=False)
        self.gate_stats = nn.Linear(4, 1, bias=False)
        nn.init.constant_(self.gate_h.bias, -0.1)

        # Calibrated temperature scalar for final logits/probs
        self.drop = nn.Dropout(cfg.dropout)

        # OFFLINE-ONLY JEPA Latent Predictor (DISCARDED at export -> 0 deploy cost!)
        if cfg.use_jepa:
            self.jepa_predictor = nn.Sequential(
                nn.Linear(d, d),
                nn.SiLU(),
                nn.Linear(d, d),
            )
        else:
            self.jepa_predictor = None

    def station_table(self) -> torch.Tensor:
        emb = self.station_id_emb.weight + self.graph_mlp(self.graph_features)
        table = self.station_norm(emb)
        mask = torch.ones((self.cfg.n_stations + 1, 1), device=table.device, dtype=table.dtype)
        mask[NONE_STATION] = 0.0
        return table * mask

    def deploy_parameter_count(self) -> int:
        """Exact parameter count deployed on-device (excludes offline-only JEPA head)."""
        jepa_p = sum(p.numel() for p in self.jepa_predictor.parameters()) if self.jepa_predictor is not None else 0
        return sum(p.numel() for p in self.parameters()) - jepa_p

    def forward_batch(
        self,
        q_feat: torch.Tensor,
        q_origin_id: torch.Tensor,
        q_last_to_id: torch.Tensor,
        mem_feat: torch.Tensor,
        mem_label_ids: torch.Tensor,
        mem_other_ids: torch.Tensor,
        rel_feat: torch.Tensor,
        mem_mask: torch.Tensor,
        same_line_all: torch.Tensor,
        origin_mask_id: torch.Tensor,
        return_details: bool = False,
    ) -> Dict[str, torch.Tensor]:
        B, M, _ = mem_feat.shape
        d = self.cfg.d_model
        H = self.cfg.n_heads
        D = self.head_dim
        inv_sqrt_d = 1.0 / math.sqrt(D)
        inv_sqrt_w = 1.0 / math.sqrt(d)

        sta_table = self.station_table()
        sta_valid = sta_table[: self.cfg.n_stations]

        has_mem = mem_mask.any(dim=1)
        n_mem_f = mem_mask.float().sum(dim=1)

        # Encode episodic memory & compute Gradient-Free Personal Latent State z_user!
        if M > 0:
            safe_lbl = mem_label_ids.clamp(0, self.cfg.n_stations)
            safe_oth = mem_other_ids.clamp(0, self.cfg.n_stations)
            mem_emb = self.drop(
                self.m_feat_proj(mem_feat)
                + self.m_label_proj(sta_table[safe_lbl])
                + self.m_other_proj(sta_table[safe_oth])
            ) * mem_mask.unsqueeze(-1).float()

            if self.cfg.use_user_latent:
                # Exponentially time-decayed DeepSets/ANP user prototype z_user (O(1) incremental!)
                # mem_feat[:,:,8] is exp(-age_days / 21.0)
                rec_w = (mem_feat[:, :, 8].clamp_min(0.05) * mem_mask.float()).unsqueeze(-1)
                denom = rec_w.sum(dim=1).clamp_min(1e-5)
                pooled = (F.silu(self.user_proj(mem_emb)) * rec_w).sum(dim=1) / denom
                z_user = self.user_norm(pooled) * has_mem.float().unsqueeze(-1)
            else:
                z_user = torch.zeros((B, d), device=q_feat.device, dtype=q_feat.dtype)

            K = self.wk(mem_emb).view(B, M, H, D)
            V = self.wv(mem_emb).view(B, M, H, D)
            rbias = torch.einsum("bmr,hr->bhm", rel_feat, self.rel_bias)
        else:
            mem_emb = torch.zeros((B, 0, d), device=q_feat.device, dtype=q_feat.dtype)
            z_user = torch.zeros((B, d), device=q_feat.device, dtype=q_feat.dtype)
            K = V = rbias = None

        # Query embedding fused with Gradient-Free Personal Latent State z_user
        q0 = self.drop(
            self.q_feat_proj(q_feat)
            + self.q_origin_proj(sta_table[q_origin_id])
            + self.q_last_proj(sta_table[q_last_to_id])
            + self.user_to_q(z_user)
        )

        # Build visited-station binary mask for orthogonal Repeat–Explore head
        visited_mask = torch.zeros((B, self.cfg.n_stations), device=q_feat.device, dtype=torch.bool)
        if M > 0:
            safe_idx = mem_label_ids.clamp(0, self.cfg.n_stations - 1)
            visited_mask.scatter_(1, safe_idx, mem_mask)

        h_state = q0
        attn_maps = []
        step_probs_list = []

        def compute_heads(h_cur: torch.Tensor):
            h_n = self.norm_out(h_cur)

            # 1. EXPLORE HEAD over 415 Shanghai stations (conditioned on h_n + z_user!)
            exp_vec = self.w_explore(h_n) + self.w_explore_user(z_user)
            exp_logits = (exp_vec @ sta_valid.t()) * inv_sqrt_w + self.station_bias.unsqueeze(0) + self.same_line_scale * same_line_all
            valid_org = origin_mask_id >= 0
            if valid_org.any():
                b_idx = torch.nonzero(valid_org, as_tuple=False).squeeze(-1)
                exp_logits = exp_logits.clone()
                exp_logits[b_idx, origin_mask_id[b_idx]] = -1e9

            # Raw global distribution (for auxiliary supervision) & strict Explore distribution (unvisited)
            p_global_all = F.softmax(exp_logits, dim=-1)
            if self.cfg.use_repeat_explore and M > 0:
                # Mask visited stations in Explore head so Explore focuses cleanly on novel stations!
                # Keep fallback if somehow all stations visited (never happens for 415 stations)
                exp_unseen_logits = exp_logits.masked_fill(visited_mask, -1e9)
                p_explore = F.softmax(exp_unseen_logits, dim=-1)
            else:
                p_explore = p_global_all

            # 2. REPEAT HEAD over personal memory tokens (Single-Query Pointer)
            if M == 0:
                p_repeat = torch.zeros_like(p_explore)
                r_gate = torch.zeros((B, 1), device=q_feat.device, dtype=q_feat.dtype)
                return p_explore, p_explore, p_repeat, r_gate, h_n

            ptr_vec = self.w_repeat(h_n)
            ptr_temp = torch.exp(self.repeat_log_temp.clamp(-1.0, 1.6))
            ptr_logits = torch.einsum("bd,bmd->bm", ptr_vec, mem_emb) * (inv_sqrt_w * ptr_temp)
            ptr_logits = ptr_logits.masked_fill(~mem_mask, -1e9)
            p_occ = F.softmax(ptr_logits, dim=-1) * mem_mask.float()

            p_repeat = torch.zeros_like(p_explore)
            safe_idx = mem_label_ids.clamp(0, self.cfg.n_stations - 1)
            p_repeat.scatter_add_(1, safe_idx, p_occ)

            # 3. Calibrated Repeat Probability Gate r in [0, 1]
            max_ptr = p_repeat.max(dim=-1).values
            ent = -(p_repeat.clamp_min(1e-7) * torch.log(p_repeat.clamp_min(1e-7))).sum(dim=-1)
            neg_ent = 1.0 - (ent / math.log(32.0)).clamp(0.0, 1.0)
            direct_ratio = (mem_feat[:, :, 10] * mem_mask.float()).sum(dim=-1) / n_mem_f.clamp_min(1.0)
            stats = torch.stack([torch.log1p(n_mem_f) / 4.0, max_ptr, neg_ent, direct_ratio], dim=-1)
            r_logit = self.gate_h(h_n) + self.gate_user(z_user) + self.gate_stats(stats)
            r_gate = torch.sigmoid(r_logit) * has_mem.float().unsqueeze(-1)

            p_final = r_gate * p_repeat + (1.0 - r_gate) * p_explore
            return p_final, p_global_all, p_repeat, r_gate, h_n

        for t in range(self.cfg.n_loops):
            z = h_state + self.step_emb[t].unsqueeze(0)
            if t > 0:
                z = z + self.loop_input_alpha[t] * q0
            u = self.norm_q(z)
            if M > 0:
                q_vec = self.wq(u).view(B, H, D)
                logits = torch.einsum("bhd,bmhd->bhm", q_vec, K) * inv_sqrt_d + rbias
                logits = logits.masked_fill(~mem_mask.unsqueeze(1), -1e9)
                attn = F.softmax(logits, dim=-1) * mem_mask.unsqueeze(1).float()
                mix = torch.einsum("bhm,bmhd->bhd", attn, V).reshape(B, d)
                o_proj = self.wo(mix) * has_mem.float().unsqueeze(-1)
                if return_details:
                    attn_maps.append(attn.detach())
            else:
                o_proj = torch.zeros_like(h_state)

            r = h_state + self.loop_res_gain[t] * self.drop(o_proj)
            ff = self.w_down(self.drop(F.silu(self.w_up(self.norm_ff(r)))))
            h_state = r + self.loop_res_gain[t] * self.drop(ff)

            p_final, p_global_all, p_repeat, r_gate, h_n = compute_heads(h_state)
            step_probs_list.append(p_final)

        out = {
            "probs": p_final,
            "p_global": p_global_all,
            "p_ptr": p_repeat,
            "copy_gate": r_gate.squeeze(-1),
            "step_probs": step_probs_list,
            "z_user": z_user,
            "h_norm": h_n,
            "sta_table": sta_valid,
        }
        if self.jepa_predictor is not None and self.training:
            out["jepa_pred"] = self.jepa_predictor(h_n)
        if return_details and attn_maps:
            out["attentions"] = torch.stack(attn_maps, dim=1)
        return out


class GRUFlashbackNet(nn.Module):
    """
    Competitive Non-Transformer Baseline: Mobility GRU + Flashback Spatiotemporal
    Hidden-State Weighting + Repeat-Explore Dual Head.
    """

    def __init__(self, cfg: AMIEConfig, graph_features: np.ndarray):
        super().__init__()
        self.cfg = cfg
        d = cfg.d_model
        self.register_buffer("graph_features", torch.tensor(graph_features, dtype=torch.float32))

        self.station_id_emb = nn.Embedding(cfg.n_stations + 1, d)
        nn.init.normal_(self.station_id_emb.weight, mean=0.0, std=0.06)
        with torch.no_grad():
            self.station_id_emb.weight[NONE_STATION].zero_()
        self.graph_mlp = nn.Sequential(nn.Linear(cfg.graph_feat_dim, d), nn.SiLU(), nn.Linear(d, d))
        self.station_norm = RMSNorm(d)

        self.q_feat_proj = nn.Linear(QUERY_FEAT_DIM, d)
        self.q_origin_proj = nn.Linear(d, d, bias=False)
        self.m_feat_proj = nn.Linear(MEM_FEAT_DIM, d)
        self.m_label_proj = nn.Linear(d, d, bias=False)
        self.m_other_proj = nn.Linear(d, d, bias=False)

        self.gru = nn.GRU(d, d, num_layers=1, batch_first=True)
        # Flashback spatiotemporal weighting over GRU hidden states
        self.fb_weight = nn.Linear(REL_BIAS_DIM, 1)

        self.norm_out = RMSNorm(d)
        self.w_explore = nn.Linear(d, d, bias=False)
        self.station_bias = nn.Parameter(torch.zeros(cfg.n_stations))
        self.same_line_scale = nn.Parameter(torch.tensor(0.65))
        self.w_repeat = nn.Linear(d, d, bias=False)
        self.repeat_log_temp = nn.Parameter(torch.tensor(math.log(1.3)))
        self.gate_h = nn.Linear(d, 1)
        self.gate_stats = nn.Linear(4, 1, bias=False)
        self.drop = nn.Dropout(cfg.dropout)

    def station_table(self) -> torch.Tensor:
        emb = self.station_id_emb.weight + self.graph_mlp(self.graph_features)
        table = self.station_norm(emb)
        mask = torch.ones((self.cfg.n_stations + 1, 1), device=table.device, dtype=table.dtype)
        mask[NONE_STATION] = 0.0
        return table * mask

    def deploy_parameter_count(self) -> int:
        return sum(p.numel() for p in self.parameters())

    def forward_batch(
        self,
        q_feat: torch.Tensor,
        q_origin_id: torch.Tensor,
        q_last_to_id: torch.Tensor,
        mem_feat: torch.Tensor,
        mem_label_ids: torch.Tensor,
        mem_other_ids: torch.Tensor,
        rel_feat: torch.Tensor,
        mem_mask: torch.Tensor,
        same_line_all: torch.Tensor,
        origin_mask_id: torch.Tensor,
        return_details: bool = False,
    ) -> Dict[str, torch.Tensor]:
        B, M, _ = mem_feat.shape
        d = self.cfg.d_model
        inv_sqrt_w = 1.0 / math.sqrt(d)
        sta_table = self.station_table()
        sta_valid = sta_table[: self.cfg.n_stations]

        q0 = self.drop(self.q_feat_proj(q_feat) + self.q_origin_proj(sta_table[q_origin_id]))
        has_mem = mem_mask.any(dim=1)
        n_mem_f = mem_mask.float().sum(dim=1)

        if M > 0:
            safe_lbl = mem_label_ids.clamp(0, self.cfg.n_stations)
            safe_oth = mem_other_ids.clamp(0, self.cfg.n_stations)
            mem_emb = self.drop(
                self.m_feat_proj(mem_feat)
                + self.m_label_proj(sta_table[safe_lbl])
                + self.m_other_proj(sta_table[safe_oth])
            ) * mem_mask.unsqueeze(-1).float()
            # Chronological order (oldest -> newest) for GRU!
            rev_emb = torch.flip(mem_emb, dims=[1])
            gru_out_rev, _ = self.gru(rev_emb)
            gru_out = torch.flip(gru_out_rev, dims=[1])

            # Flashback spatiotemporal weighting over GRU hidden states
            fb_logits = self.fb_weight(rel_feat).squeeze(-1).masked_fill(~mem_mask, -1e9)
            fb_w = F.softmax(fb_logits, dim=-1) * mem_mask.float()
            ctx = torch.einsum("bm,bmd->bd", fb_w, gru_out)
            h_state = self.norm_out(q0 + ctx)
        else:
            mem_emb = torch.zeros((B, 0, d), device=q_feat.device, dtype=q_feat.dtype)
            h_state = self.norm_out(q0)

        exp_logits = (self.w_explore(h_state) @ sta_valid.t()) * inv_sqrt_w + self.station_bias.unsqueeze(0) + self.same_line_scale * same_line_all
        valid_org = origin_mask_id >= 0
        if valid_org.any():
            b_idx = torch.nonzero(valid_org, as_tuple=False).squeeze(-1)
            exp_logits = exp_logits.clone()
            exp_logits[b_idx, origin_mask_id[b_idx]] = -1e9
        p_global = F.softmax(exp_logits, dim=-1)

        if M == 0:
            return {
                "probs": p_global,
                "p_global": p_global,
                "p_ptr": torch.zeros_like(p_global),
                "copy_gate": torch.zeros((B,), device=q_feat.device, dtype=q_feat.dtype),
                "step_probs": [p_global],
            }

        visited_mask = torch.zeros((B, self.cfg.n_stations), device=q_feat.device, dtype=torch.bool)
        safe_idx = mem_label_ids.clamp(0, self.cfg.n_stations - 1)
        visited_mask.scatter_(1, safe_idx, mem_mask)
        p_explore = F.softmax(exp_logits.masked_fill(visited_mask, -1e9), dim=-1)

        ptr_vec = self.w_repeat(h_state)
        ptr_temp = torch.exp(self.repeat_log_temp.clamp(-1.0, 1.6))
        ptr_logits = torch.einsum("bd,bmd->bm", ptr_vec, mem_emb) * (inv_sqrt_w * ptr_temp)
        ptr_logits = ptr_logits.masked_fill(~mem_mask, -1e9)
        p_occ = F.softmax(ptr_logits, dim=-1) * mem_mask.float()
        p_repeat = torch.zeros_like(p_global)
        p_repeat.scatter_add_(1, safe_idx, p_occ)

        max_ptr = p_repeat.max(dim=-1).values
        ent = -(p_repeat.clamp_min(1e-7) * torch.log(p_repeat.clamp_min(1e-7))).sum(dim=-1)
        neg_ent = 1.0 - (ent / math.log(32.0)).clamp(0.0, 1.0)
        direct_ratio = (mem_feat[:, :, 10] * mem_mask.float()).sum(dim=-1) / n_mem_f.clamp_min(1.0)
        stats = torch.stack([torch.log1p(n_mem_f) / 4.0, max_ptr, neg_ent, direct_ratio], dim=-1)
        r_gate = torch.sigmoid(self.gate_h(h_state) + self.gate_stats(stats)) * has_mem.float().unsqueeze(-1)
        p_final = r_gate * p_repeat + (1.0 - r_gate) * p_explore

        return {
            "probs": p_final,
            "p_global": p_global,
            "p_ptr": p_repeat,
            "copy_gate": r_gate.squeeze(-1),
            "step_probs": [p_final],
        }
