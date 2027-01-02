#!/usr/bin/env python3
"""
Universal Structural Human-Mobility Prior Generator (Drift-Resilient PFN Style).

Samples training-only trajectories from a broad continuous parametric family of
urban transit processes (EPR exploration, continuous spatial kernels over hop/km/
transfer/radiation/role/uniform, arbitrary periods 2..8 & custom calendars,
arbitrary circadian clocks & nocturnal shifts, heavy-tailed gaps, omissions,
smooth drift, abrupt relocations, and multi-hop chains).

Strictly disjoint seeds (230000..239999). Never encodes test-archetype templates.
"""

from __future__ import annotations

import math
import random
from datetime import datetime, timedelta
from typing import Dict, List, Tuple

import numpy as np

from data_gen import SH_TZ, working_day
from realworld_gen import build_topology_extras, _sample_from_weights


def _sample_spatial_kernel(
    rng: random.Random,
    origin: int,
    graph: Dict[str, object],
    extras: Dict[str, np.ndarray],
    w_xfer: float,
    hop_scale: float,
    prior_pow: float,
    rad_mix: float,
    unif_mix: float,
    role_vec: np.ndarray,
    role_mat: np.ndarray,
) -> int:
    xf = extras["min_xfer"][origin]
    hp = graph["hop_dist"][origin]
    pr = graph["station_prior"]
    # Parametric corridor/hop/prior kernel
    w1 = (w_xfer ** xf) * np.exp(-hp / hop_scale) * (np.maximum(pr, 1e-6) ** prior_pow)
    if role_vec.sum() > 0:
        r_boost = 1.0 + 3.0 * (role_mat @ role_vec)
        w1 = w1 * r_boost
    w1[origin] = 0.0
    s1 = float(w1.sum())
    if s1 > 0:
        w1 /= s1
    w_rad = extras["rad_prob"][origin].astype(np.float64) * (w_xfer ** xf)
    w_rad[origin] = 0.0
    sr = float(w_rad.sum())
    if sr > 0:
        w_rad /= sr
    u = np.full_like(w1, 1.0 / (len(w1) - 1))
    u[origin] = 0.0
    w = (1.0 - unif_mix) * ((1.0 - rad_mix) * w1 + rad_mix * w_rad) + unif_mix * u
    w[origin] = 0.0
    return _sample_from_weights(rng, w)


def generate_pfn_user(
    seed: int,
    graph: Dict[str, object],
    extras: Dict[str, np.ndarray],
    role_mat: np.ndarray,
    length: int = 80,
) -> List[Tuple[int, int, int]]:
    rng = random.Random(seed)
    n_sta = int(graph["n_stations"])
    base_dt = datetime(2026, 1, 1, 0, 0, tzinfo=SH_TZ) + timedelta(days=rng.randrange(0, 280))

    # 1. Sample continuous spatial preference parameters
    w_xfer = rng.uniform(0.18, 0.98)
    hop_scale = rng.uniform(4.5, 24.0)
    prior_pow = rng.uniform(0.0, 1.15)
    rad_mix = rng.uniform(0.0, 1.0)
    unif_mix = rng.uniform(0.0, 0.30) if rng.random() < 0.35 else rng.uniform(0.0, 0.04)
    role_vec = np.zeros(5, dtype=np.float64)
    if rng.random() < 0.45:
        role_vec[rng.randrange(5)] = rng.uniform(0.4, 1.5)

    def draw_loc(o: int) -> int:
        return _sample_spatial_kernel(rng, o, graph, extras, w_xfer, hop_scale, prior_pow, rad_mix, unif_mix, role_vec, role_mat)

    # 2. Sample home(s) and anchor repertoire
    home1 = rng.randrange(n_sta)
    has_home2 = rng.random() < 0.28
    home2 = draw_loc(home1) if has_home2 else home1
    n_anc = rng.randint(2, 7)
    anchors = [draw_loc(home1) for _ in range(n_anc)]
    anchors2 = [draw_loc(home2) for _ in range(n_anc)]  # post-drift / post-shift anchors

    # 3. Sample temporal schedule structure (continuous / arbitrary period / custom weekday / workingDay / none)
    sched_mode = rng.choices(
        ["working_day", "custom_dow", "cyclic", "none"],
        weights=[0.28, 0.26, 0.26, 0.20],
    )[0]
    period = rng.choice([2, 3, 4, 5, 6, 7, 8])
    rest_dows = set(rng.sample(range(1, 8), rng.choice([1, 2, 3])))
    base_hour = rng.uniform(5.5, 22.5)  # includes evening & cross-midnight schedules!
    hour_jitter = rng.uniform(0.25, 2.5)
    dwell_mean = rng.uniform(1.5, 11.0)
    chain_p = rng.uniform(0.0, 0.55)
    ret_home_p = rng.uniform(0.55, 0.96)
    miss_p = rng.uniform(0.04, 0.38)

    # 4. Sample exploration & non-stationarity dynamics
    use_epr = rng.random() < 0.45
    epr_rho = rng.uniform(0.15, 0.72)
    epr_gamma = rng.uniform(0.20, 0.75)
    const_nov_p = rng.uniform(0.02, 0.40)

    drift_mode = rng.choices(["none", "gradual", "abrupt", "vacation"], weights=[0.30, 0.28, 0.24, 0.18])[0]
    drift_mid = length * rng.uniform(0.30, 0.68)
    drift_slope = rng.uniform(0.06, 0.25)
    pause_day = rng.randrange(10, 45)
    pause_len = rng.randrange(14, 65) if drift_mode in ("abrupt", "vacation") else 0
    sparse_gaps = rng.random() < 0.28
    gap_mu = rng.uniform(-0.2, 1.3)
    gap_sig = rng.uniform(0.4, 1.1)

    out: List[Tuple[int, int, int]] = []
    vis_cnt: Dict[int, int] = {home1: 2}

    def add_ride(a: int, b: int, dt: datetime):
        if len(out) >= length or a == b:
            return
        if rng.random() < miss_p:
            return
        ts = int(dt.timestamp() * 1000)
        if out and ts <= out[-1][2]:
            ts = out[-1][2] + 60000
        out.append((a, b, ts))
        vis_cnt[b] = vis_cnt.get(b, 0) + 1

    day = 0.0
    step_day = 0
    paused_done = False
    while len(out) < length and day < 900:
        if pause_len > 0 and not paused_done and step_day >= pause_day:
            day += pause_len
            paused_done = True

        d = base_dt + timedelta(days=int(day))
        if not sparse_gaps and rng.random() < 0.18:
            day += 1.0
            step_day += 1
            continue

        # Regime mixing weight w_new in [0, 1]
        if drift_mode == "gradual":
            w_new = 1.0 / (1.0 + math.exp(-drift_slope * (len(out) - drift_mid)))
        elif drift_mode == "abrupt":
            w_new = 1.0 if len(out) >= drift_mid else 0.0
        else:
            w_new = 0.0

        # Active home & schedule slot
        if sched_mode == "working_day":
            is_active = working_day(d)
            slot = 0 if is_active else 1
        elif sched_mode == "custom_dow":
            is_active = d.isoweekday() not in rest_dows
            slot = d.isoweekday() % n_anc
        elif sched_mode == "cyclic":
            slot = int(day) % period
            is_active = (slot < max(1, period - 2))
        else:
            is_active = True
            slot = rng.randrange(n_anc)

        cur_home = home2 if (has_home2 and not is_active) else home1
        if drift_mode == "abrupt" and w_new > 0.5 and rng.random() < 0.5:
            cur_home = home2

        # Determine start hour (can rotate with cyclic phase!)
        h_start = base_hour
        if sched_mode == "cyclic" and period in (3, 4, 5, 6):
            h_start = (base_hour + (slot % 3) * rng.uniform(5.0, 8.0)) % 24.0
        h_start = (h_start + rng.gauss(0.0, hour_jitter)) % 24.0
        cur_t = d + timedelta(hours=h_start)

        cur = cur_home
        n_hops = 1
        if rng.random() < chain_p:
            n_hops = rng.choices([2, 3], weights=[0.70, 0.30])[0]

        for hop_i in range(n_hops):
            s_cnt = max(1, len(vis_cnt))
            p_nov = min(0.85, epr_rho * (s_cnt ** (-epr_gamma))) if use_epr else const_nov_p
            if rng.random() < p_nov:
                nxt = draw_loc(cur)
            elif use_epr and rng.random() < 0.45 and len(vis_cnt) > 1:
                cands = [k for k in vis_cnt if k != cur]
                wts = [vis_cnt[k] for k in cands]
                nxt = rng.choices(cands, weights=wts)[0]
            else:
                pool = anchors2 if rng.random() < w_new else anchors
                idx_a = (slot + hop_i) % len(pool)
                nxt = pool[idx_a] if rng.random() < 0.78 else rng.choice(pool)
            add_ride(cur, nxt, cur_t)
            cur = nxt
            dwell_h = max(0.4, rng.gauss(dwell_mean if n_hops == 1 else dwell_mean * 0.45, 1.5))
            cur_t = cur_t + timedelta(hours=dwell_h)

        if cur != cur_home and rng.random() < ret_home_p:
            add_ride(cur, cur_home, cur_t)

        if sparse_gaps:
            day += min(28.0, max(1.0, math.exp(rng.gauss(gap_mu, gap_sig))))
        else:
            day += 1.0
        step_day += 1

    return out[:length]


def pfn_prior_users(graph: Dict[str, object], start: int = 230000, n: int = 1200, length: int = 80):
    extras = build_topology_extras(graph)
    n_sta = int(graph["n_stations"])
    role_mat = np.zeros((n_sta, 5), dtype=np.float64)
    for j, rk in enumerate(("cbd", "university", "leisure", "super_hub", "residential")):
        role_mat[:, j] = np.isin(np.arange(n_sta), graph["roles"][rk]).astype(np.float64)
    users = []
    for i in range(n):
        seq = generate_pfn_user(start + i, graph, extras, role_mat, length=length)
        if len(seq) >= 6:
            users.append(("pfn_prior", start + i, seq))
    return users


if __name__ == "__main__":
    from pathlib import Path
    from graph_features import load_metro_graph
    from apex_cache import build_parallel, save_ds, AMIE_OUT
    import json, time

    root = Path(__file__).resolve().parents[1]
    g = load_metro_graph(root)

    # 1. Cache zeroshot_ood
    t0 = time.perf_counter()
    zs_users = json.loads((AMIE_OUT / "zeroshot_ood.json").read_text())["users"]
    zs_ds = build_parallel(zs_users, n_workers=4)
    save_ds("zeroshot_ood", zs_ds, zs_users)
    print(f"Cached zeroshot_ood: {len(zs_users)}u / {len(zs_ds['y'])}q in {time.perf_counter()-t0:.1f}s", flush=True)

    # 2. Build & cache train_pfn (1200 universal structural mobility prior users!)
    t1 = time.perf_counter()
    pfn_users = pfn_prior_users(g, start=230000, n=1200, length=80)
    pfn_ds = build_parallel(pfn_users, n_workers=4)
    save_ds("train_pfn", pfn_ds, pfn_users)
    print(f"Cached train_pfn: {len(pfn_users)}u / {len(pfn_ds['y'])}q in {time.perf_counter()-t1:.1f}s", flush=True)
