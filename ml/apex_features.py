#!/usr/bin/env python3
"""
AMIE-Apex v2 Feature & Exact Non-Parametric Bayesian Core.

Strictly causal (u < t), zero archetype/seed/length leakage, bit-exact Dart AOT parity.

Upgrades in v2 (motivated by X-ray diagnostics on val, shift_val, perturb_val, realworld_val):
  1. Explicit 11-hypothesis Periodic-BMA winning-family posteriors [w_work, w_wd5, w_dow7, w_shift]
     (both undiscounted & discounted) -> model knows IN-CONTEXT whether this user obeys workingDay,
     weekday<=5, custom day%7 (Mon/Wed/Fri or polycentric), or rotating shift cycles (2..6d / 2-on-2-off)!
  2. Joint Workday x Circular-Clock (p_work_clk) & Weekday x Circular-Clock (p_dow_clk) posteriors,
     plus strictly Post-Long-Gap posterior (p_post_gap) and Pre-vs-Post-Gap cosine agreement!
  3. Online Causal Prequential Surprise / Predictability Meter (emp_preq_nll) -> automatically
     calibrates confidence down for erratic/exploratory users without hurting deterministic commuters!
  4. Unique-OD Empirical-Bayes Spatial Alignment Factors (computed over UNIQUE OD pairs rather than
     repeated commute counts!) + Same-Workday Role Profile + Visited-Role Coverage + Home-Km/Line!
"""

from __future__ import annotations

import math
from functools import lru_cache
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np

from data_gen import shanghai_clock, working_day
from graph_features import load_metro_graph
from realworld_gen import build_topology_extras

S = 415
MAX_HIST = 96

# Precomputed 256-entry LUTs matching Dart O(1) lookup tables
_KM_VALS = np.arange(256, dtype=np.float32) * (76.5 / 255.0)
LUT_GRAV9 = np.exp(-np.abs(_KM_VALS - 9.0) / 14.0).astype(np.float32)
LUT_KM_SHORT = np.exp(-_KM_VALS / 5.0).astype(np.float32)
LUT_KM_LONG = np.exp(-_KM_VALS / 22.0).astype(np.float32)

_RK_VALS = np.arange(256, dtype=np.float32)
LUT_NEAR40 = (1.0 / (1.0 + np.exp(np.clip((_RK_VALS - 40.5) / 3.0, -60.0, 60.0)))).astype(np.float32)
LUT_NEAR15 = (1.0 / (1.0 + np.exp(np.clip((_RK_VALS - 15.5) / 2.5, -60.0, 60.0)))).astype(np.float32)
LUT_LOG_RANK = (-np.log1p(_RK_VALS) / 5.5).astype(np.float32)
LUT_RAD = ((-12.0 + np.arange(256, dtype=np.float32) * (11.5 / 255.0)) / 6.0 + 1.0).astype(np.float32)

# Spatial feature dimensions (v2):
#   Static nodes[s, 0:12] (12 dims): log_prior, hub, line_int, is_xfer, n_lines, pagerank, radial, cbd, uni, lei, super_hub, res
#   Dynamic OD + Home features phi_dyn (16 dims):
#     0..9  : od_static[o] -> same_line, one_xfer, xfer/3, grav9, km_short, km_long, near40_o, near15_o, log_rank_o, rad_o
#     10    : LUT_LOG_RANK[rank_u8[home, s]]
#     11    : LUT_NEAR40[rank_u8[home, s]]
#     12    : LUT_GRAV9[km_u8[home, s]]
#     13    : same_line(home, s)
#     14    : same_line_as_user(s)
#     15    : spectral_corridor_sim(s, user_spec)
#   Total phi_full = 12 + 16 = 28 dims!
#   phi_topo (18 dims, ZERO station_prior & ZERO functional roles!):
#     static nodes[:, 3:6] (3 dims) + phi_dyn[:, [0..8, 10..15]] (15 dims; excludes rad_o at idx 9!)
GEO_STATIC_DIM = 12
GEO_DYN_DIM = 16
GEO_FULL_DIM = GEO_STATIC_DIM + GEO_DYN_DIM  # 28
GEO_TOPO_DIM = 3 + 15                        # 18

# Behavioral query dims (46):
#   0..11 : bias, cur_work, cur_wd5, holiday_override, sin_t, cos_t, sin2t, cos2t, sin_dow, cos_dow, rel_sin, rel_cos
#   12..22: log1p(n_past), log1p(n_dir), log1p(n_cand), log_gap_h, log_gap_d, was_long_gap, is_chained, n_today, o_is_home, log_orig_o, log_dest_o
#   23..35: emp_nov_all, emp_nov_o, emp_nov_rec12, emp_imm_all, emp_imm_o, emp_ent_o, emp_uniq_o,
#           nonstat_full, nonstat_disc, short_all, short_work, log_run_all, anchor_shift
#   36..45: BMA winning-family posteriors [wf_work, wf_wd5, wf_dow7, wf_shift, wd_work, wd_dow7, wd_shift],
#           gap_agree (pre vs post >14d gap), has_post_gap, emp_preq_nll_norm (online surprise meter!)
Q_BEHAV_DIM = 46

# Spatial query dims (76):
#   Q_BEHAV(46) + unique-OD Bayes factors & empirical dist(8) + user_roles_all(5)
#   + user_roles_same_work(5) + visited_role_cov(5) + origin_node(7)
Q_GEO_DIM = Q_BEHAV_DIM + 8 + 5 + 5 + 5 + 7  # 76

# Per-candidate strictly behavioral features (44):
#   40 from v1 + [p_work_clk, p_dow_clk, p_post_gap, p_post_gap_valid]
CAND_BEHAV_DIM = 44


def build_apex_graph(g: Dict[str, object]) -> Dict[str, np.ndarray]:
    """Build exact compact uint8 + FP16 graph lookup assets for AMIE-Apex v2."""
    extras = build_topology_extras(g)
    km = g["km_dist"]
    hop = g["hop_dist"]
    min_xfer = extras["min_xfer"]
    rank_hop = extras["rank_hop"]
    rad_prob = extras["rad_prob"]
    gf = g["graph_features"]

    km_u8 = np.clip(np.rint(km * (255.0 / 76.5)), 0, 255).astype(np.uint8)
    hop_c = np.clip(np.rint(hop), 0, 63).astype(np.uint8)
    xfer_c = np.clip(min_xfer, 0, 3).astype(np.uint8)
    hop_xfer_u8 = ((xfer_c << 6) | hop_c).astype(np.uint8)
    rank_u8 = np.clip(rank_hop, 0, 255).astype(np.uint8)
    rad_log = np.log(np.maximum(rad_prob, 1e-12))
    rad_u8 = np.clip(np.rint((rad_log + 12.0) * (255.0 / 11.5)), 0, 255).astype(np.uint8)

    nodes = np.zeros((S, 16), dtype=np.float32)
    nodes[:, 0] = np.log(g["station_prior"])
    nodes[:, 1] = gf[:S, 22]  # hub_score
    nodes[:, 2] = gf[:S, 21]  # max_line_int
    nodes[:, 3] = gf[:S, 19]  # is_transfer
    nodes[:, 4] = gf[:S, 18]  # n_lines / 4
    nodes[:, 5] = gf[:S, 20]  # pagerank_norm / 3
    nodes[:, 6] = gf[:S, 2]   # radial_dist * 3
    for j, role_key in enumerate(("cbd", "university", "leisure", "super_hub", "residential")):
        nodes[:, 7 + j] = np.isin(np.arange(S), g["roles"][role_key]).astype(np.float32)
    nodes[:, 12:16] = gf[:S, 5:9] * 0.5
    nodes = nodes.astype(np.float16).astype(np.float32)

    xfer_mat = (hop_xfer_u8 >> 6).astype(np.float32)
    od_static = np.empty((S, S, 10), dtype=np.float32)
    od_static[:, :, 0] = (xfer_mat == 0).astype(np.float32)
    od_static[:, :, 1] = (xfer_mat == 1).astype(np.float32)
    od_static[:, :, 2] = xfer_mat / 3.0
    od_static[:, :, 3] = LUT_GRAV9[km_u8]
    od_static[:, :, 4] = LUT_KM_SHORT[km_u8]
    od_static[:, :, 5] = LUT_KM_LONG[km_u8]
    od_static[:, :, 6] = LUT_NEAR40[rank_u8]
    od_static[:, :, 7] = LUT_NEAR15[rank_u8]
    od_static[:, :, 8] = LUT_LOG_RANK[rank_u8]
    od_static[:, :, 9] = LUT_RAD[rad_u8]

    off_diag = ~np.eye(S, dtype=bool)
    refs = np.array([
        float(nodes[:, 0].mean()),
        float(od_static[:, :, 0][off_diag].mean()),
        float(od_static[:, :, 6][off_diag].mean()),
        float(od_static[:, :, 3][off_diag].mean()),
        float(od_static[:, :, 9][off_diag].mean()),
    ], dtype=np.float32).astype(np.float16).astype(np.float32)

    return {
        "km_u8": km_u8,
        "hop_xfer_u8": hop_xfer_u8,
        "rank_u8": rank_u8,
        "rad_u8": rad_u8,
        "nodes": nodes,
        "masks": g["line_masks"].astype(np.int64),
        "od_static": od_static,
        "refs": refs,
    }


@lru_cache(16384)
def clock_info(t_ms: int) -> Tuple[int, int, int, int, int]:
    dt = shanghai_clock(t_ms)
    return (
        dt.hour * 60 + dt.minute,
        1 if working_day(dt) else 0,
        1 if dt.isoweekday() <= 5 else 0,
        dt.isoweekday(),
        (t_ms + 28800000) // 86400000,
    )


def _periodic_bma(direct_chrono: List[Tuple[int, int, int, int]], today: int, cur_work: int, cur_wd5: int, gamma: float):
    """
    Exact causal online Bayesian Model Averaging over 11 calendar/periodic hypotheses:
      0: stationary, 1: workingDay, 2: wd5, 3: day%7, 4..8: day%2..6, 9..10: 2-on-2-off block A/B.
    Also tracks causal prequential NLL of the BMA ensemble (online predictability / surprise meter!).
    Returns: (post_dict, base_dict, wts_11, preq_nll)
    """
    n = len(direct_chrono)
    if n == 0:
        return {}, {}, [1.0] + [0.0] * 10, 1.5

    alpha = 0.40
    ev = [0.0] + [-math.log(10.0)] * 10
    bins: List[Dict[int, Dict[int, float]]] = [{} for _ in range(10)]
    g_cnt: Dict[int, float] = {}
    g_tot = 0.0
    ema_nll = 1.5

    def states(day: int, w: int, wd5: int):
        return (w, wd5, day % 7, day % 2, day % 3, day % 4, day % 5, day % 6, (day // 2) & 1, ((day + 1) // 2) & 1)

    for idx_k, (day, w, wd5, b) in enumerate(direct_chrono):
        marg = (g_cnt.get(b, 0.0) + 1.0 / 414.0) / (g_tot + 1.0)
        st = states(day, w, wd5)

        # Compute prequential predictive prob BEFORE updating (for online surprise meter when gamma == 1.0)
        if gamma == 1.0 and idx_k > 0:
            mx0 = max(ev)
            w0 = [math.exp(max(v - mx0, -60.0)) for v in ev]
            ws0 = sum(w0)
            p_pred = (w0[0] / ws0) * marg
            for j in range(10):
                row = bins[j].get(st[j])
                if row is None:
                    p_pred += (w0[j + 1] / ws0) * marg
                else:
                    p_pred += (w0[j + 1] / ws0) * (row.get(b, 0.0) + alpha * marg) / (row[-1] + alpha)
            step_nll = min(6.0, -math.log(max(p_pred, 1e-6)))
            ema_nll = step_nll if idx_k == 1 else (0.82 * ema_nll + 0.18 * step_nll)

        for j in range(10):
            row = bins[j].get(st[j])
            if row is not None:
                hits = row.get(b, 0.0)
                rtot = row[-1]
                p_j = (hits + alpha * marg) / (rtot + alpha)
                ev[j + 1] += math.log(max(p_j / marg, 1e-12))

        if gamma < 1.0:
            for j in range(10):
                ev[j + 1] *= gamma
                for row in bins[j].values():
                    for k in list(row.keys()):
                        row[k] *= gamma
            for k in list(g_cnt.keys()):
                g_cnt[k] *= gamma
            g_tot *= gamma

        for j in range(10):
            row = bins[j].get(st[j])
            if row is None:
                row = {-1: 0.0}
                bins[j][st[j]] = row
            row[b] = row.get(b, 0.0) + 1.0
            row[-1] += 1.0
        g_cnt[b] = g_cnt.get(b, 0.0) + 1.0
        g_tot += 1.0

    mx = max(ev)
    wts = [math.exp(max(v - mx, -60.0)) for v in ev]
    ws = sum(wts)
    wts = [v / ws for v in wts]

    cur_st = states(today, cur_work, cur_wd5)
    post: Dict[int, float] = {}
    base_d: Dict[int, float] = {}
    for b, c in g_cnt.items():
        base = (c + 1.0 / 414.0) / (g_tot + 1.0)
        base_d[b] = base
        p = wts[0] * base
        for j in range(10):
            row = bins[j].get(cur_st[j])
            if row is None:
                p += wts[j + 1] * base
            else:
                p += wts[j + 1] * (row.get(b, 0.0) + alpha * base) / (row[-1] + alpha)
        post[b] = p
    return post, base_d, wts, ema_nll


def _hbocpd(events_newest_first: List[int], hazard: float = 0.035, alpha: float = 0.5):
    """Exact Hierarchical Bayesian Online Changepoint Detection (Adams & MacKay 2007)."""
    n = len(events_newest_first)
    if n == 0:
        return {}, 0.0, 0.0

    weights: List[float] = []
    g_cnt: Dict[int, int] = {}
    g_tot = 0
    inv_u = 1.0 / 414.0
    stay = 1.0 - hazard

    for i in range(n - 1, -1, -1):
        b = events_newest_first[i]
        marg = (g_cnt.get(b, 0) + inv_u) / (g_tot + 1.0)
        g0 = 0.5 * marg + 0.5 * inv_u
        post = [hazard * g0]
        hits = 0
        for r, w in enumerate(weights, 1):
            if events_newest_first[i + r] == b:
                hits += 1
            pred = (hits + alpha * g0) / (r + alpha)
            post.append(stay * w * pred)
        tot = sum(post)
        inv_tot = 1.0 / tot if tot > 0 else 1.0
        weights = [v * inv_tot for v in post]
        g_cnt[b] = g_cnt.get(b, 0) + 1
        g_tot += 1

    result: Dict[int, float] = {}
    g0_mass = hazard
    suffix = 0.0
    exp_run = 0.0
    short_mass = 0.0
    for idx in range(len(weights) - 1, -1, -1):
        r = idx + 1
        w = weights[idx]
        exp_run += r * w
        if r <= 3:
            short_mass += w
        denom = r + alpha
        g0_mass += stay * w * (alpha / denom)
        suffix += stay * w / denom
        b = events_newest_first[idx]
        result[b] = result.get(b, 0.0) + suffix

    for b, c in g_cnt.items():
        marg = (c + inv_u) / (g_tot + 1.0)
        g0 = 0.5 * marg + 0.5 * inv_u
        result[b] = result.get(b, 0.0) + g0_mass * g0

    return result, short_mass, math.log1p(exp_run) / 4.6


def encode_query(past_newest_first: List[Tuple[int, int, int]], o: int, t: int, ag: Dict[str, np.ndarray]):
    cur_min, cur_work, cur_wd5, cur_dow, today = clock_info(t)
    theta = cur_min * (2.0 * math.pi / 1440.0)
    cos_t = math.cos(theta)
    sin_t = math.sin(theta)

    nodes = ag["nodes"]
    km_u8 = ag["km_u8"]
    hx_u8 = ag["hop_xfer_u8"]
    rk_u8 = ag["rank_u8"]
    rd_u8 = ag["rad_u8"]
    masks = ag["masks"]
    refs = ag["refs"]

    n_past = len(past_newest_first)
    last_a = past_newest_first[0][0] if n_past > 0 else -1
    last_b = past_newest_first[0][1] if n_past > 0 else -1
    last_t = past_newest_first[0][2] if n_past > 0 else t
    gap_h = max(0.0, (t - last_t) / 3600000.0) if n_past > 0 else 0.0
    gap_d = gap_h / 24.0
    is_chained = 1.0 if (n_past > 0 and last_b == o) else 0.0
    log_gap_h = math.log1p(gap_h)

    orig_cnt: Dict[int, int] = {}
    dest_cnt: Dict[int, int] = {}
    deg_cnt: Dict[int, int] = {}
    dir_cnt: Dict[int, int] = {}
    rev_cnt: Dict[int, int] = {}
    rev_w: Dict[int, float] = {}
    max_rec_any: Dict[int, float] = {}
    max_rec_dir: Dict[int, float] = {}
    max_rec_rev: Dict[int, float] = {}
    dir_days: Dict[int, set] = {}
    all_dir_days = set()

    w_clk_sharp: Dict[int, float] = {}
    w_clk_broad: Dict[int, float] = {}
    w_work_rec: Dict[int, float] = {}
    w_dow_rec: Dict[int, float] = {}
    w_work_clk: Dict[int, float] = {}
    w_dow_clk: Dict[int, float] = {}
    w_fast_rec: Dict[int, float] = {}
    w_cal_rec: Dict[int, float] = {}
    w_mkv1: Dict[int, float] = {}
    w_dwell: Dict[int, float] = {}

    s_clk_sharp = s_clk_broad = s_work_rec = s_dow_rec = 0.0
    s_work_clk = s_dow_clk = s_fast_rec = s_cal_rec = s_mkv1 = s_dwell = 0.0

    direct_chrono_rev: List[Tuple[int, int, int, int]] = []
    direct_ids_nf: List[int] = []
    direct_work_ids_nf: List[int] = []

    seen_today = set()
    dest_today = set()
    today_trips_nf: List[Tuple[int, int]] = []
    recent_16h_nf: List[Tuple[int, int]] = []
    first_day_trip_min: Dict[int, int] = {}

    last_dir_dest = -1
    second_dir_dest = -1
    direct_idx = 0

    # Detect most recent >14-day inter-trip gap in history (for post-gap vs pre-gap comparison!)
    last_gap_idx = -1
    for i in range(n_past - 1):
        if past_newest_first[i][2] - past_newest_first[i + 1][2] > 14 * 86400000:
            last_gap_idx = i  # trips 0..last_gap_idx are strictly AFTER the gap!
            break

    post_gap_dir: Dict[int, float] = {}
    pre_gap_dir: Dict[int, float] = {}
    s_post_gap = 0.0

    user_line_mask = 0
    user_spec = np.zeros(4, dtype=np.float32)
    user_spec_w = 0.0
    role_sum_all = np.zeros(5, dtype=np.float32)
    role_w_all = 0.0
    role_sum_sw = np.zeros(5, dtype=np.float32)
    role_w_sw = 0.0

    # Unique OD pairs for unbiased spatial Bayes factors!
    uniq_od_seen = set()
    u_same_line = u_near40 = u_grav9 = u_rad = u_km = u_hop = u_xfer = 0.0

    rec8_ep: Dict[int, float] = {}
    old_ep: Dict[int, float] = {}

    for i, (a, b, u) in enumerate(past_newest_first):
        u_min, u_work, u_wd5, u_dow, u_day = clock_info(u)
        rec_i = 1.0 / (i + 1.0)
        orig_cnt[a] = orig_cnt.get(a, 0) + 1
        dest_cnt[b] = dest_cnt.get(b, 0) + 1
        deg_cnt[a] = deg_cnt.get(a, 0) + 1
        deg_cnt[b] = deg_cnt.get(b, 0) + 1

        if rec_i > max_rec_any.get(a, 0.0):
            max_rec_any[a] = rec_i
        if rec_i > max_rec_any.get(b, 0.0):
            max_rec_any[b] = rec_i

        first_day_trip_min[u_day] = u_min

        if u_day == today:
            seen_today.add(a)
            seen_today.add(b)
            dest_today.add(b)
            today_trips_nf.append((a, b))
        if t - u <= 16 * 3600000:
            recent_16h_nf.append((a, b))

        if i < 8:
            rec8_ep[a] = rec8_ep.get(a, 0.0) + 1.0
            rec8_ep[b] = rec8_ep.get(b, 0.0) + 1.0
        else:
            old_ep[a] = old_ep.get(a, 0.0) + 1.0
            old_ep[b] = old_ep.get(b, 0.0) + 1.0

        user_line_mask |= int(masks[a]) | int(masks[b])
        dec_sp = 0.96 ** i
        user_spec += dec_sp * (nodes[a, 12:16] + nodes[b, 12:16])
        user_spec_w += 2.0 * dec_sp
        role_sum_all += dec_sp * nodes[b, 7:12]
        role_w_all += dec_sp
        if u_work == cur_work:
            role_sum_sw += dec_sp * nodes[b, 7:12]
            role_w_sw += dec_sp

        # Accumulate spatial alignment strictly on UNIQUE OD pairs!
        od_key = (a, b)
        if od_key not in uniq_od_seen:
            uniq_od_seen.add(od_key)
            hx = int(hx_u8[a, b])
            xf = hx >> 6
            hp = hx & 63
            kmv = int(km_u8[a, b])
            rkv = int(rk_u8[a, b])
            u_same_line += 1.0 if xf == 0 else 0.0
            u_near40 += float(LUT_NEAR40[rkv])
            u_grav9 += float(LUT_GRAV9[kmv])
            u_rad += float(LUT_RAD[int(rd_u8[a, b])])
            u_km += kmv * (76.5 / 255.0)
            u_hop += hp
            u_xfer += xf

        if b == o:
            rev_cnt[a] = rev_cnt.get(a, 0) + 1
            rev_w[a] = rev_w.get(a, 0.0) + (0.85 ** i)
            if rec_i > max_rec_rev.get(a, 0.0):
                max_rec_rev[a] = rec_i

        if a == o:
            if last_dir_dest < 0:
                last_dir_dest = b
            elif second_dir_dest < 0 and b != last_dir_dest:
                second_dir_dest = b
            dir_cnt[b] = dir_cnt.get(b, 0) + 1
            if 1.0 / (direct_idx + 1.0) > max_rec_dir.get(b, 0.0):
                max_rec_dir[b] = 1.0 / (direct_idx + 1.0)
            dd = dir_days.get(b)
            if dd is None:
                dd = set()
                dir_days[b] = dd
            dd.add(u_day)
            all_dir_days.add(u_day)

            direct_chrono_rev.append((u_day, u_work, u_wd5, b))
            direct_ids_nf.append(b)
            if u_work == cur_work:
                direct_work_ids_nf.append(b)

            if last_gap_idx >= 0:
                if i <= last_gap_idx:
                    post_gap_dir[b] = post_gap_dir.get(b, 0.0) + 1.0
                    s_post_gap += 1.0
                else:
                    pre_gap_dir[b] = pre_gap_dir.get(b, 0.0) + 1.0

            u_theta = u_min * (2.0 * math.pi / 1440.0)
            cdiff = math.cos(theta - u_theta) - 1.0
            c_sharp = math.exp(10.0 * cdiff)
            c_broad = math.exp(2.5 * cdiff)
            w_match = 0.10 + (0.90 if u_work == cur_work else 0.0)
            d_match = 0.08 + (0.92 if u_dow == cur_dow else 0.0)

            k_sharp = c_sharp * (0.94 ** direct_idx)
            k_broad = c_broad * (0.85 ** direct_idx)
            k_work = w_match * (0.86 ** direct_idx)
            k_dow = d_match * (0.92 ** direct_idx)
            k_wclk = w_match * c_broad * (0.90 ** direct_idx)
            k_dclk = d_match * c_broad * (0.93 ** direct_idx)
            k_fast = 0.68 ** direct_idx
            k_cal = math.exp(-max(0, today - u_day) / 14.0)

            w_clk_sharp[b] = w_clk_sharp.get(b, 0.0) + k_sharp; s_clk_sharp += k_sharp
            w_clk_broad[b] = w_clk_broad.get(b, 0.0) + k_broad; s_clk_broad += k_broad
            w_work_rec[b] = w_work_rec.get(b, 0.0) + k_work; s_work_rec += k_work
            w_dow_rec[b] = w_dow_rec.get(b, 0.0) + k_dow; s_dow_rec += k_dow
            w_work_clk[b] = w_work_clk.get(b, 0.0) + k_wclk; s_work_clk += k_wclk
            w_dow_clk[b] = w_dow_clk.get(b, 0.0) + k_dclk; s_dow_clk += k_dclk
            w_fast_rec[b] = w_fast_rec.get(b, 0.0) + k_fast; s_fast_rec += k_fast
            w_cal_rec[b] = w_cal_rec.get(b, 0.0) + k_cal; s_cal_rec += k_cal

            if i + 1 < n_past:
                pa, pb, pt = past_newest_first[i + 1]
                if pa == last_a and pb == last_b:
                    km1 = 0.90 ** direct_idx
                    w_mkv1[b] = w_mkv1.get(b, 0.0) + km1; s_mkv1 += km1
                if pb == o and is_chained > 0.5:
                    p_gap_h = max(0.0, (u - pt) / 3600000.0)
                    kd = math.exp(-abs(log_gap_h - math.log1p(p_gap_h)) / 0.65) * (0.90 ** direct_idx)
                    if pa == last_a:
                        kd *= 1.8
                    w_dwell[b] = w_dwell.get(b, 0.0) + kd; s_dwell += kd

            direct_idx += 1

    # Second chronological pass for causal propensities
    seen_run = set()
    seen_orig_run = set()
    n_nov_all = n_nov_o = n_nov_rec12 = 0
    n_chained_all = n_imm_ret_all = n_chained_o = n_imm_ret_o = 0
    ret_from_new_orig: Dict[int, int] = {}
    tot_from_new_orig = 0
    prev_trip = None
    rec12_start = max(0, n_past - 12)
    for step_idx, (a, b, u) in enumerate(reversed(past_newest_first)):
        if b not in seen_run:
            n_nov_all += 1
            if a == o:
                n_nov_o += 1
            if step_idx >= rec12_start:
                n_nov_rec12 += 1
        if a not in seen_orig_run:
            ret_from_new_orig[b] = ret_from_new_orig.get(b, 0) + 1
            tot_from_new_orig += 1
        if prev_trip is not None and prev_trip[1] == a:
            n_chained_all += 1
            is_ret = (b == prev_trip[0])
            if is_ret:
                n_imm_ret_all += 1
            if a == o:
                n_chained_o += 1
                if is_ret:
                    n_imm_ret_o += 1
        seen_run.add(a); seen_run.add(b); seen_orig_run.add(a)
        prev_trip = (a, b, u)

    if first_day_trip_min:
        cs = ss = 0.0
        for mn in first_day_trip_min.values():
            ang = mn * (2.0 * math.pi / 1440.0)
            cs += math.cos(ang); ss += math.sin(ang)
        mean_ang = math.atan2(ss, cs)
        rel_sin = math.sin(theta - mean_ang)
        rel_cos = math.cos(theta - mean_ang)
    else:
        rel_sin, rel_cos = sin_t, cos_t

    home_id = -1
    max_deg = 0
    for s_id, d_val in deg_cnt.items():
        if d_val > max_deg or (d_val == max_deg and s_id < home_id):
            max_deg = d_val; home_id = s_id

    anchor_shift = 0.0
    if rec8_ep and old_ep:
        dot_ep = sum(v * old_ep.get(k, 0.0) for k, v in rec8_ep.items())
        n1 = math.sqrt(sum(v * v for v in rec8_ep.values()))
        n2 = math.sqrt(sum(v * v for v in old_ep.values()))
        anchor_shift = 1.0 - dot_ep / max(n1 * n2, 1e-8)

    gap_agree = 0.5
    if post_gap_dir and pre_gap_dir:
        dot_g = sum(v * pre_gap_dir.get(k, 0.0) for k, v in post_gap_dir.items())
        ng1 = math.sqrt(sum(v * v for v in post_gap_dir.values()))
        ng2 = math.sqrt(sum(v * v for v in pre_gap_dir.values()))
        gap_agree = dot_g / max(ng1 * ng2, 1e-8)

    first_orig_today = today_trips_nf[-1][0] if today_trips_nf else -1
    unclosed_orig_16h = -1
    if recent_16h_nf:
        returned_set = {b for _, b in recent_16h_nf}
        for a, _ in reversed(recent_16h_nf):
            if a != o and a not in returned_set:
                unclosed_orig_16h = a
                break

    direct_chrono = list(reversed(direct_chrono_rev))
    p_bma_full, base_bma_full, wf, preq_nll = _periodic_bma(direct_chrono, today, cur_work, cur_wd5, gamma=1.0)
    p_bma_disc, base_bma_disc, wd, _ = _periodic_bma(direct_chrono, today, cur_work, cur_wd5, gamma=0.86)
    p_bocpd_all, short_all, log_run_all = _hbocpd(direct_ids_nf, hazard=0.035, alpha=0.5)
    p_bocpd_work, short_work, _ = _hbocpd(direct_work_ids_nf, hazard=0.035, alpha=0.5)

    n_dir = len(direct_ids_nf)
    emp_ent_o = 0.0
    if n_dir > 0:
        for c in dir_cnt.values():
            pf = c / n_dir
            emp_ent_o -= pf * math.log(pf)
    emp_ent_o_norm = emp_ent_o / math.log(max(2, len(dir_cnt))) if len(dir_cnt) > 1 else 0.0
    emp_uniq_o = len(dir_cnt) / max(1.0, float(n_dir))

    cand_ids = sorted(s_id for s_id in deg_cnt.keys() if s_id != o)
    n_cand = len(cand_ids)

    emp_nov_all = (n_nov_all + 1.0) / (n_past + 4.0)
    emp_nov_o = (n_nov_o + 0.5) / (n_dir + 2.0)
    emp_nov_rec12 = (n_nov_rec12 + 0.5) / (min(n_past, 12) + 2.0)
    emp_imm_all = (n_imm_ret_all + 0.5) / (n_chained_all + 1.5)
    emp_imm_o = (n_imm_ret_o + 0.5) / (n_chained_o + 1.5)
    dow_ang = cur_dow * (2.0 * math.pi / 7.0)

    q_behav = np.array([
        1.0,
        float(cur_work),
        float(cur_wd5),
        1.0 if cur_work != cur_wd5 else 0.0,
        sin_t,
        cos_t,
        math.sin(2.0 * theta),
        math.cos(2.0 * theta),
        math.sin(dow_ang),
        math.cos(dow_ang),
        rel_sin,
        rel_cos,
        math.log1p(n_past) / 4.6,
        math.log1p(n_dir) / 4.6,
        math.log1p(n_cand) / 4.0,
        log_gap_h / 5.0,
        math.log1p(gap_d) / 4.5,
        1.0 if gap_d > 14.0 else 0.0,
        is_chained,
        min(len(today_trips_nf), 8) / 4.0,
        1.0 if (home_id == o and n_past > 0) else 0.0,
        math.log1p(orig_cnt.get(o, 0)) / 4.6,
        math.log1p(dest_cnt.get(o, 0)) / 4.6,
        emp_nov_all,
        emp_nov_o,
        emp_nov_rec12,
        emp_imm_all,
        emp_imm_o,
        emp_ent_o_norm,
        emp_uniq_o,
        1.0 - wf[0],
        1.0 - wd[0],
        short_all,
        short_work,
        log_run_all,
        anchor_shift,
        # Explicit BMA family posteriors (10 new features in v2!)
        wf[1],                 # workingDay posterior (full)
        wf[2],                 # wd5 posterior (full)
        wf[3],                 # day%7 posterior (full)
        sum(wf[4:]),           # rotating shift 2..6d / 2-on-2-off posterior (full)
        wd[1],                 # workingDay posterior (discounted)
        wd[3],                 # day%7 posterior (discounted)
        sum(wd[4:]),           # rotating shift posterior (discounted)
        gap_agree,             # pre-gap vs post-gap agreement
        1.0 if s_post_gap > 0 else 0.0,
        min(preq_nll, 6.0) / 3.0,  # online causal surprise / unpredictability meter!
    ], dtype=np.float32)
    assert len(q_behav) == Q_BEHAV_DIM

    # Spatial Meta-Features computed on UNIQUE OD PAIRS!
    if user_spec_w > 0:
        user_spec /= user_spec_w
    n_uod = len(uniq_od_seen)
    visited_role_cov = np.zeros(5, dtype=np.float32)
    if n_past > 0 and n_uod > 0:
        uniq_dests = list(dest_cnt.keys())
        mean_lp = sum(float(nodes[s_id, 0]) for s_id in uniq_dests) / len(uniq_dests)
        sq_u = math.sqrt(len(uniq_dests))
        sq_od = math.sqrt(n_uod)
        bf_prior = max(-4.0, min(4.0, (mean_lp - float(refs[0])) * sq_u / 1.5))
        bf_line = max(-4.0, min(4.0, (u_same_line / n_uod - float(refs[1])) * sq_od / 1.0))
        bf_near40 = max(-4.0, min(4.0, (u_near40 / n_uod - float(refs[2])) * sq_od / 1.0))
        bf_grav9 = max(-4.0, min(4.0, (u_grav9 / n_uod - float(refs[3])) * sq_od / 1.0))
        bf_rad = max(-4.0, min(4.0, (u_rad / n_uod - float(refs[4])) * sq_od / 1.0))
        emp_km = (u_km / n_uod) / 30.0
        emp_hop = (u_hop / n_uod) / 20.0
        emp_xfer = (u_xfer / n_uod) / 2.0
        user_roles_all = role_sum_all / max(role_w_all, 1e-6)
        user_roles_sw = (role_sum_sw / role_w_sw) if role_w_sw > 1e-6 else user_roles_all
        # Visited role coverage: log1p(count of unique visited stations having each role) / 2.5
        for s_id in deg_cnt.keys():
            visited_role_cov += nodes[s_id, 7:12]
        visited_role_cov = np.log1p(visited_role_cov) / 2.5
    else:
        bf_prior = bf_line = bf_near40 = bf_grav9 = bf_rad = 0.0
        emp_km = emp_hop = emp_xfer = 0.5
        user_roles_all = np.zeros(5, dtype=np.float32)
        user_roles_sw = np.zeros(5, dtype=np.float32)

    q_geo = np.concatenate([
        q_behav,
        np.array([bf_prior, bf_line, bf_near40, bf_grav9, bf_rad, emp_km, emp_hop, emp_xfer], dtype=np.float32),
        user_roles_all.astype(np.float32),
        user_roles_sw.astype(np.float32),
        visited_role_cov.astype(np.float32),
        nodes[o, :7],
    ])
    assert len(q_geo) == Q_GEO_DIM

    cand_x = np.zeros((n_cand, CAND_BEHAV_DIM), dtype=np.float32)
    s_rev_w = sum(rev_w.values())
    inv_2n = 1.0 / max(1.0, 2.0 * n_past)
    inv_max_deg = 1.0 / max(1.0, float(max_deg))
    inv_dir = 1.0 / max(1.0, float(n_dir))
    inv_dir_days = 1.0 / max(1.0, float(len(all_dir_days)))
    inv_new_orig = 1.0 / max(1.0, float(tot_from_new_orig))

    for row_i, s_id in enumerate(cand_ids):
        dc = dir_cnt.get(s_id, 0)
        rc = rev_cnt.get(s_id, 0)
        oc = orig_cnt.get(s_id, 0)
        tc = dest_cnt.get(s_id, 0)
        dg = deg_cnt.get(s_id, 0)
        dfrac = dc * inv_dir

        p_bf = p_bma_full.get(s_id, 0.0)
        b_bf = base_bma_full.get(s_id, 0.0)
        lr_bf = max(-4.0, min(4.0, math.log(p_bf / b_bf))) if (p_bf > 0 and b_bf > 0) else 0.0

        p_bd = p_bma_disc.get(s_id, 0.0)
        b_bd = base_bma_disc.get(s_id, 0.0)
        lr_bd = max(-4.0, min(4.0, math.log(p_bd / b_bd))) if (p_bd > 0 and b_bd > 0) else 0.0

        p_ba = p_bocpd_all.get(s_id, 0.0)
        p_bw = p_bocpd_work.get(s_id, 0.0)
        lr_ba = max(-3.5, min(3.5, math.log((p_ba + 0.01) / (dfrac + 0.01)))) if n_dir > 0 else 0.0

        p_cs = w_clk_sharp.get(s_id, 0.0) / s_clk_sharp if s_clk_sharp > 1e-12 else 0.0
        p_cb = w_clk_broad.get(s_id, 0.0) / s_clk_broad if s_clk_broad > 1e-12 else 0.0
        p_wr = w_work_rec.get(s_id, 0.0) / s_work_rec if s_work_rec > 1e-12 else 0.0
        p_dr = w_dow_rec.get(s_id, 0.0) / s_dow_rec if s_dow_rec > 1e-12 else 0.0
        p_wc = w_work_clk.get(s_id, 0.0) / s_work_clk if s_work_clk > 1e-12 else 0.0
        p_dc = w_dow_clk.get(s_id, 0.0) / s_dow_clk if s_dow_clk > 1e-12 else 0.0
        p_fr = w_fast_rec.get(s_id, 0.0) / s_fast_rec if s_fast_rec > 1e-12 else 0.0
        p_cr = w_cal_rec.get(s_id, 0.0) / s_cal_rec if s_cal_rec > 1e-12 else 0.0
        p_m1 = w_mkv1.get(s_id, 0.0) / s_mkv1 if s_mkv1 > 1e-12 else 0.0
        p_dw = w_dwell.get(s_id, 0.0) / s_dwell if s_dwell > 1e-12 else 0.0
        p_rv = rev_w.get(s_id, 0.0) / s_rev_w if s_rev_w > 1e-12 else 0.0
        p_pg = post_gap_dir.get(s_id, 0.0) / s_post_gap if s_post_gap > 1e-12 else 0.0

        lr_cs = max(-3.5, min(3.5, math.log((p_cs + 0.01) / (dfrac + 0.01)))) if s_clk_sharp > 1e-12 else 0.0
        lr_dr = max(-3.5, min(3.5, math.log((p_dr + 0.01) / (dfrac + 0.01)))) if s_dow_rec > 1e-12 else 0.0

        imm_rev = 1.0 if (is_chained > 0.5 and last_a == s_id) else 0.0
        imm_short = imm_rev * math.exp(-gap_h / 12.0)
        imm_med = imm_rev * math.exp(-gap_h / 28.0)

        cand_x[row_i] = (
            p_bf, lr_bf, p_bd, lr_bd,
            p_ba, p_bw, lr_ba,
            p_cs, lr_cs, p_cb, p_wr, p_dr, lr_dr,
            p_fr, p_cr,
            p_m1, 1.0 if s_mkv1 > 1e-12 else 0.0,
            p_dw, 1.0 if s_dwell > 1e-12 else 0.0,
            p_rv,
            dfrac, math.log1p(dc) / 4.0, math.log1p(rc) / 4.0, math.log1p(oc) / 4.0, math.log1p(tc) / 4.0,
            dg * inv_2n, dg * inv_max_deg, oc / max(1.0, float(dg)),
            ret_from_new_orig.get(s_id, 0) * inv_new_orig,
            max_rec_any.get(s_id, 0.0), max_rec_dir.get(s_id, 0.0), max_rec_rev.get(s_id, 0.0),
            len(dir_days.get(s_id, ())) * inv_dir_days,
            1.0 if s_id == last_dir_dest else 0.0,
            1.0 if s_id == second_dir_dest else 0.0,
            imm_rev, imm_short, imm_med,
            1.0 if s_id in dest_today else 0.0,
            1.0 if (s_id == first_orig_today or s_id == unclosed_orig_16h) else 0.0,
            # 4 new v2 candidate features:
            p_wc, p_dc, p_pg, 1.0 if s_post_gap > 0 else 0.0,
        )

    return q_behav, q_geo, cand_ids, cand_x, home_id, user_line_mask, user_spec, n_dir


def build_dataset(users, ag: Dict[str, np.ndarray]):
    q_behavs, q_geos, origs, labels, n_dirs = [], [], [], [], []
    home_ids, user_masks, user_specs = [], [], []
    cand_xs, cand_u, cand_s = [], [], []

    for _, _, seq in users:
        for i, (o, b, t) in enumerate(seq):
            past = seq[max(0, i - MAX_HIST) : i][::-1]
            qb, qg, cids, cx, hid, umask, uspec, ndir = encode_query(past, o, t, ag)
            uidx = len(q_behavs)
            q_behavs.append(qb)
            q_geos.append(qg)
            origs.append(o)
            labels.append(b)
            n_dirs.append(ndir)
            home_ids.append(hid)
            user_masks.append(umask)
            user_specs.append(uspec)
            if cids:
                cand_xs.append(cx)
                cand_u.extend([uidx] * len(cids))
                cand_s.extend(cids)

    n = len(q_behavs)
    u_arr = np.array(cand_u, dtype=np.int32)
    s_arr = np.array(cand_s, dtype=np.int32)
    y_arr = np.array(labels, dtype=np.int32)
    unseen = np.ones(n, dtype=bool)
    if len(u_arr):
        unseen[u_arr[s_arr == y_arr[u_arr]]] = False
    offsets = np.searchsorted(u_arr, np.arange(n + 1, dtype=np.int32))

    return {
        "q_behav": np.asarray(q_behavs, dtype=np.float32),
        "q_geo": np.asarray(q_geos, dtype=np.float32),
        "cand_x": np.vstack(cand_xs).astype(np.float32) if cand_xs else np.zeros((0, CAND_BEHAV_DIM), dtype=np.float32),
        "cand_u": u_arr,
        "cand_s": s_arr,
        "offsets": offsets,
        "orig": np.asarray(origs, dtype=np.int32),
        "y": y_arr,
        "novel": unseen,
        "n_dir": np.asarray(n_dirs, dtype=np.int32),
        "home_id": np.asarray(home_ids, dtype=np.int32),
        "user_mask": np.asarray(user_masks, dtype=np.int64),
        "user_spec": np.asarray(user_specs, dtype=np.float32),
    }


def build_phi_dyn(ds: Dict[str, np.ndarray], idx: np.ndarray, ag: Dict[str, np.ndarray]) -> np.ndarray:
    """Build (B, 415, 16) dynamic OD+Home spatial features matching Dart LUTs bit-for-bit."""
    B = len(idx)
    o = ds["orig"][idx]
    hid = ds["home_id"][idx]
    has_home = hid >= 0
    safe_h = np.where(has_home, hid, 0)
    has_h_f = has_home.astype(np.float32)[:, None]

    rk_h = ag["rank_u8"][safe_h]
    km_h = ag["km_u8"][safe_h]
    hx_h = ag["hop_xfer_u8"][safe_h]

    phi_dyn = np.empty((B, S, GEO_DYN_DIM), dtype=np.float32)
    phi_dyn[:, :, :10] = ag["od_static"][o]
    phi_dyn[:, :, 10] = LUT_LOG_RANK[rk_h] * has_h_f
    phi_dyn[:, :, 11] = LUT_NEAR40[rk_h] * has_h_f
    phi_dyn[:, :, 12] = LUT_GRAV9[km_h] * has_h_f
    phi_dyn[:, :, 13] = ((hx_h >> 6) == 0).astype(np.float32) * has_h_f
    phi_dyn[:, :, 14] = ((ag["masks"][None, :] & ds["user_mask"][idx, None]) != 0).astype(np.float32) * has_h_f
    phi_dyn[:, :, 15] = (ds["user_spec"][idx] @ ag["nodes"][:, 12:16].T) * has_h_f
    return phi_dyn
