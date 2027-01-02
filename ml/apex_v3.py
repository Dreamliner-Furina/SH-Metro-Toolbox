#!/usr/bin/env python3
"""
AMIE-Apex v3: 2-Round Pre-Norm RMSNorm Competitive Set-Transformer
            + 4-Expert Specialized Spatial Meta-Decoder
            + Exact Unbiased Conditional Novel Spatial Supervision
            + Unified 3-Way EPR-Disjoint Mixture with Bayesian Uncertainty Floors.

Zero extra dataset caching needed — reads directly from `build/apex_cache_v2`.
"""

from __future__ import annotations

import json
import math
import sys
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import numpy as np

from apex_cache import ROOT, load_ds, merge_datasets
from apex_features import (
    CAND_BEHAV_DIM,
    GEO_DYN_DIM,
    GEO_FULL_DIM,
    GEO_STATIC_DIM,
    GEO_TOPO_DIM,
    Q_BEHAV_DIM,
    Q_GEO_DIM,
    S,
    build_apex_graph,
    build_phi_dyn,
)
from apex_model import (
    CAND_TOTAL_DIM,
    _dsilu,
    _segmented_softmax,
    _silu,
    _softcap,
    _softmax_2d,
    count_params,
    eval_metrics,
    fp16_round,
)
from graph_features import load_metro_graph

# 4 Specialized Spatial Experts:
#   Expert 0 (Role+Grav+Rad, 28 dims): nodes[0..11] (12) + phi_dyn[0..15] (16)
#   Expert 1 (Rad+Corridor, ZERO roles, 23 dims): nodes[0..6] (7) + phi_dyn[0..15] (16)
#   Expert 2 (Pure Topo Local Ball, ZERO prior & ZERO roles, 18 dims): nodes[3..5] (3) + phi_dyn[0..8, 10..15] (15)
#   Expert 3 (Uniform OOD safety floor): 1 / 414
GEO_RAD_DIM = 7 + GEO_DYN_DIM  # 23
GATE_STATS_V3_DIM = 9          # mem_max, mem_ent, mem_gap, sp_seen, sp_max_u, w_role, w_rad, w_local, w_unif
UNIF_FLOOR_V3 = np.float32(0.004)
EXP_V3_DIR = ROOT / "build/apex_exp_v3"
VAL_NAMES = ("val", "shift_val", "perturb_val", "realworld_val")
VAL_WEIGHTS = {"val": 0.35, "shift_val": 0.20, "perturb_val": 0.20, "realworld_val": 0.25}


@dataclass
class ApexV3Config:
    d_mem: int = 64
    n_heads: int = 4
    n_set_layers: int = 2          # 2 rounds of Pre-Norm RMSNorm Competitive Set-Transformer!
    d_geo1: int = 80
    d_geo2: int = 64
    d_gate: int = 40
    lambda_nov: float = 0.55       # exact unbiased conditional novel spatial supervision on dP_sp only!
    dropout: float = 0.12
    prior_drop: float = 0.08
    cal_drop: float = 0.15


def _rmsnorm_fwd(x: np.ndarray, w: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    # x: (..., d), w: (d,)
    inv = 1.0 / np.sqrt((x * x).mean(axis=-1, keepdims=True) + np.float32(1e-5))
    return (x * inv * w).astype(np.float32), inv.astype(np.float32)


def _rmsnorm_bwd(x: np.ndarray, w: np.ndarray, inv: np.ndarray, dy: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    dw = (dy * x * inv).sum(axis=0)
    dx_hat = dy * w
    mean_dot = (dx_hat * x).mean(axis=-1, keepdims=True)
    dx = (dx_hat - x * (inv * inv) * mean_dot) * inv
    return dx.astype(np.float32), dw.astype(np.float32)


def init_v3_params(cfg: ApexV3Config, seed: int = 101) -> Dict[str, np.ndarray]:
    rng = np.random.default_rng(seed)
    dm = cfg.d_mem
    dg1, dg2 = cfg.d_geo1, cfg.d_geo2
    dg = cfg.d_gate
    H = cfg.n_heads
    assert dm % H == 0

    def he(a, b, scale=1.0):
        return (rng.normal(size=(a, b)) * (scale / math.sqrt(a))).astype(np.float32)

    p = {
        # 4-Expert Spatial Meta-Decoder
        "g_w1": he(Q_GEO_DIM, dg1),
        "g_b1": np.zeros(dg1, dtype=np.float32),
        "g_w2": he(dg1, dg2),
        "g_b2": np.zeros(dg2, dtype=np.float32),
        "g_role_w": he(dg2, GEO_FULL_DIM, 0.5),
        "g_role_b": np.zeros(GEO_FULL_DIM, dtype=np.float32),
        "g_rad_w": he(dg2, GEO_RAD_DIM, 0.5),
        "g_rad_b": np.zeros(GEO_RAD_DIM, dtype=np.float32),
        "g_topo_w": he(dg2, GEO_TOPO_DIM, 0.5),
        "g_topo_b": np.zeros(GEO_TOPO_DIM, dtype=np.float32),
        "g_sp_w": he(dg2, 4, 0.3),
        "g_sp_b": np.array([0.6, 0.3, 0.2, -1.6], dtype=np.float32),

        # Memory Input Projection
        "m_wx1": he(CAND_TOTAL_DIM, dm),
        "m_wq1": he(Q_BEHAV_DIM, dm),
        "m_b1": np.zeros(dm, dtype=np.float32),

        # Final Output RMSNorm + Score
        "m_out_rn": np.ones(dm, dtype=np.float32),
        "m_score": he(dm, 1, 0.5),

        # 3-Way EPR-Disjoint Gate
        "gt_w1": he(dm + Q_BEHAV_DIM + GATE_STATS_V3_DIM, dg),
        "gt_b1": np.zeros(dg, dtype=np.float32),
        "gt_w2": he(dg, 3, 0.3),
        "gt_b2": np.array([1.2, -0.4, -0.8], dtype=np.float32),
    }

    # N Pre-Norm RMSNorm Competitive Set-Transformer Blocks
    for L in range(cfg.n_set_layers):
        sc = 0.5 / math.sqrt(max(1, cfg.n_set_layers))
        p[f"s{L}_rn"] = np.ones(dm, dtype=np.float32)
        p[f"s{L}_watt"] = he(dm, H, 0.5)
        p[f"s{L}_wset"] = he(3 * dm + Q_BEHAV_DIM, dm)
        p[f"s{L}_bset"] = np.zeros(dm, dtype=np.float32)
        p[f"s{L}_w2a"] = he(dm, dm, 0.7)
        p[f"s{L}_w2d"] = he(dm, dm, 0.7)
        p[f"s{L}_w2z"] = he(dm, dm, 0.7)
        p[f"s{L}_b2"] = np.zeros(dm, dtype=np.float32)
        p[f"s{L}_w2o"] = he(dm, dm, sc)
    return p


def forward_backward_v3(
    ds: Dict[str, np.ndarray],
    ag: Dict[str, np.ndarray],
    params: Dict[str, np.ndarray],
    idx: np.ndarray,
    cfg: ApexV3Config,
    training: bool = False,
    rng: Optional[np.random.Generator] = None,
    soft_targets: Optional[np.ndarray] = None,
    soft_alpha: float = 0.0,
):
    B = len(idx)
    arB = np.arange(B, dtype=np.int32)
    dm = cfg.d_mem
    H = cfg.n_heads
    hd = dm // H

    q_behav = ds["q_behav"][idx]
    q_geo = ds["q_geo"][idx]
    orig = ds["orig"][idx]
    y = ds["y"][idx]
    n_dir = ds["n_dir"][idx].astype(np.float32)

    if training and rng is not None:
        if cfg.cal_drop > 0.0:
            cd_mask = rng.random(B) < cfg.cal_drop
            if cd_mask.any():
                q_behav = q_behav.copy()
                q_geo = q_geo.copy()
                q_behav[cd_mask, 1:8] = 0.0
                q_geo[cd_mask, 1:8] = 0.0
        if cfg.prior_drop > 0.0:
            pd_mask = rng.random(B) < cfg.prior_drop
            if pd_mask.any():
                if q_geo is ds["q_geo"][idx]:
                    q_geo = q_geo.copy()
                q_geo[pd_mask, Q_BEHAV_DIM] = 0.0
                q_geo[pd_mask, Q_BEHAV_DIM + 8 : Q_BEHAV_DIM + 23] = 0.0

    beg = ds["offsets"][idx]
    end = ds["offsets"][idx + 1]
    count = end - beg
    has_mem = count > 0
    total_c = int(count.sum())
    if total_c > 0:
        row = np.repeat(arB, count)
        j = np.arange(total_c, dtype=np.int32) + np.repeat(beg - count.cumsum() + count, count)
        col = ds["cand_s"][j]
        cand_behav = ds["cand_x"][j]
    else:
        row = np.empty(0, dtype=np.int32)
        col = np.empty(0, dtype=np.int32)
        cand_behav = np.empty((0, CAND_BEHAV_DIM), dtype=np.float32)

    # =========================================================================
    # MODULE B: 4-Expert Specialized Spatial Meta-Decoder
    # =========================================================================
    nodes12 = ag["nodes"][:, :12]   # (S, 12)
    nodes7 = ag["nodes"][:, :7]     # (S, 7) - ZERO functional roles!
    nodes3 = ag["nodes"][:, 3:6]    # (S, 3) - ZERO prior, ZERO functional roles!
    phi_dyn = build_phi_dyn(ds, idx, ag)  # (B, S, 16)

    z_g1 = q_geo @ params["g_w1"] + params["g_b1"]
    h_g1, sig_g1 = _silu(z_g1)
    if training and cfg.dropout > 0 and rng is not None:
        m_g1 = (rng.random(h_g1.shape) >= cfg.dropout).astype(np.float32) / (1.0 - cfg.dropout)
        h_g1_d = h_g1 * m_g1
    else:
        m_g1 = None
        h_g1_d = h_g1

    z_g2 = h_g1_d @ params["g_w2"] + params["g_b2"]
    h_g2, sig_g2 = _silu(z_g2)

    c_role = h_g2 @ params["g_role_w"] + params["g_role_b"]  # (B, 28)
    c_rad = h_g2 @ params["g_rad_w"] + params["g_rad_b"]     # (B, 23)
    c_topo = h_g2 @ params["g_topo_w"] + params["g_topo_b"]  # (B, 18)
    sp_logits = h_g2 @ params["g_sp_w"] + params["g_sp_b"]   # (B, 4)

    w_sp_raw = _softmax_2d(sp_logits)
    w_sp = w_sp_raw * (np.float32(1.0) - UNIF_FLOOR_V3)
    w_sp[:, 3] += UNIF_FLOOR_V3

    L_role_raw = c_role[:, :12] @ nodes12.T + (phi_dyn @ c_role[:, 12:, None])[:, :, 0]
    L_role, t_role = _softcap(L_role_raw, 10.0)
    L_role[arB, orig] = -1e9
    P_role = _softmax_2d(L_role)
    P_role[arB, orig] = 0.0

    L_rad_raw = c_rad[:, :7] @ nodes7.T + (phi_dyn @ c_rad[:, 7:, None])[:, :, 0]
    L_rad, t_rad = _softcap(L_rad_raw, 10.0)
    L_rad[arB, orig] = -1e9
    P_rad = _softmax_2d(L_rad)
    P_rad[arB, orig] = 0.0

    c_topo_dyn16 = np.zeros((B, GEO_DYN_DIM), dtype=np.float32)
    c_topo_dyn16[:, :9] = c_topo[:, 3:12]
    c_topo_dyn16[:, 10:16] = c_topo[:, 12:18]
    L_topo_raw = c_topo[:, :3] @ nodes3.T + (phi_dyn @ c_topo_dyn16[:, :, None])[:, :, 0]
    L_topo, t_topo = _softcap(L_topo_raw, 10.0)
    L_topo[arB, orig] = -1e9
    P_topo = _softmax_2d(L_topo)
    P_topo[arB, orig] = 0.0

    unif_val = np.float32(1.0 / (S - 1))
    P_sp = w_sp[:, 0:1] * P_role + w_sp[:, 1:2] * P_rad + w_sp[:, 2:3] * P_topo + w_sp[:, 3:4] * unif_val
    P_sp[arB, orig] = 0.0

    seen_mask = np.zeros((B, S), dtype=bool)
    if total_c > 0:
        seen_mask[row, col] = True
    unseen_mask = ~seen_mask
    unseen_mask[arB, orig] = False

    sp_seen_mass = (P_sp * seen_mask).sum(axis=1)
    Z_U = np.maximum((P_sp * unseen_mask).sum(axis=1), 1e-12)
    P_nov = (P_sp * unseen_mask) / Z_U[:, None]

    # =========================================================================
    # MODULE A: N-Round Pre-Norm RMSNorm Competitive Set-Transformer
    # =========================================================================
    P_mem_full = np.zeros((B, S), dtype=np.float32)
    z_set_last = np.zeros((B, dm), dtype=np.float32)
    mem_max_p = np.zeros(B, dtype=np.float32)
    mem_ent = np.zeros(B, dtype=np.float32)
    mem_gap = np.zeros(B, dtype=np.float32)
    eps_m_vec = (0.06 / (n_dir + 6.0)).astype(np.float32)

    layer_cache = []
    if total_c > 0:
        sp_p_c = P_sp[row, col]
        sp_lp_c = np.log(np.maximum(sp_p_c, 1e-8)) + np.float32(6.0)
        sp_lp_sum = np.zeros(B, dtype=np.float32)
        np.add.at(sp_lp_sum, row, sp_lp_c)
        sp_lp_mean = sp_lp_sum / np.maximum(count, 1)
        sp_lp_rel = sp_lp_c - sp_lp_mean[row]
        cand_x = np.column_stack((cand_behav, sp_p_c, sp_lp_c, sp_lp_rel)).astype(np.float32)

        q_proj1 = q_behav @ params["m_wq1"] + params["m_b1"]
        z_m1 = cand_x @ params["m_wx1"] + q_proj1[row]
        h, sig_m1 = _silu(z_m1)

        for L in range(cfg.n_set_layers):
            h_in = h
            hn, inv_rn = _rmsnorm_fwd(h_in, params[f"s{L}_rn"])
            att_scores = hn @ params[f"s{L}_watt"]
            att_w = _segmented_softmax(att_scores, row, B)
            hn_heads = hn.reshape(total_c, H, hd)
            c_att = np.zeros((B, dm), dtype=np.float32)
            np.add.at(c_att, row, (att_w[:, :, None] * hn_heads).reshape(total_c, dm))

            h_max = np.full((B, dm), -1e30, dtype=np.float32)
            np.maximum.at(h_max, row, hn)
            h_max[~has_mem] = 0.0
            h_mean = np.zeros((B, dm), dtype=np.float32)
            np.add.at(h_mean, row, hn)
            h_mean /= np.maximum(count, 1)[:, None]

            set_in = np.concatenate((c_att, h_max, h_mean, q_behav), axis=1)
            z_set_pre = set_in @ params[f"s{L}_wset"] + params[f"s{L}_bset"]
            z_set_raw, sig_set = _silu(z_set_pre)
            z_set = z_set_raw * has_mem[:, None]

            h_diff = hn - h_max[row]
            z_m2 = (
                hn @ params[f"s{L}_w2a"]
                + h_diff @ params[f"s{L}_w2d"]
                + (z_set @ params[f"s{L}_w2z"])[row]
                + params[f"s{L}_b2"]
            )
            u2, sig_m2 = _silu(z_m2)
            if training and cfg.dropout > 0 and rng is not None:
                m_u2 = (rng.random(u2.shape) >= cfg.dropout).astype(np.float32) / (1.0 - cfg.dropout)
                u2_d = u2 * m_u2
            else:
                m_u2 = None
                u2_d = u2
            h = h_in + u2_d @ params[f"s{L}_w2o"]
            z_set_last = z_set
            layer_cache.append((h_in, hn, inv_rn, att_w, hn_heads, h_max, set_in, z_set_pre, sig_set, z_set, h_diff, z_m2, sig_m2, u2_d, m_u2))

        h_out_n, inv_out = _rmsnorm_fwd(h, params["m_out_rn"])
        mem_logits_raw = (h_out_n @ params["m_score"])[:, 0]
        mem_logits, t_mem = _softcap(mem_logits_raw, 10.0)
        p_mem_raw = _segmented_softmax(mem_logits, row, B)
        eps_c = eps_m_vec[row]
        p_mem_c = (np.float32(1.0) - eps_c) * p_mem_raw + eps_c / count[row].astype(np.float32)
        P_mem_full[row, col] = p_mem_c

        np.maximum.at(mem_max_p, row, p_mem_c)
        np.add.at(mem_ent, row, -p_mem_c * np.log(np.maximum(p_mem_c, 1e-8)))
        mem_ent /= np.log(np.maximum(count, 2)).astype(np.float32)
        at_max = p_mem_c >= (mem_max_p[row] - 1e-7)
        max_cnt = np.zeros(B, dtype=np.int32)
        np.add.at(max_cnt, row, at_max.astype(np.int32))
        second_max = np.zeros(B, dtype=np.float32)
        np.maximum.at(second_max, row, np.where(at_max, np.float32(-1.0), p_mem_c))
        second_max = np.where(max_cnt >= 2, mem_max_p, np.maximum(second_max, 0.0))
        mem_gap = np.where(has_mem, mem_max_p - second_max, 0.0)

    # =========================================================================
    # MODULE C: 3-Way EPR-Disjoint Gate + Good-Turing Exploration Floor
    # =========================================================================
    sp_max_unseen = (P_sp * unseen_mask).max(axis=1)
    gate_stats = np.column_stack((
        mem_max_p, mem_ent, mem_gap, sp_seen_mass, sp_max_unseen,
        w_sp[:, 0], w_sp[:, 1], w_sp[:, 2], w_sp[:, 3]
    )).astype(np.float32)
    gate_in = np.concatenate((z_set_last, q_behav, gate_stats), axis=1)
    z_gt1 = gate_in @ params["gt_w1"] + params["gt_b1"]
    h_gt1, sig_gt1 = _silu(z_gt1)
    pi_logits_raw = h_gt1 @ params["gt_w2"] + params["gt_b2"]
    pi_logits, t_pi = _softcap(pi_logits_raw, 8.0)
    pi_logits_m = pi_logits.copy()
    pi_logits_m[~has_mem, 0] = -1e9
    pi_raw = _softmax_2d(pi_logits_m)

    fl_nov = np.where(has_mem, 0.25 / (n_dir + 10.0), 0.0).astype(np.float32)
    pi = pi_raw * (np.float32(1.0) - fl_nov)[:, None]
    pi[:, 2] += fl_nov

    P_final = pi[:, 0:1] * P_mem_full + pi[:, 1:2] * P_sp + pi[:, 2:3] * P_nov
    P_final[arB, orig] = 0.0

    if not training:
        return P_final, {"pi": pi, "w_sp": w_sp, "P_sp": P_sp, "P_mem": P_mem_full}

    # =========================================================================
    # EXACT ANALYTICAL BACKWARD PASS + UNBIASED NOVEL SPATIAL SUPERVISION
    # =========================================================================
    if soft_targets is not None and soft_alpha > 0.0:
        q_eff = (soft_alpha * soft_targets).astype(np.float32)
        q_eff[arB, y] += np.float32(1.0 - soft_alpha)
        q_eff[arB, orig] = 0.0
        p_clip = np.maximum(P_final, 1e-10)
        loss = float(-(q_eff * np.log(p_clip)).sum() / B)
        dP_final = np.where(q_eff > 0, -q_eff / (p_clip * B), np.float32(0.0))

        dpi = np.empty((B, 3), dtype=np.float32)
        dpi[:, 0] = (dP_final * P_mem_full).sum(axis=1)
        dpi[:, 1] = (dP_final * P_sp).sum(axis=1)
        dpi[:, 2] = (dP_final * P_nov).sum(axis=1)

        dP_mem_c = (dP_final[row, col] * pi[row, 0]) if total_c > 0 else np.empty(0, dtype=np.float32)
        dP_sp = dP_final * pi[:, 1:2]
        dP_nov = dP_final * pi[:, 2:3]
        dot_nov = (dP_nov * P_nov).sum(axis=1, keepdims=True)
        dP_sp += unseen_mask * ((dP_nov - dot_nov) / Z_U[:, None])
    else:
        py = np.maximum(P_final[arB, y], 1e-10)
        loss = float(-np.log(py).mean())
        gy = (-1.0 / (py * B)).astype(np.float32)

        dpi = np.empty((B, 3), dtype=np.float32)
        dpi[:, 0] = gy * P_mem_full[arB, y]
        dpi[:, 1] = gy * P_sp[arB, y]
        dpi[:, 2] = gy * P_nov[arB, y]

        if total_c > 0:
            dP_mem_c = np.where(col == y[row], gy[row] * pi[row, 0], np.float32(0.0))
        else:
            dP_mem_c = np.empty(0, dtype=np.float32)

        dP_sp = np.zeros((B, S), dtype=np.float32)
        dP_sp[arB, y] += gy * pi[:, 1]
        y_is_unseen = unseen_mask[arB, y]
        if y_is_unseen.any():
            coeff_u = np.where(y_is_unseen, gy * pi[:, 2] / Z_U, np.float32(0.0))
            dP_sp -= unseen_mask * (coeff_u * P_nov[arB, y])[:, None]
            dP_sp[arB, y] += coeff_u

    # Unbiased Conditional Novel Spatial Auxiliary Gradient (ONLY affects Module B g_*!)
    y_is_unseen = unseen_mask[arB, y]
    n_nov = int(y_is_unseen.sum())
    if cfg.lambda_nov > 0.0 and n_nov > 0:
        # d/dP_sp of [ (lambda_nov / n_nov) * sum_{b in nov} -log(P_nov[b, y_b]) ]
        p_ny = np.maximum(P_nov[arB, y], 1e-10)
        g_aux = np.where(y_is_unseen, -(cfg.lambda_nov / n_nov) / (p_ny * Z_U), np.float32(0.0)).astype(np.float32)
        dP_sp -= unseen_mask * (g_aux * P_nov[arB, y])[:, None]
        dP_sp[arB, y] += g_aux

    grads = {k: np.zeros_like(v) for k, v in params.items()}

    # --- Backward Module C ---
    dpi_raw = dpi * (np.float32(1.0) - fl_nov)[:, None]
    dpi_logits = pi_raw * (dpi_raw - (pi_raw * dpi_raw).sum(axis=1, keepdims=True))
    dpi_logits[~has_mem, 0] = 0.0
    dpi_logits = dpi_logits * (np.float32(1.0) - t_pi * t_pi)

    grads["gt_w2"] = h_gt1.T @ dpi_logits
    grads["gt_b2"] = dpi_logits.sum(axis=0)
    dh_gt1 = dpi_logits @ params["gt_w2"].T
    dz_gt1 = dh_gt1 * _dsilu(z_gt1, sig_gt1)
    grads["gt_w1"] = gate_in.T @ dz_gt1
    grads["gt_b1"] = dz_gt1.sum(axis=0)
    dz_set_gate = (dz_gt1 @ params["gt_w1"].T)[:, :dm] * has_mem[:, None]

    # --- Backward Module A (N Pre-Norm Set-Transformer Layers) ---
    if total_c > 0:
        dP_mem_raw = dP_mem_c * (np.float32(1.0) - eps_m_vec[row])
        dot_m = np.zeros(B, dtype=np.float32)
        np.add.at(dot_m, row, p_mem_raw * dP_mem_raw)
        dmem_logits = p_mem_raw * (dP_mem_raw - dot_m[row]) * (np.float32(1.0) - t_mem * t_mem)

        grads["m_score"] = h_out_n.T @ dmem_logits[:, None]
        dh_out_n = dmem_logits[:, None] * params["m_score"].T
        dh, grads["m_out_rn"] = _rmsnorm_bwd(h, params["m_out_rn"], inv_out, dh_out_n)

        for L in range(cfg.n_set_layers - 1, -1, -1):
            h_in, hn, inv_rn, att_w, hn_heads, h_max, set_in, z_set_pre, sig_set, z_set, h_diff, z_m2, sig_m2, u2_d, m_u2 = layer_cache[L]
            dh_in = dh.copy()
            du2_d = dh @ params[f"s{L}_w2o"].T
            grads[f"s{L}_w2o"] = u2_d.T @ dh
            du2 = du2_d * m_u2 if m_u2 is not None else du2_d
            dz_m2 = du2 * _dsilu(z_m2, sig_m2)

            grads[f"s{L}_w2a"] = hn.T @ dz_m2
            grads[f"s{L}_w2d"] = h_diff.T @ dz_m2
            grads[f"s{L}_b2"] = dz_m2.sum(axis=0)

            dz_m2_sum = np.zeros((B, dm), dtype=np.float32)
            np.add.at(dz_m2_sum, row, dz_m2)
            grads[f"s{L}_w2z"] = z_set.T @ dz_m2_sum
            dz_set = (dz_m2_sum @ params[f"s{L}_w2z"].T) * has_mem[:, None]
            if L == cfg.n_set_layers - 1:
                dz_set += dz_set_gate

            dhn = dz_m2 @ params[f"s{L}_w2a"].T
            dh_diff = dz_m2 @ params[f"s{L}_w2d"].T
            dhn += dh_diff
            dh_max = np.zeros((B, dm), dtype=np.float32)
            np.add.at(dh_max, row, -dh_diff)

            dz_set_pre = dz_set * _dsilu(z_set_pre, sig_set)
            grads[f"s{L}_wset"] = set_in.T @ dz_set_pre
            grads[f"s{L}_bset"] = dz_set_pre.sum(axis=0)
            dset_in = dz_set_pre @ params[f"s{L}_wset"].T

            dc_att = dset_in[:, :dm]
            dh_max += dset_in[:, dm : 2 * dm]
            dh_mean = dset_in[:, 2 * dm : 3 * dm]

            dhn += (dh_mean / np.maximum(count, 1)[:, None])[row]
            is_max_mask = hn == h_max[row]
            tie_cnt = np.zeros((B, dm), dtype=np.float32)
            np.add.at(tie_cnt, row, is_max_mask.astype(np.float32))
            dhn += np.where(is_max_mask, (dh_max / np.maximum(tie_cnt, 1.0))[row], np.float32(0.0))

            dc_att_h = dc_att[row].reshape(total_c, H, hd)
            dhn += (att_w[:, :, None] * dc_att_h).reshape(total_c, dm)
            datt_w = (hn_heads * dc_att_h).sum(axis=2)
            dot_att = np.zeros((B, H), dtype=np.float32)
            np.add.at(dot_att, row, att_w * datt_w)
            datt_scores = att_w * (datt_w - dot_att[row])
            grads[f"s{L}_watt"] = hn.T @ datt_scores
            dhn += datt_scores @ params[f"s{L}_watt"].T

            dh_from_rn, grads[f"s{L}_rn"] = _rmsnorm_bwd(h_in, params[f"s{L}_rn"], inv_rn, dhn)
            dh = dh_in + dh_from_rn

        dz_m1 = dh * _dsilu(z_m1, sig_m1)
        grads["m_wx1"] = cand_x.T @ dz_m1
        grads["m_b1"] = dz_m1.sum(axis=0)
        dz_m1_sum = np.zeros((B, dm), dtype=np.float32)
        np.add.at(dz_m1_sum, row, dz_m1)
        grads["m_wq1"] = q_behav.T @ dz_m1_sum

    # --- Backward Module B (4-Expert Spatial Meta-Decoder) ---
    dP_sp[arB, orig] = 0.0
    dw_sp = np.empty((B, 4), dtype=np.float32)
    dw_sp[:, 0] = (dP_sp * P_role).sum(axis=1)
    dw_sp[:, 1] = (dP_sp * P_rad).sum(axis=1)
    dw_sp[:, 2] = (dP_sp * P_topo).sum(axis=1)
    dw_sp[:, 3] = dP_sp.sum(axis=1) * unif_val
    dw_sp_raw = dw_sp * (np.float32(1.0) - UNIF_FLOOR_V3)
    dsp_logits = w_sp_raw * (dw_sp_raw - (w_sp_raw * dw_sp_raw).sum(axis=1, keepdims=True))

    dP_role = dP_sp * w_sp[:, 0:1]
    dL_role = P_role * (dP_role - (P_role * dP_role).sum(axis=1, keepdims=True)) * (np.float32(1.0) - t_role * t_role)
    dc_role = np.empty((B, GEO_FULL_DIM), dtype=np.float32)
    dc_role[:, :12] = dL_role @ nodes12
    dc_role[:, 12:] = (dL_role[:, None, :] @ phi_dyn)[:, 0, :]

    dP_rad = dP_sp * w_sp[:, 1:2]
    dL_rad = P_rad * (dP_rad - (P_rad * dP_rad).sum(axis=1, keepdims=True)) * (np.float32(1.0) - t_rad * t_rad)
    dc_rad = np.empty((B, GEO_RAD_DIM), dtype=np.float32)
    dc_rad[:, :7] = dL_rad @ nodes7
    dc_rad[:, 7:] = (dL_rad[:, None, :] @ phi_dyn)[:, 0, :]

    dP_topo = dP_sp * w_sp[:, 2:3]
    dL_topo = P_topo * (dP_topo - (P_topo * dP_topo).sum(axis=1, keepdims=True)) * (np.float32(1.0) - t_topo * t_topo)
    dc_topo_dyn16 = (dL_topo[:, None, :] @ phi_dyn)[:, 0, :]
    dc_topo = np.empty((B, GEO_TOPO_DIM), dtype=np.float32)
    dc_topo[:, :3] = dL_topo @ nodes3
    dc_topo[:, 3:12] = dc_topo_dyn16[:, :9]
    dc_topo[:, 12:18] = dc_topo_dyn16[:, 10:16]

    grads["g_role_w"] = h_g2.T @ dc_role
    grads["g_role_b"] = dc_role.sum(axis=0)
    grads["g_rad_w"] = h_g2.T @ dc_rad
    grads["g_rad_b"] = dc_rad.sum(axis=0)
    grads["g_topo_w"] = h_g2.T @ dc_topo
    grads["g_topo_b"] = dc_topo.sum(axis=0)
    grads["g_sp_w"] = h_g2.T @ dsp_logits
    grads["g_sp_b"] = dsp_logits.sum(axis=0)

    dh_g2 = (
        dc_role @ params["g_role_w"].T
        + dc_rad @ params["g_rad_w"].T
        + dc_topo @ params["g_topo_w"].T
        + dsp_logits @ params["g_sp_w"].T
    )
    dz_g2 = dh_g2 * _dsilu(z_g2, sig_g2)
    grads["g_w2"] = h_g1_d.T @ dz_g2
    grads["g_b2"] = dz_g2.sum(axis=0)
    dh_g1_d = dz_g2 @ params["g_w2"].T
    dh_g1 = dh_g1_d * m_g1 if m_g1 is not None else dh_g1_d
    dz_g1 = dh_g1 * _dsilu(z_g1, sig_g1)
    grads["g_w1"] = q_geo.T @ dz_g1
    grads["g_b1"] = dz_g1.sum(axis=0)

    return loss, grads


def predict_v3(ds, ag, params, cfg: ApexV3Config, batch_size: int = 1024) -> np.ndarray:
    n = len(ds["y"])
    out = np.empty((n, S), dtype=np.float32)
    for start in range(0, n, batch_size):
        idx = np.arange(start, min(n, start + batch_size), dtype=np.int32)
        p, _ = forward_backward_v3(ds, ag, params, idx, cfg, training=False)
        out[start : start + len(idx)] = p
    return out


def train_v3(
    name: str,
    cfg: ApexV3Config,
    epochs: int = 24,
    batch_size: int = 640,
    lr_max: float = 0.0042,
    weight_decay: float = 3e-4,
    seed: int = 101,
    soft_targets: Optional[np.ndarray] = None,
    soft_alpha: float = 0.0,
):
    EXP_V3_DIR.mkdir(parents=True, exist_ok=True)
    g = load_metro_graph(ROOT)
    ag = build_apex_graph(g)
    val_splits = {n: load_ds(n) for n in VAL_NAMES}
    ds_base, _ = load_ds("train_base")
    ds_extra, _ = load_ds("train_extra")
    train_ds = merge_datasets([ds_base, ds_extra])

    params = init_v3_params(cfg, seed=seed)
    print(f"\n================ V3 RUN {name} (params={count_params(params)}, layers={cfg.n_set_layers}, lam_nov={cfg.lambda_nov}) ================", flush=True)
    m = {k: np.zeros_like(v) for k, v in params.items()}
    v = {k: np.zeros_like(val) for k, val in params.items()}
    ema = {k: val.copy() for k, val in params.items()}

    rng = np.random.default_rng(seed + 999)
    n_train = len(train_ds["y"])
    steps_per_ep = max(1, (n_train + batch_size - 1) // batch_size)
    total_steps = epochs * steps_per_ep
    warmup_steps = max(1, int(0.08 * total_steps))

    best_score = float("inf")
    best_params = None
    history = []
    step = 0
    t0 = time.perf_counter()

    for ep in range(1, epochs + 1):
        perm = rng.permutation(n_train)
        ep_loss = 0.0
        ep_batches = 0
        for start in range(0, n_train, batch_size):
            step += 1
            idx = perm[start : start + batch_size]
            st = soft_targets[idx] if soft_targets is not None else None
            loss, grads = forward_backward_v3(
                train_ds, ag, params, idx, cfg, training=True, rng=rng, soft_targets=st, soft_alpha=soft_alpha
            )
            ep_loss += loss
            ep_batches += 1

            gnorm = math.sqrt(sum(float((g0 * g0).sum()) for g0 in grads.values()))
            clip = 2.0 / gnorm if gnorm > 2.0 else 1.0
            if step <= warmup_steps:
                lr = lr_max * (step / warmup_steps)
            else:
                prog = (step - warmup_steps) / max(1, total_steps - warmup_steps)
                lr = lr_max * (0.04 + 0.96 * 0.5 * (1.0 + math.cos(math.pi * prog)))

            b1c = 1.0 - 0.9 ** step
            b2c = 1.0 - 0.999 ** step
            ema_decay = min(0.994, (1.0 + step) / (10.0 + step))
            for k in params:
                gg = grads[k] * clip
                m[k] = 0.9 * m[k] + 0.1 * gg
                v[k] = 0.999 * v[k] + 0.001 * (gg * gg)
                if params[k].ndim >= 2:
                    params[k] *= 1.0 - lr * weight_decay
                params[k] -= lr * (m[k] / b1c) / (np.sqrt(v[k] / b2c) + 1e-8)
                ema[k] = ema_decay * ema[k] + (1.0 - ema_decay) * params[k]

        if ep < epochs - 5 and ep % 2 == 1 and ep > 1:
            continue

        cand_ema = fp16_round(ema)
        res = {}
        sc = 0.0
        for sname, (vds, vusers) in val_splits.items():
            me = eval_metrics(predict_v3(vds, ag, cand_ema, cfg), vds, vusers, fast=True)
            res[sname] = me
            sc += VAL_WEIGHTS[sname] * me["nll"]
        chosen = cand_ema
        if ep >= epochs - 5:
            cand_raw = fp16_round(params)
            res_r = {}
            sc_r = 0.0
            for sname, (vds, vusers) in val_splits.items():
                mr = eval_metrics(predict_v3(vds, ag, cand_raw, cfg), vds, vusers, fast=True)
                res_r[sname] = mr
                sc_r += VAL_WEIGHTS[sname] * mr["nll"]
            if sc_r < sc:
                sc, res, chosen = sc_r, res_r, cand_raw

        if sc < best_score:
            best_score = sc
            best_params = {k: v.copy() for k, v in chosen.items()}

        history.append({"epoch": ep, "train_loss": ep_loss / ep_batches, "val_score": sc, "metrics": res})
        parts = [f"ep{ep:02d} tr={ep_loss/ep_batches:.4f} comb={sc:.4f}{'*' if sc==best_score else ''}"]
        for sname, mdict in res.items():
            parts.append(f"{sname}:{mdict['top1']*100:.2f}%/u5={mdict['unseen5']*100:.1f}%/nll={mdict['nll']:.4f}")
        print(" | ".join(parts), flush=True)

    # Exact stable final validation metrics & save
    exact_res = {}
    exact_sc = 0.0
    for sname, (vds, vusers) in val_splits.items():
        m_ex = eval_metrics(predict_v3(vds, ag, best_params, cfg), vds, vusers, fast=False)
        exact_res[sname] = m_ex
        exact_sc += VAL_WEIGHTS[sname] * m_ex["nll"]

    np.savez(EXP_V3_DIR / f"{name}.npz", **best_params)
    best_ep = int(min(history, key=lambda h: h["val_score"])["epoch"])
    meta = {
        "name": name,
        "params_count": count_params(best_params),
        "cfg": cfg.__dict__,
        "best_epoch": best_ep,
        "best_val_score": exact_sc,
        "best_val_metrics": exact_res,
        "history": history,
    }
    (EXP_V3_DIR / f"{name}.json").write_text(json.dumps(meta, indent=2))
    print(f"Finished {name} in {time.perf_counter()-t0:.1f}s | best_ep={best_ep} val_comb={exact_sc:.4f}", flush=True)


def gradcheck_v3():
    g = load_metro_graph(ROOT)
    ag = build_apex_graph(g)
    ds, _ = load_ds("val")
    cfg = ApexV3Config(d_mem=16, n_heads=4, n_set_layers=2, d_geo1=16, d_geo2=12, d_gate=12, lambda_nov=0.55, dropout=0.0, prior_drop=0.0, cal_drop=0.0)
    params = init_v3_params(cfg, seed=7)
    # Zero out stop-grad boundary weights (last 3 inputs of m_wx1 & last 9 inputs of gt_w1) for exact check
    params["m_wx1"][-3:, :] = 0.0
    params["gt_w1"][-9:, :] = 0.0
    idx = np.arange(48, dtype=np.int32)
    loss0, grads = forward_backward_v3(ds, ag, params, idx, cfg, training=True)
    y = ds["y"][idx]
    nov = ds["novel"][idx]
    n_nov = int(nov.sum())

    def full_obj():
        p, aux = forward_backward_v3(ds, ag, params, idx, cfg, training=False)
        l_main = float(-np.log(np.maximum(p[np.arange(len(idx)), y], 1e-10)).mean())
        # Compute exact P_nov[y] for aux loss
        seen = np.zeros((len(idx), S), dtype=bool)
        beg, end = ds["offsets"][idx], ds["offsets"][idx + 1]
        for bi in range(len(idx)):
            if end[bi] > beg[bi]:
                seen[bi, ds["cand_s"][beg[bi] : end[bi]]] = True
        u_mask = ~seen
        u_mask[np.arange(len(idx)), ds["orig"][idx]] = False
        P_sp = aux["P_sp"]
        P_nov = (P_sp * u_mask) / np.maximum((P_sp * u_mask).sum(1, keepdims=True), 1e-12)
        l_aux = cfg.lambda_nov * float(-np.log(np.maximum(P_nov[nov, y[nov]], 1e-10)).mean()) if n_nov > 0 else 0.0
        return l_main + l_aux

    rng = np.random.default_rng(123)
    eps = 1e-2
    worst = (0.0, "")
    for k, w in params.items():
        if k in ("m_wx1", "gt_w1"):
            continue
        fw = w.ravel()
        fg = grads[k].ravel()
        for ci in rng.choice(len(fw), size=min(3, len(fw)), replace=False):
            ov = float(fw[ci])
            fw[ci] = ov + eps
            l1 = full_obj()
            fw[ci] = ov - eps
            l2 = full_obj()
            fw[ci] = ov
            num = (l1 - l2) / (2 * eps)
            ana = float(fg[ci])
            err = abs(num - ana) / max(1e-3, abs(num) + abs(ana))
            if err > worst[0]:
                worst = (err, f"{k}[{ci}] ana={ana:.6f} num={num:.6f}")
    print(f"V3 Gradcheck (2-layer Pre-Norm RMSNorm Set-Transformer + 4-Expert Spatial + AuxNov): params={count_params(init_v3_params(ApexV3Config()))}, max_rel_err={worst[0]:.5f} ({worst[1]})")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "gradcheck"
    if cmd == "gradcheck":
        gradcheck_v3()
    elif cmd == "train":
        name = sys.argv[2]
        dm = int(sys.argv[3]) if len(sys.argv) > 3 else 64
        seed = int(sys.argv[4]) if len(sys.argv) > 4 else 101
        eps = int(sys.argv[5]) if len(sys.argv) > 5 else 24
        cfg = ApexV3Config(
            d_mem=dm,
            d_geo1=80 if dm <= 64 else 96,
            d_geo2=64 if dm <= 64 else 72,
            d_gate=40 if dm <= 64 else 48,
            dropout=0.12 if dm <= 64 else 0.14,
        )
        train_v3(name, cfg, epochs=eps, seed=seed)
    elif cmd == "distill":
        # distill <student_name> <d_mem> <alpha> <teacher_path1> <teacher_path2> ...
        sname, dm, alpha = sys.argv[2], int(sys.argv[3]), float(sys.argv[4])
        teachers = sys.argv[5:]
        g = load_metro_graph(ROOT)
        ag = build_apex_graph(g)
        val_splits = {n: load_ds(n) for n in VAL_NAMES}
        ds_base, _ = load_ds("train_base")
        ds_extra, _ = load_ds("train_extra")
        train_ds = merge_datasets([ds_base, ds_extra])

        def load_any(path_str):
            p = Path(path_str)
            meta = json.loads(p.with_suffix(".json").read_text())
            par = dict(np.load(p.with_suffix(".npz")))
            if "n_set_layers" in meta["cfg"]:
                return par, ApexV3Config(**meta["cfg"]), predict_v3
            else:
                from apex_model import ApexConfig, predict_all
                return par, ApexConfig(**meta["cfg"]), predict_all

        print(f"Evaluating {len(teachers)}-model teacher ensemble on validation splits...", flush=True)
        ens_sc = 0.0
        for vn, (vds, vusers) in val_splits.items():
            ps = np.zeros((len(vds["y"]), S), dtype=np.float32)
            for tp in teachers:
                par, c0, fn = load_any(tp)
                ps += fn(vds, ag, par, c0)
            ps /= len(teachers)
            m = eval_metrics(ps, vds, vusers, fast=False)
            ens_sc += VAL_WEIGHTS[vn] * m["nll"]
            print(f"  [ENSEMBLE] {vn:14s}: Top1={m['top1']*100:6.2f}%  Top5={m['top5']*100:6.2f}%  Unseen5={m['unseen5']*100:6.2f}%  NLL={m['nll']:.4f}  ECE={m['ece']:.4f}", flush=True)
        print(f"  [ENSEMBLE] combined val NLL = {ens_sc:.4f}", flush=True)

        soft_tr = np.zeros((len(train_ds["y"]), S), dtype=np.float32)
        for tp in teachers:
            par, c0, fn = load_any(tp)
            soft_tr += fn(train_ds, ag, par, c0)
        soft_tr /= len(teachers)

        scfg = ApexV3Config(d_mem=dm, d_geo1=80 if dm <= 64 else 96, d_geo2=64 if dm <= 64 else 72, d_gate=40 if dm <= 64 else 48, dropout=0.06, prior_drop=0.04, cal_drop=0.10, lambda_nov=0.55)
        train_v3(sname, scfg, epochs=26, lr_max=0.0044, weight_decay=2e-4, seed=777, soft_targets=soft_tr, soft_alpha=alpha)
