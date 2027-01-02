#!/usr/bin/env python3
"""
Trip Transformer V3 — PyTorch Architecture.

Universal Shanghai Mobility Foundation Model + Weight-Tied Looped Cross-Attention
Pointer-Generator + On-Device Low-Rank (LoRA) & Sparse Personalization Adapter.

Design properties:
  1. Graph-Informed Station Embeddings: fuses learned station ID embeddings with
     deterministic Shanghai Metro graph/spatial/public-prior features (32-dim).
     Before export, baked into a single (416, d_model) table for O(1) mobile lookup.
  2. Dual-Path Pointer-Generator:
     - Global Full-Network Head (415 stations): works at N=0 history and recalls
       never-before-visited stations.
     - Personal Looped Pointer Head (up to 32 memory tokens): weight-tied T-loop
       cross-attention with cached KV, anchored input injection, step embeddings,
       Pre-RMSNorm, SiLU FFN, and per-head ALiBi/TiSASRec relative temporal/calendar bias.
     - Context-Aware Copy Gate g in [0, 1]: strictly 0 when memory is empty, smoothly
       combining P_V3(s) = (1 - g) * P_global(s) + g * P_ptr(s).
  3. On-Device Personalization (Frozen Foundation):
     - Rank-r LoRA on Wq, Wo, Wptr (B initialized to exact 0 => zero-shot identity at step 0)
     - Personal relative-bias delta dB_rel, copy-gate bias db_gate, and sparse station/pair bias
     - Prior-Anchored Continual AdamW (elastic pull toward frozen foundation prior).
"""

from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Dict, List, Optional, Tuple

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from features_v3 import MEM_FEAT_DIM, NONE_STATION, QUERY_FEAT_DIM, REL_BIAS_DIM


@dataclass
class V3Config:
    n_stations: int = 415
    graph_feat_dim: int = 32
    d_model: int = 48
    n_heads: int = 4
    ff_dim: int = 96
    n_loops: int = 2
    lora_rank: int = 4
    dropout: float = 0.15
    use_graph_features: bool = True
    use_pointer_gen: bool = True
    deep_supervision: bool = True


class RMSNorm(nn.Module):
    def __init__(self, dim: int, eps: float = 1e-5):
        super().__init__()
        self.eps = eps
        self.weight = nn.Parameter(torch.ones(dim))

    def forward(self, x: torch.Tensor) -> torch.Tensor:
        rms = torch.rsqrt(x.pow(2).mean(dim=-1, keepdim=True) + self.eps)
        return x * rms * self.weight


class TripTransformerV3(nn.Module):
    def __init__(self, cfg: V3Config, graph_features: np.ndarray):
        super().__init__()
        self.cfg = cfg
        d = cfg.d_model
        h = cfg.n_heads
        assert d % h == 0
        self.head_dim = d // h

        # Register static graph features (416, 32)
        gf = torch.tensor(graph_features, dtype=torch.float32)
        self.register_buffer("graph_features", gf)

        # Station embedding + graph structural projection (fused at export into one table!)
        self.station_id_emb = nn.Embedding(cfg.n_stations + 1, d)
        nn.init.normal_(self.station_id_emb.weight, mean=0.0, std=0.08)
        with torch.no_grad():
            self.station_id_emb.weight[NONE_STATION].zero_()

        self.graph_mlp = nn.Sequential(
            nn.Linear(cfg.graph_feat_dim, d),
            nn.SiLU(),
            nn.Linear(d, d),
        )
        self.station_norm = RMSNorm(d)

        # Query & Memory token encoders
        self.q_feat_proj = nn.Linear(QUERY_FEAT_DIM, d)
        self.q_origin_proj = nn.Linear(d, d, bias=False)
        self.q_last_proj = nn.Linear(d, d, bias=False)

        self.m_feat_proj = nn.Linear(MEM_FEAT_DIM, d)
        self.m_label_proj = nn.Linear(d, d, bias=False)
        self.m_other_proj = nn.Linear(d, d, bias=False)

        # Weight-Tied Looped Transformer Cross-Attention Block
        self.norm_q = RMSNorm(d)
        self.norm_ff = RMSNorm(d)
        self.wq = nn.Linear(d, d, bias=False)
        self.wk = nn.Linear(d, d, bias=False)
        self.wv = nn.Linear(d, d, bias=False)
        self.wo = nn.Linear(d, d, bias=False)

        self.w_up = nn.Linear(d, cfg.ff_dim, bias=False)
        self.w_down = nn.Linear(cfg.ff_dim, d, bias=False)

        # Looped depth stabilization: step embeddings + learned input-injection & residual scales
        self.step_emb = nn.Parameter(torch.randn(cfg.n_loops, d) * 0.03)
        loop_in = torch.full((cfg.n_loops,), 0.45)
        loop_in[0] = 0.0
        self.loop_input_alpha = nn.Parameter(loop_in)
        self.loop_res_gain = nn.Parameter(torch.full((cfg.n_loops,), 1.0 / math.sqrt(max(1, cfg.n_loops))))

        # Per-head ALiBi/TiSASRec relative temporal/calendar/chain attention bias
        self.rel_bias = nn.Parameter(torch.zeros(h, REL_BIAS_DIM))

        # Final output norm & Dual Pointer-Generator Heads
        self.norm_out = RMSNorm(d)
        self.w_global = nn.Linear(d, d, bias=False)
        self.station_bias = nn.Parameter(torch.zeros(cfg.n_stations))
        self.same_line_scale = nn.Parameter(torch.tensor(0.6))

        self.w_ptr = nn.Linear(d, d, bias=False)
        self.ptr_log_temp = nn.Parameter(torch.tensor(math.log(1.3)))

        # Context-aware Copy Gate: combines normalized latent state + 4 summary stats
        # [log1p(n_mem)/4, max_ptr_prob, neg_entropy_norm, direct_ratio]
        self.gate_h = nn.Linear(d, 1)
        self.gate_stats = nn.Linear(4, 1, bias=False)
        nn.init.constant_(self.gate_h.bias, -0.2)
        self.drop = nn.Dropout(cfg.dropout)

    def station_table(self) -> torch.Tensor:
        """Compute fused (416, d_model) station representation table."""
        emb = self.station_id_emb.weight
        if self.cfg.use_graph_features:
            emb = emb + self.graph_mlp(self.graph_features)
        table = self.station_norm(emb)
        # Keep [NONE] sentinel clean zero vector
        mask = torch.ones((self.cfg.n_stations + 1, 1), device=table.device, dtype=table.dtype)
        mask[NONE_STATION] = 0.0
        return table * mask

    def forward_batch(
        self,
        q_feat: torch.Tensor,          # (B, 20)
        q_origin_id: torch.Tensor,     # (B,)
        q_last_to_id: torch.Tensor,    # (B,)
        mem_feat: torch.Tensor,        # (B, M, 18)
        mem_label_ids: torch.Tensor,   # (B, M)
        mem_other_ids: torch.Tensor,   # (B, M)
        rel_feat: torch.Tensor,        # (B, M, 6)
        mem_mask: torch.Tensor,        # (B, M) bool, True = valid
        same_line_all: torch.Tensor,   # (B, 415) float
        origin_mask_id: torch.Tensor,  # (B,) int, -1 if none
        adapter: Optional[Dict[str, torch.Tensor]] = None,
        return_details: bool = False,
    ) -> Dict[str, torch.Tensor]:
        B, M, _ = mem_feat.shape
        d = self.cfg.d_model
        H = self.cfg.n_heads
        D = self.head_dim
        inv_sqrt_d = 1.0 / math.sqrt(D)
        inv_sqrt_w = 1.0 / math.sqrt(d)

        sta_table = self.station_table()  # (416, d)
        sta_valid = sta_table[: self.cfg.n_stations]  # (415, d)

        # Query embedding q0: (B, d)
        q0 = self.drop(
            self.q_feat_proj(q_feat)
            + self.q_origin_proj(sta_table[q_origin_id])
            + self.q_last_proj(sta_table[q_last_to_id])
        )

        has_mem = mem_mask.any(dim=1)  # (B,)
        n_mem_f = mem_mask.float().sum(dim=1)  # (B,)

        # Memory embeddings & Amortized KV projection ONCE across all T loops!
        if M > 0:
            safe_lbl = mem_label_ids.clamp(0, self.cfg.n_stations)
            safe_oth = mem_other_ids.clamp(0, self.cfg.n_stations)
            mem_emb = self.drop(
                self.m_feat_proj(mem_feat)
                + self.m_label_proj(sta_table[safe_lbl])
                + self.m_other_proj(sta_table[safe_oth])
            )
            mem_emb = mem_emb * mem_mask.unsqueeze(-1).float()
            K = self.wk(mem_emb).view(B, M, H, D)  # (B, M, H, D)
            V = self.wv(mem_emb).view(B, M, H, D)  # (B, M, H, D)
            rel_b = self.rel_bias
            if adapter is not None and "d_rel_bias" in adapter:
                rel_b = rel_b + adapter["d_rel_bias"]
            # (B, H, M)
            rbias = torch.einsum("bmr,hr->bhm", rel_feat, rel_b)
        else:
            mem_emb = torch.zeros((B, 0, d), device=q_feat.device, dtype=q_feat.dtype)
            K = V = rbias = None

        h_state = q0
        step_probs_list: List[torch.Tensor] = []
        attn_maps: List[torch.Tensor] = []

        def apply_lora(x: torch.Tensor, base_layer: nn.Linear, key: str) -> torch.Tensor:
            y = base_layer(x)
            if adapter is not None and f"lora_{key}_A" in adapter:
                # A: (r, d), B: (d, r)
                A = adapter[f"lora_{key}_A"]
                Bm = adapter[f"lora_{key}_B"]
                y = y + (x @ A.t()) @ Bm.t()
            return y

        def compute_heads(h_cur: torch.Tensor):
            h_n = self.norm_out(h_cur)

            # 1. Global Full-Network Distribution P_global (B, 415)
            g_vec = self.w_global(h_n)  # (B, d)
            g_logits = (g_vec @ sta_valid.t()) * inv_sqrt_w + self.station_bias.unsqueeze(0) + self.same_line_scale * same_line_all
            if adapter is not None and "personal_sta_bias" in adapter:
                g_logits = g_logits + adapter["personal_sta_bias"]
            # Mask out origin station itself when predicting destination
            valid_org = origin_mask_id >= 0
            if valid_org.any():
                b_idx = torch.nonzero(valid_org, as_tuple=False).squeeze(-1)
                g_logits = g_logits.clone()
                g_logits[b_idx, origin_mask_id[b_idx]] = -1e9
            p_global = F.softmax(g_logits, dim=-1)

            # 2. Personal Memory Pointer Distribution P_ptr (B, 415)
            if (not self.cfg.use_pointer_gen) or M == 0:
                p_ptr_sta = torch.zeros_like(p_global)
                gate = torch.zeros((B, 1), device=q_feat.device, dtype=q_feat.dtype)
                return p_global, p_global, p_ptr_sta, gate

            ptr_vec = apply_lora(h_n, self.w_ptr, "ptr")  # (B, d)
            ptr_temp = torch.exp(self.ptr_log_temp.clamp(-1.0, 1.6))
            ptr_logits = torch.einsum("bd,bmd->bm", ptr_vec, mem_emb) * (inv_sqrt_w * ptr_temp)
            ptr_logits = ptr_logits.masked_fill(~mem_mask, -1e9)
            # Safe softmax for rows with has_mem == False
            p_occ = F.softmax(ptr_logits, dim=-1) * mem_mask.float()  # (B, M)

            # Marginalize identical station occurrences into 415-station simplex
            p_ptr_sta = torch.zeros_like(p_global)
            safe_idx = mem_label_ids.clamp(0, self.cfg.n_stations - 1)
            p_ptr_sta.scatter_add_(1, safe_idx, p_occ)

            # 3. Context-Aware Copy Gate g in [0, 1]
            max_ptr = p_ptr_sta.max(dim=-1).values  # (B,)
            ent = -(p_ptr_sta.clamp_min(1e-7) * torch.log(p_ptr_sta.clamp_min(1e-7))).sum(dim=-1)
            neg_ent_norm = 1.0 - (ent / math.log(32.0)).clamp(0.0, 1.0)
            direct_ratio = (mem_feat[:, :, 10] * mem_mask.float()).sum(dim=-1) / n_mem_f.clamp_min(1.0)
            stats_vec = torch.stack([torch.log1p(n_mem_f) / 4.0, max_ptr, neg_ent_norm, direct_ratio], dim=-1)
            gate_logit = self.gate_h(h_n) + self.gate_stats(stats_vec)
            if adapter is not None and "d_gate_bias" in adapter:
                gate_logit = gate_logit + adapter["d_gate_bias"]
            gate = torch.sigmoid(gate_logit) * has_mem.float().unsqueeze(-1)

            p_final = (1.0 - gate) * p_global + gate * p_ptr_sta
            return p_final, p_global, p_ptr_sta, gate

        for t in range(self.cfg.n_loops):
            z = h_state + self.step_emb[t].unsqueeze(0)
            if t > 0:
                z = z + self.loop_input_alpha[t] * q0

            u = self.norm_q(z)
            if M > 0:
                q_vec = apply_lora(u, self.wq, "q").view(B, H, D)  # (B, H, D)
                # (B, H, M)
                logits = torch.einsum("bhd,bmhd->bhm", q_vec, K) * inv_sqrt_d + rbias
                logits = logits.masked_fill(~mem_mask.unsqueeze(1), -1e9)
                attn = F.softmax(logits, dim=-1) * mem_mask.unsqueeze(1).float()
                mix = torch.einsum("bhm,bmhd->bhd", attn, V).reshape(B, d)
                o_proj = apply_lora(mix, self.wo, "o") * has_mem.float().unsqueeze(-1)
                if return_details:
                    attn_maps.append(attn.detach())
            else:
                o_proj = torch.zeros_like(h_state)

            r = h_state + self.loop_res_gain[t] * self.drop(o_proj)
            ff = self.w_down(self.drop(F.silu(self.w_up(self.norm_ff(r)))))
            h_state = r + self.loop_res_gain[t] * self.drop(ff)

            if t == self.cfg.n_loops - 1 or self.cfg.deep_supervision:
                p_final, p_global, p_ptr_sta, gate = compute_heads(h_state)
                step_probs_list.append(p_final)

        out = {
            "probs": p_final,
            "p_global": p_global,
            "p_ptr": p_ptr_sta,
            "copy_gate": gate.squeeze(-1),
            "step_probs": step_probs_list,
        }
        if return_details and attn_maps:
            out["attentions"] = torch.stack(attn_maps, dim=1)  # (B, T, H, M)
        return out

    def count_parameters(self) -> int:
        return sum(p.numel() for p in self.parameters())
