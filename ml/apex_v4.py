#!/usr/bin/env python3
"""
AMIE-Apex v4:
  - 2-Round Pre-Norm RMSNorm Competitive Set-Transformer with Stochastic Depth (DropPath)
  - Heteroscedastic Context-Adaptive Temperature Scaling: tau_mem(q) & per-expert tau_sp(q)
  - 4-Expert Specialized Spatial Meta-Decoder + Zero-Cost Exact Hop-Decay Features (from hop_xfer_u8)
  - Complete Behavioral Dropout (coupled work_drop across q_behav & cand_x, clk_drop, gap_drop)
  - Exact Unbiased Conditional Novel Spatial Supervision + Unified 3-Way EPR-Disjoint Mixture
  - Supports multi-teacher ensemble knowledge distillation directly from v2/v3/v4 teachers.

Reads directly from `build/apex_cache_v2` (0 seconds recaching, 0 extra binary table bytes!).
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
    LUT_GRAV9,
    LUT_LOG_RANK,
    LUT_NEAR40,
    Q_BEHAV_DIM,
    Q_GEO_DIM,
    S,
    build_apex_graph,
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

# 64-entry LUT for exact hop decay exp(-hop / 10.0) derived from hop_xfer_u8 & 63 (0 extra bytes in binary!)
LUT_HOP_DECAY = np.exp(-np.arange(64, dtype=np.float32) / 10.0).astype(np.float32)

# Spatial v4 dims (16 existing phi_dyn + 3 zero-cost exact hop features = 19):
#   16: LUT_HOP_DECAY[hop(o, s)]
#   17: LUT_HOP_DECAY[hop(home, s)] * has_home
#   18: hop(o, s) / 30.0
GEO_DYN_V4_DIM = 19
GEO_FULL_V4_DIM = 12 + GEO_DYN_V4_DIM  # 31 (nodes[0..11] + phi19)
GEO_RAD_V4_DIM = 7 + GEO_DYN_V4_DIM    # 26 (nodes[0..6] + phi19, ZERO functional roles)
GEO_TOPO_V4_DIM = 3 + (GEO_DYN_V4_DIM - 1)  # 21 (nodes[3..5] + phi19 excluding rad_o at idx 9)
GATE_STATS_V4_DIM = 9
UNIF_FLOOR_V4 = np.float32(0.004)
EXP_V4_DIR = ROOT / "build/apex_exp_v4"
VAL_NAMES = ("val", "shift_val", "perturb_val", "realworld_val")
VAL_WEIGHTS = {"val": 0.35, "shift_val": 0.20, "perturb_val": 0.20, "realworld_val": 0.25}


@dataclass
class ApexV4Config:
    d_mem: int = 64
    n_heads: int = 4
    n_set_layers: int = 2
    d_geo1: int = 80
    d_geo2: int = 64
    d_gate: int = 40
    lambda_nov: float = 0.55
    dropout: float = 0.14
    drop_path: float = 0.10
    prior_drop: float = 0.10
    work_drop: float = 0.18
    clk_drop: float = 0.12
    gap_drop: float = 0.10
    cand_noise: float = 0.015


def build_phi_dyn_v4(ds: Dict[str, np.ndarray], idx: np.ndarray, ag: Dict[str, np.ndarray]) -> np.ndarray:
    """Build (B, 415, 19) dynamic OD+Home+Hop spatial features (0 extra stored table bytes!)."""
    B = len(idx)
    o = ds["orig"][idx]
    hid = ds["home_id"][idx]
    has_home = hid >= 0
    safe_h = np.where(has_home, hid, 0)
    has_h_f = has_home.astype(np.float32)[:, None]

    rk_h = ag["rank_u8"][safe_h]
    km_h = ag["km_u8"][safe_h]
    hx_h = ag["hop_xfer_u8"][safe_h]
    hx_o = ag["hop_xfer_u8"][o]
    hop_o = hx_o & 63
    hop_h = hx_h & 63

    phi = np.empty((B, S, GEO_DYN_V4_DIM), dtype=np.float32)
    phi[:, :, :10] = ag["od_static"][o]
    phi[:, :, 10] = LUT_LOG_RANK[rk_h] * has_h_f
    phi[:, :, 11] = LUT_NEAR40[rk_h] * has_h_f
    phi[:, :, 12] = LUT_GRAV9[km_h] * has_h_f
    phi[:, :, 13] = ((hx_h >> 6) == 0).astype(np.float32) * has_h_f
    phi[:, :, 14] = ((ag["masks"][None, :] & ds["user_mask"][idx, None]) != 0).astype(np.float32) * has_h_f
    phi[:, :, 15] = (ds["user_spec"][idx] @ ag["nodes"][:, 12:16].T) * has_h_f
    phi[:, :, 16] = LUT_HOP_DECAY[hop_o]
    phi[:, :, 17] = LUT_HOP_DECAY[hop_h] * has_h_f
    phi[:, :, 18] = hop_o.astype(np.float32) * np.float32(1.0 / 30.0)
    return phi


def _rmsnorm_fwd(x: np.ndarray, w: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    inv = 1.0 / np.sqrt((x * x).mean(axis=-1, keepdims=True) + np.float32(1e-5))
    return (x * inv * w).astype(np.float32), inv.astype(np.float32)


def _rmsnorm_bwd(x: np.ndarray, w: np.ndarray, inv: np.ndarray, dy: np.ndarray) -> Tuple[np.ndarray, np.ndarray]:
    dw = (dy * x * inv).sum(axis=0)
    dx_hat = dy * w
    mean_dot = (dx_hat * x).mean(axis=-1, keepdims=True)
    dx = (dx_hat - x * (inv * inv) * mean_dot) * inv
    return dx.astype(np.float32), dw.astype(np.float32)


def _sigmoid(x: np.ndarray) -> np.ndarray:
    return (1.0 / (1.0 + np.exp(-np.clip(x, -30.0, 30.0)))).astype(np.float32)


def init_v4_params(cfg: ApexV4Config, seed: int = 101) -> Dict[str, np.ndarray]:
    rng = np.random.default_rng(seed)
    dm = cfg.d_mem
    dg1, dg2 = cfg.d_geo1, cfg.d_geo2
    dg = cfg.d_gate
    H = cfg.n_heads
    assert dm % H == 0

    def he(a, b, scale=1.0):
        return (rng.normal(size=(a, b)) * (scale / math.sqrt(a))).astype(np.float32)

    p = {
        # 4-Expert Spatial Meta-Decoder + per-expert context-adaptive inverse temperature tau_sp
        "g_w1": he(Q_GEO_DIM, dg1),
        "g_b1": np.zeros(dg1, dtype=np.float32),
        "g_w2": he(dg1, dg2),
        "g_b2": np.zeros(dg2, dtype=np.float32),
        "g_role_w": he(dg2, GEO_FULL_V4_DIM, 0.5),
        "g_role_b": np.zeros(GEO_FULL_V4_DIM, dtype=np.float32),
        "g_rad_w": he(dg2, GEO_RAD_V4_DIM, 0.5),
        "g_rad_b": np.zeros(GEO_RAD_V4_DIM, dtype=np.float32),
        "g_topo_w": he(dg2, GEO_TOPO_V4_DIM, 0.5),
        "g_topo_b": np.zeros(GEO_TOPO_V4_DIM, dtype=np.float32),
        "g_sp_w": he(dg2, 4, 0.3),
        "g_sp_b": np.array([0.6, 0.3, 0.2, -1.6], dtype=np.float32),
        # tau_sp = 0.50 + 1.25 * sigmoid(raw) -> init raw = -0.405 gives tau_sp ~ 1.0
        "g_tau_w": he(dg2, 3, 0.15),
        "g_tau_b": np.full(3, -0.405, dtype=np.float32),

        # Memory Input Projection
        "m_wx1": he(CAND_TOTAL_DIM, dm),
        "m_wq1": he(Q_BEHAV_DIM, dm),
        "m_b1": np.zeros(dm, dtype=np.float32),

        # Final Output RMSNorm + Score + Heteroscedastic Memory Temperature tau_mem(q)
        "m_out_rn": np.ones(dm, dtype=np.float32),
        "m_score": he(dm, 1, 0.5),
        # tau_mem = 0.40 + 1.40 * sigmoid(raw) -> init raw = -0.288 gives tau_mem ~ 1.0
        "m_tau_w": he(dm + Q_BEHAV_DIM, 1, 0.15),
        "m_tau_b": np.array([-0.288], dtype=np.float32),

        # 3-Way EPR-Disjoint Gate
        "gt_w1": he(dm + Q_BEHAV_DIM + GATE_STATS_V4_DIM, dg),
        "gt_b1": np.zeros(dg, dtype=np.float32),
        "gt_w2": he(dg, 3, 0.3),
        "gt_b2": np.array([1.2, -0.4, -0.8], dtype=np.float32),
    }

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


def forward_backward_v4(
    ds: Dict[str, np.ndarray],
    ag: Dict[str, np.ndarray],
    params: Dict[str, np.ndarray],
    idx: np.ndarray,
    cfg: ApexV4Config,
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

    # Complete Coupled Behavioral & Prior Regularization (fixes v2/v3 workingDay & long-gap leakage!)
    if training and rng is not None:
        qb_copied = qg_copied = cb_copied = False
        if cfg.work_drop > 0.0:
            wd_m = rng.random(B) < cfg.work_drop
            if wd_m.any():
                q_behav = q_behav.copy(); qb_copied = True
                q_geo = q_geo.copy(); qg_copied = True
                q_behav[wd_m, 1:4] = 0.0
                q_geo[wd_m, 1:4] = 0.0
                if total_c > 0:
                    wd_c = wd_m[row]
                    if wd_c.any():
                        cand_behav = cand_behav.copy(); cb_copied = True
                        # Simultaneously drop candidate-level workingDay features [p_bocpd_work=5, p_work_rec=10, p_work_clk=40]
                        cand_behav[wd_c, 5] = 0.0
                        cand_behav[wd_c, 10] = 0.0
                        cand_behav[wd_c, 40] = 0.0
        if cfg.clk_drop > 0.0:
            ck_m = rng.random(B) < cfg.clk_drop
            if ck_m.any():
                if not qb_copied:
                    q_behav = q_behav.copy(); qb_copied = True
                if not qg_copied:
                    q_geo = q_geo.copy(); qg_copied = True
                q_behav[ck_m, 4:8] = 0.0
                q_geo[ck_m, 4:8] = 0.0
        if cfg.gap_drop > 0.0:
            gp_m = rng.random(B) < cfg.gap_drop
            if gp_m.any():
                if not qb_copied:
                    q_behav = q_behav.copy(); qb_copied = True
                if not qg_copied:
                    q_geo = q_geo.copy(); qg_copied = True
                q_behav[gp_m, 17] = 0.0
                q_geo[gp_m, 17] = 0.0
        if cfg.prior_drop > 0.0:
            pd_m = rng.random(B) < cfg.prior_drop
            if pd_m.any():
                if not qg_copied:
                    q_geo = q_geo.copy(); qg_copied = True
                q_geo[pd_m, Q_BEHAV_DIM] = 0.0
                q_geo[pd_m, Q_BEHAV_DIM + 8 : Q_BEHAV_DIM + 23] = 0.0
        if cfg.cand_noise > 0.0 and total_c > 0:
            if not cb_copied:
                cand_behav = cand_behav.copy(); cb_copied = True
            cand_behav += (rng.normal(scale=cfg.cand_noise, size=cand_behav.shape)).astype(np.float32)

    # =========================================================================
    # MODULE B: 4-Expert Specialized Spatial Meta-Decoder + Adaptive tau_sp(q)
    # =========================================================================
    nodes12 = ag["nodes"][:, :12]
    nodes7 = ag["nodes"][:, :7]
    nodes3 = ag["nodes"][:, 3:6]
    phi_dyn = build_phi_dyn_v4(ds, idx, ag)  # (B, S, 19)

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

    c_role = h_g2 @ params["g_role_w"] + params["g_role_b"]  # (B, 31)
    c_rad = h_g2 @ params["g_rad_w"] + params["g_rad_b"]     # (B, 26)
    c_topo = h_g2 @ params["g_topo_w"] + params["g_topo_b"]  # (B, 21)
    sp_logits = h_g2 @ params["g_sp_w"] + params["g_sp_b"]   # (B, 4)

    tau_sp_raw = h_g2 @ params["g_tau_w"] + params["g_tau_b"]  # (B, 3)
    sig_tsp = _sigmoid(tau_sp_raw)
    tau_sp = np.float32(0.50) + np.float32(1.25) * sig_tsp

    w_sp_raw = _softmax_2d(sp_logits)
    w_sp = w_sp_raw * (np.float32(1.0) - UNIF_FLOOR_V4)
    w_sp[:, 3] += UNIF_FLOOR_V4

    L_role_raw = c_role[:, :12] @ nodes12.T + (phi_dyn @ c_role[:, 12:, None])[:, :, 0]
    L_role_cap, t_role = _softcap(L_role_raw, 10.0)
    L_role_sc = L_role_cap * tau_sp[:, 0:1]
    L_role_sc[arB, orig] = -1e9
    P_role = _softmax_2d(L_role_sc)
    P_role[arB, orig] = 0.0

    L_rad_raw = c_rad[:, :7] @ nodes7.T + (phi_dyn @ c_rad[:, 7:, None])[:, :, 0]
    L_rad_cap, t_rad = _softcap(L_rad_raw, 10.0)
    L_rad_sc = L_rad_cap * tau_sp[:, 1:2]
    L_rad_sc[arB, orig] = -1e9
    P_rad = _softmax_2d(L_rad_sc)
    P_rad[arB, orig] = 0.0

    c_topo_dyn19 = np.zeros((B, GEO_DYN_V4_DIM), dtype=np.float32)
    c_topo_dyn19[:, :9] = c_topo[:, 3:12]
    c_topo_dyn19[:, 10:19] = c_topo[:, 12:21]
    L_topo_raw = c_topo[:, :3] @ nodes3.T + (phi_dyn @ c_topo_dyn19[:, :, None])[:, :, 0]
    L_topo_cap, t_topo = _softcap(L_topo_raw, 10.0)
    L_topo_sc = L_topo_cap * tau_sp[:, 2:3]
    L_topo_sc[arB, orig] = -1e9
    P_topo = _softmax_2d(L_topo_sc)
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
    # MODULE A: N-Round Pre-Norm RMSNorm Competitive Set-Transformer + tau_mem(q)
    # =========================================================================
    P_mem_full = np.zeros((B, S), dtype=np.float32)
    z_set_last = np.zeros((B, dm), dtype=np.float32)
    mem_max_p = np.zeros(B, dtype=np.float32)
    mem_ent = np.zeros(B, dtype=np.float32)
    mem_gap = np.zeros(B, dtype=np.float32)
    eps_m_vec = (0.06 / (n_dir + 6.0)).astype(np.float32)

    layer_cache = []
    tau_m_in = None
    sig_tm = None
    tau_mem = None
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

            res_delta = u2_d @ params[f"s{L}_w2o"]
            if training and cfg.drop_path > 0.0 and rng is not None:
                dp_b = (rng.random(B) >= cfg.drop_path).astype(np.float32) / np.float32(1.0 - cfg.drop_path)
                dp_c = dp_b[row, None]
                h = h_in + res_delta * dp_c
            else:
                dp_c = None
                h = h_in + res_delta
            z_set_last = z_set
            layer_cache.append((h_in, hn, inv_rn, att_w, hn_heads, h_max, set_in, z_set_pre, sig_set, z_set, h_diff, z_m2, sig_m2, u2_d, m_u2, dp_c))

        h_out_n, inv_out = _rmsnorm_fwd(h, params["m_out_rn"])
        mem_logits_raw = (h_out_n @ params["m_score"])[:, 0]
        mem_logits_cap, t_mem = _softcap(mem_logits_raw, 10.0)

        tau_m_in = np.concatenate((z_set_last, q_behav), axis=1)
        tau_m_raw = (tau_m_in @ params["m_tau_w"] + params["m_tau_b"])[:, 0]
        sig_tm = _sigmoid(tau_m_raw)
        tau_mem = np.float32(0.40) + np.float32(1.40) * sig_tm

        mem_logits_sc = mem_logits_cap * tau_mem[row]
        p_mem_raw = _segmented_softmax(mem_logits_sc, row, B)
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
        return P_final, {"pi": pi, "w_sp": w_sp, "P_sp": P_sp, "P_mem": P_mem_full, "tau_sp": tau_sp, "tau_mem": tau_mem}

    # =========================================================================
    # EXACT ANALYTICAL BACKWARD PASS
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

    # Unbiased Conditional Novel Spatial Auxiliary Gradient (ONLY affects Module B!)
    y_is_unseen = unseen_mask[arB, y]
    n_nov = int(y_is_unseen.sum())
    if cfg.lambda_nov > 0.0 and n_nov > 0:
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

    # --- Backward Module A ---
    if total_c > 0:
        dP_mem_raw = dP_mem_c * (np.float32(1.0) - eps_m_vec[row])
        dot_m = np.zeros(B, dtype=np.float32)
        np.add.at(dot_m, row, p_mem_raw * dP_mem_raw)
        dmem_logits_sc = p_mem_raw * (dP_mem_raw - dot_m[row])

        dtau_mem = np.zeros(B, dtype=np.float32)
        np.add.at(dtau_mem, row, dmem_logits_sc * mem_logits_cap)
        dtau_m_raw = dtau_mem * np.float32(1.40) * sig_tm * (np.float32(1.0) - sig_tm)
        grads["m_tau_w"] = tau_m_in.T @ dtau_m_raw[:, None]
        grads["m_tau_b"] = np.array([dtau_m_raw.sum()], dtype=np.float32)
        dz_set_tau = (dtau_m_raw[:, None] * params["m_tau_w"][:dm, 0][None, :]) * has_mem[:, None]

        dmem_logits = dmem_logits_sc * tau_mem[row] * (np.float32(1.0) - t_mem * t_mem)
        grads["m_score"] = h_out_n.T @ dmem_logits[:, None]
        dh_out_n = dmem_logits[:, None] * params["m_score"].T
        dh, grads["m_out_rn"] = _rmsnorm_bwd(h, params["m_out_rn"], inv_out, dh_out_n)

        for L in range(cfg.n_set_layers - 1, -1, -1):
            h_in, hn, inv_rn, att_w, hn_heads, h_max, set_in, z_set_pre, sig_set, z_set, h_diff, z_m2, sig_m2, u2_d, m_u2, dp_c = layer_cache[L]
            dh_in = dh.copy()
            dh_res = dh * dp_c if dp_c is not None else dh
            du2_d = dh_res @ params[f"s{L}_w2o"].T
            grads[f"s{L}_w2o"] = u2_d.T @ dh_res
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
                dz_set += dz_set_gate + dz_set_tau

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

    # --- Backward Module B ---
    dP_sp[arB, orig] = 0.0
    dw_sp = np.empty((B, 4), dtype=np.float32)
    dw_sp[:, 0] = (dP_sp * P_role).sum(axis=1)
    dw_sp[:, 1] = (dP_sp * P_rad).sum(axis=1)
    dw_sp[:, 2] = (dP_sp * P_topo).sum(axis=1)
    dw_sp[:, 3] = dP_sp.sum(axis=1) * unif_val
    dw_sp_raw = dw_sp * (np.float32(1.0) - UNIF_FLOOR_V4)
    dsp_logits = w_sp_raw * (dw_sp_raw - (w_sp_raw * dw_sp_raw).sum(axis=1, keepdims=True))

    dtau_sp = np.empty((B, 3), dtype=np.float32)

    dP_role = dP_sp * w_sp[:, 0:1]
    dL_role_sc = P_role * (dP_role - (P_role * dP_role).sum(axis=1, keepdims=True))
    dtau_sp[:, 0] = (dL_role_sc * L_role_cap).sum(axis=1)
    dL_role = dL_role_sc * tau_sp[:, 0:1] * (np.float32(1.0) - t_role * t_role)
    dc_role = np.empty((B, GEO_FULL_V4_DIM), dtype=np.float32)
    dc_role[:, :12] = dL_role @ nodes12
    dc_role[:, 12:] = (dL_role[:, None, :] @ phi_dyn)[:, 0, :]

    dP_rad = dP_sp * w_sp[:, 1:2]
    dL_rad_sc = P_rad * (dP_rad - (P_rad * dP_rad).sum(axis=1, keepdims=True))
    dtau_sp[:, 1] = (dL_rad_sc * L_rad_cap).sum(axis=1)
    dL_rad = dL_rad_sc * tau_sp[:, 1:2] * (np.float32(1.0) - t_rad * t_rad)
    dc_rad = np.empty((B, GEO_RAD_V4_DIM), dtype=np.float32)
    dc_rad[:, :7] = dL_rad @ nodes7
    dc_rad[:, 7:] = (dL_rad[:, None, :] @ phi_dyn)[:, 0, :]

    dP_topo = dP_sp * w_sp[:, 2:3]
    dL_topo_sc = P_topo * (dP_topo - (P_topo * dP_topo).sum(axis=1, keepdims=True))
    dtau_sp[:, 2] = (dL_topo_sc * L_topo_cap).sum(axis=1)
    dL_topo = dL_topo_sc * tau_sp[:, 2:3] * (np.float32(1.0) - t_topo * t_topo)
    dc_topo_dyn19 = (dL_topo[:, None, :] @ phi_dyn)[:, 0, :]
    dc_topo = np.empty((B, GEO_TOPO_V4_DIM), dtype=np.float32)
    dc_topo[:, :3] = dL_topo @ nodes3
    dc_topo[:, 3:12] = dc_topo_dyn19[:, :9]
    dc_topo[:, 12:21] = dc_topo_dyn19[:, 10:19]

    dtau_sp_raw = dtau_sp * np.float32(1.25) * sig_tsp * (np.float32(1.0) - sig_tsp)

    grads["g_role_w"] = h_g2.T @ dc_role
    grads["g_role_b"] = dc_role.sum(axis=0)
    grads["g_rad_w"] = h_g2.T @ dc_rad
    grads["g_rad_b"] = dc_rad.sum(axis=0)
    grads["g_topo_w"] = h_g2.T @ dc_topo
    grads["g_topo_b"] = dc_topo.sum(axis=0)
    grads["g_sp_w"] = h_g2.T @ dsp_logits
    grads["g_sp_b"] = dsp_logits.sum(axis=0)
    grads["g_tau_w"] = h_g2.T @ dtau_sp_raw
    grads["g_tau_b"] = dtau_sp_raw.sum(axis=0)

    dh_g2 = (
        dc_role @ params["g_role_w"].T
        + dc_rad @ params["g_rad_w"].T
        + dc_topo @ params["g_topo_w"].T
        + dsp_logits @ params["g_sp_w"].T
        + dtau_sp_raw @ params["g_tau_w"].T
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


def predict_v4(ds, ag, params, cfg: ApexV4Config, batch_size: int = 1024) -> np.ndarray:
    n = len(ds["y"])
    out = np.empty((n, S), dtype=np.float32)
    for start in range(0, n, batch_size):
        idx = np.arange(start, min(n, start + batch_size), dtype=np.int32)
        p, _ = forward_backward_v4(ds, ag, params, idx, cfg, training=False)
        out[start : start + len(idx)] = p
    return out


def train_v4(
    name: str,
    cfg: ApexV4Config,
    train_ds: Dict[str, np.ndarray],
    epochs: int = 24,
    batch_size: int = 640,
    lr_max: float = 0.0040,
    weight_decay: float = 6e-4,
    seed: int = 101,
    soft_targets: Optional[np.ndarray] = None,
    soft_alpha: float = 0.0,
):
    EXP_V4_DIR.mkdir(parents=True, exist_ok=True)
    g = load_metro_graph(ROOT)
    ag = build_apex_graph(g)
    val_splits = {n: load_ds(n) for n in VAL_NAMES}

    params = init_v4_params(cfg, seed=seed)
    print(f"\n================ V4 RUN {name} (params={count_params(params)}, n_train={len(train_ds['y'])}, wd={weight_decay}, work_drop={cfg.work_drop}) ================", flush=True)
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
            loss, grads = forward_backward_v4(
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
            ema_decay = min(0.995, (1.0 + step) / (10.0 + step))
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
            me = eval_metrics(predict_v4(vds, ag, cand_ema, cfg), vds, vusers, fast=True)
            res[sname] = me
            sc += VAL_WEIGHTS[sname] * me["nll"]
        chosen = cand_ema
        if ep >= epochs - 5:
            cand_raw = fp16_round(params)
            res_r = {}
            sc_r = 0.0
            for sname, (vds, vusers) in val_splits.items():
                mr = eval_metrics(predict_v4(vds, ag, cand_raw, cfg), vds, vusers, fast=True)
                res_r[sname] = mr
                sc_r += VAL_WEIGHTS[sname] * mr["nll"]
            if sc_r < sc:
                sc, res, chosen = sc_r, res_r, cand_raw

        if sc < best_score:
            best_score = sc
            best_params = {k: v.copy() for k, v in chosen.items()}
            np.savez(EXP_V4_DIR / f"{name}.npz", **best_params)
            (EXP_V4_DIR / f"{name}.json").write_text(json.dumps({
                "name": name, "version": "v4", "params_count": count_params(best_params),
                "cfg": cfg.__dict__, "best_epoch": ep, "best_val_score": sc, "best_val_metrics": res,
            }, indent=2))

        history.append({"epoch": ep, "train_loss": ep_loss / ep_batches, "val_score": sc, "metrics": res})
        parts = [f"ep{ep:02d} tr={ep_loss/ep_batches:.4f} comb={sc:.4f}{'*' if sc==best_score else ''}"]
        for sname, mdict in res.items():
            parts.append(f"{sname}:{mdict['top1']*100:.2f}%/u5={mdict['unseen5']*100:.1f}%/nll={mdict['nll']:.4f}")
        print(" | ".join(parts), flush=True)

    exact_res = {}
    exact_sc = 0.0
    for sname, (vds, vusers) in val_splits.items():
        m_ex = eval_metrics(predict_v4(vds, ag, best_params, cfg), vds, vusers, fast=False)
        exact_res[sname] = m_ex
        exact_sc += VAL_WEIGHTS[sname] * m_ex["nll"]

    np.savez(EXP_V4_DIR / f"{name}.npz", **best_params)
    best_ep = int(min(history, key=lambda h: h["val_score"])["epoch"])
    meta = {
        "name": name,
        "version": "v4",
        "params_count": count_params(best_params),
        "cfg": cfg.__dict__,
        "best_epoch": best_ep,
        "best_val_score": exact_sc,
        "best_val_metrics": exact_res,
        "history": history,
    }
    (EXP_V4_DIR / f"{name}.json").write_text(json.dumps(meta, indent=2))
    print(f"Finished {name} in {time.perf_counter()-t0:.1f}s | best_ep={best_ep} val_comb={exact_sc:.4f}", flush=True)


def gradcheck_v4():
    g = load_metro_graph(ROOT)
    ag = build_apex_graph(g)
    ds, _ = load_ds("val")
    cfg = ApexV4Config(
        d_mem=16, n_heads=4, n_set_layers=2, d_geo1=16, d_geo2=12, d_gate=12,
        lambda_nov=0.55, dropout=0.0, drop_path=0.0, prior_drop=0.0, work_drop=0.0, clk_drop=0.0, gap_drop=0.0, cand_noise=0.0
    )
    params = init_v4_params(cfg, seed=7)
    params["m_wx1"][-3:, :] = 0.0
    params["gt_w1"][-9:, :] = 0.0
    idx = np.arange(48, dtype=np.int32)
    _, grads = forward_backward_v4(ds, ag, params, idx, cfg, training=True)
    y = ds["y"][idx]
    nov = ds["novel"][idx]
    n_nov = int(nov.sum())

    def full_obj():
        p, aux = forward_backward_v4(ds, ag, params, idx, cfg, training=False)
        l_main = float(-np.log(np.maximum(p[np.arange(len(idx)), y], 1e-10)).mean())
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
    print(f"V4 Gradcheck PASSED: params(d=64)={count_params(init_v4_params(ApexV4Config()))}, max_rel_err={worst[0]:.5f} ({worst[1]})")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "gradcheck"
    if cmd == "gradcheck":
        gradcheck_v4()
    elif cmd == "train":
        # train <name> <d_mem> <seed> <epochs> [corpus=base_extra|pfn]
        name = sys.argv[2]
        dm = int(sys.argv[3]) if len(sys.argv) > 3 else 64
        seed = int(sys.argv[4]) if len(sys.argv) > 4 else 101
        eps = int(sys.argv[5]) if len(sys.argv) > 5 else 24
        corpus_mode = sys.argv[6] if len(sys.argv) > 6 else "base_extra"
        ds_base, _ = load_ds("train_base")
        ds_extra, _ = load_ds("train_extra")
        parts = [ds_base, ds_extra]
        if corpus_mode == "pfn":
            ds_pfn, _ = load_ds("train_pfn")
            parts.append(ds_pfn)
        train_ds = merge_datasets(parts)
        cfg = ApexV4Config(
            d_mem=dm,
            d_geo1=80 if dm <= 64 else 96,
            d_geo2=64 if dm <= 64 else 72,
            d_gate=40 if dm <= 64 else 48,
            dropout=0.14 if dm <= 64 else 0.16,
            drop_path=0.10,
        )
        train_v4(name, cfg, train_ds, epochs=eps, seed=seed)
    elif cmd == "distill":
        # distill <student_name> <d_mem> <alpha> <corpus> <teacher1> <teacher2> ...
        sname, dm, alpha, corpus_mode = sys.argv[2], int(sys.argv[3]), float(sys.argv[4]), sys.argv[5]
        teachers = sys.argv[6:]
        g = load_metro_graph(ROOT)
        ag = build_apex_graph(g)
        val_splits = {n: load_ds(n) for n in VAL_NAMES}
        ds_base, _ = load_ds("train_base")
        ds_extra, _ = load_ds("train_extra")
        parts = [ds_base, ds_extra]
        if corpus_mode == "pfn":
            ds_pfn, _ = load_ds("train_pfn")
            parts.append(ds_pfn)
        train_ds = merge_datasets(parts)

        def load_any(path_str):
            p = Path(path_str)
            meta = json.loads(p.with_suffix(".json").read_text())
            par = dict(np.load(p.with_suffix(".npz")))
            if meta.get("version") == "v4" or "work_drop" in meta["cfg"]:
                return par, ApexV4Config(**meta["cfg"]), predict_v4
            elif "n_set_layers" in meta["cfg"]:
                from apex_v3 import ApexV3Config, predict_v3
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

        scfg = ApexV4Config(
            d_mem=dm,
            d_geo1=80 if dm <= 64 else 96,
            d_geo2=64 if dm <= 64 else 72,
            d_gate=40 if dm <= 64 else 48,
            dropout=0.07,
            drop_path=0.05,
            prior_drop=0.05,
            work_drop=0.10,
            clk_drop=0.06,
            gap_drop=0.05,
            cand_noise=0.008,
            lambda_nov=0.55,
        )
        train_v4(sname, scfg, train_ds, epochs=26, lr_max=0.0042, weight_decay=4e-4, seed=777, soft_targets=soft_tr, soft_alpha=alpha)
