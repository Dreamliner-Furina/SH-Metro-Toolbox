#!/usr/bin/env python3
"""
Realistic Real-World Out-of-Distribution (OOD) Mobility Benchmark & Meta-Prior Generator.

Designed from human-mobility physics literature (Song et al. EPR, Simini et al. Radiation Law,
Noulas et al. Rank-Distance, Schlapfer et al. Universal Visitation) to stress-test generalization
far beyond the original 10 archetypes and shift/perturb splits:

  1. epr_radiation    : True EPR exploration rate rho * S^(-gamma) + Radiation & transfer-averse sampling
  2. polycentric      : Multi-home / multi-office / custom per-weekday schedule (not aligned with workingDay)
  3. gradual_drift    : Smooth continuous preference drift + mid-stream commute transition + vacation pause
  4. hospital_shift   : Rotating Day/Evening/Night shifts (crossing midnight!) on 3/5/6-day cycles
  5. erratic_sparse   : Log-normal inter-trip gaps (hours to weeks), 35% omitted logs, multi-hop errands
  6. corridor_rider   : Strong 0-transfer / low-transfer corridor preference + local neighborhood ball

Strictly separated seed ranges:
  - Meta-prior training augmentation: seeds 220000 .. 229999 (uses DIFFERENT generator variations!)
  - Validation OOD (`realworld_val`): seeds 250000 .. 250095 (96 users)
  - LOCKED Test OOD (`realworld_locked`): seeds 260000 .. 260155 (156 users)
"""

from __future__ import annotations

import math
import random
from datetime import datetime, timedelta, timezone
from typing import Dict, List, Tuple

import numpy as np

from data_gen import SH_TZ, working_day

REALWORLD_ARCHS = [
    "epr_radiation",
    "polycentric",
    "gradual_drift",
    "hospital_shift",
    "erratic_sparse",
    "corridor_rider",
]


def build_topology_extras(graph: Dict[str, object]) -> Dict[str, np.ndarray]:
    """Compute exact min_transfers, rank_hop, and Simini Radiation transition probabilities."""
    n = int(graph["n_stations"])
    lines = graph["station_lines"]
    n_lines = len(graph["line_names"])
    hop = graph["hop_dist"]
    prior = graph["station_prior"].astype(np.float64)

    # Line graph shortest-path -> exact min transfers between every station pair
    line_adj = [set() for _ in range(n_lines)]
    for lids in lines:
        for a in lids:
            for b in lids:
                if a != b:
                    line_adj[a].add(b)
    line_dist = np.full((n_lines, n_lines), 9, dtype=np.int32)
    for l0 in range(n_lines):
        line_dist[l0, l0] = 0
        q = [l0]
        while q:
            u = q.pop(0)
            for v in line_adj[u]:
                if line_dist[l0, v] > line_dist[l0, u] + 1:
                    line_dist[l0, v] = line_dist[l0, u] + 1
                    q.append(v)

    min_xfer = np.zeros((n, n), dtype=np.int32)
    for i in range(n):
        li = lines[i]
        for j in range(n):
            if i != j:
                min_xfer[i, j] = min(line_dist[a, b] for a in li for b in lines[j])

    # Rank-distance by hop_dist (and tie-break by km_dist) — Noulas et al. 2012
    km = graph["km_dist"]
    rank_hop = np.zeros((n, n), dtype=np.int32)
    rad_prob = np.zeros((n, n), dtype=np.float64)
    for o in range(n):
        order = np.lexsort((km[o], hop[o]))
        ranks = np.empty(n, dtype=np.int32)
        ranks[order] = np.arange(n, dtype=np.int32)
        rank_hop[o] = ranks

        # Simini Radiation model: T_os ~ m_s / ((m_o + s_os) * (m_o + m_s + s_os))
        m_o = float(prior[o])
        cum_m = np.cumsum(prior[order])
        s_os = np.zeros(n, dtype=np.float64)
        # intervening opportunities strictly closer than s (excluding o itself)
        s_os[order] = np.maximum(0.0, cum_m - m_o - prior[order])
        m_s = prior
        w = m_s / ((m_o + s_os + 0.15) * (m_o + m_s + s_os + 0.15))
        w[o] = 0.0
        rad_prob[o] = w / w.sum()

    return {
        "min_xfer": min_xfer,
        "rank_hop": rank_hop,
        "rad_prob": rad_prob.astype(np.float32),
    }


def _sample_from_weights(rng: random.Random, weights: np.ndarray) -> int:
    total = float(weights.sum())
    if total <= 0:
        return rng.randrange(len(weights))
    r = rng.random() * total
    idx = int(np.searchsorted(np.cumsum(weights), r))
    return min(idx, len(weights) - 1)


def _radiation_sample(rng: random.Random, origin: int, extras: Dict[str, np.ndarray], xfer_penalty: float = 0.55) -> int:
    w = extras["rad_prob"][origin].astype(np.float64) * (xfer_penalty ** extras["min_xfer"][origin])
    w[origin] = 0.0
    return _sample_from_weights(rng, w)


def _corridor_sample(rng: random.Random, origin: int, graph: Dict[str, object], extras: Dict[str, np.ndarray]) -> int:
    xfer = extras["min_xfer"][origin]
    hop = graph["hop_dist"][origin]
    prior = graph["station_prior"]
    w = np.where(xfer == 0, 4.5, np.where(xfer == 1, 1.4, 0.25)) * np.exp(-hop / 11.0) * (prior ** 0.8)
    w[origin] = 0.0
    return _sample_from_weights(rng, w)


def generate_realworld_user(
    seed: int,
    arch: str,
    graph: Dict[str, object],
    extras: Dict[str, np.ndarray],
    length: int = 88,
) -> List[Tuple[int, int, int]]:
    rng = random.Random(seed)
    n_sta = int(graph["n_stations"])
    start_day_offset = rng.randrange(0, 290)
    base_dt = datetime(2026, 1, 1, 0, 0, tzinfo=SH_TZ) + timedelta(days=start_day_offset)

    out: List[Tuple[int, int, int]] = []
    miss_prob = rng.uniform(0.10, 0.25)

    def add_ride(frm: int, to: int, dt_obj: datetime, mp: float | None = None):
        if len(out) >= length or frm == to:
            return
        p = miss_prob if mp is None else mp
        if rng.random() < p:
            return
        ts = int(dt_obj.timestamp() * 1000)
        if out and ts <= out[-1][2]:
            ts = out[-1][2] + 60000
        out.append((frm, to, ts))

    home = rng.randrange(n_sta)
    home2 = _radiation_sample(rng, home, extras, xfer_penalty=0.7)
    work1 = _radiation_sample(rng, home, extras, xfer_penalty=0.6)
    work2 = _radiation_sample(rng, home, extras, xfer_penalty=0.6)
    hobby1 = _corridor_sample(rng, home, graph, extras)
    hobby2 = _radiation_sample(rng, home, extras, xfer_penalty=0.5)
    clock_shift_min = rng.randrange(-150, 210)  # realistic flexible working hours

    if arch == "epr_radiation":
        # True Song et al. EPR: explore with P_new = rho * S^(-gamma), else preferential return
        rho = rng.uniform(0.35, 0.65)
        gamma = rng.uniform(0.35, 0.65)
        vis_counts: Dict[int, int] = {home: 2}
        day = 0
        while len(out) < length and day < 600:
            cur_date = base_dt + timedelta(days=day)
            if rng.random() < 0.22:
                day += 1
                continue
            cur = home
            t = cur_date + timedelta(hours=8 + rng.randrange(4), minutes=rng.randrange(60) + clock_shift_min)
            n_hops = rng.choices([1, 2, 3], weights=[0.55, 0.30, 0.15])[0]
            for _ in range(n_hops):
                s_cnt = len(vis_counts)
                p_new = min(0.85, rho * (s_cnt ** (-gamma)))
                if rng.random() < p_new or s_cnt <= 1:
                    nxt = _radiation_sample(rng, cur, extras, xfer_penalty=0.55)
                else:
                    cands = [k for k in vis_counts if k != cur]
                    wts = [vis_counts[k] for k in cands]
                    nxt = rng.choices(cands, weights=wts)[0]
                add_ride(cur, nxt, t)
                vis_counts[nxt] = vis_counts.get(nxt, 0) + 1
                cur = nxt
                t += timedelta(hours=2 + rng.randrange(5), minutes=rng.randrange(60))
            if cur != home and rng.random() < 0.88:
                add_ride(cur, home, t + timedelta(hours=rng.randrange(3), minutes=rng.randrange(60)))
                vis_counts[home] += 1
            day += 1

    elif arch == "polycentric":
        # 2 homes (e.g. weekday apartment + weekend partner/parents) + custom per-weekday anchors
        rest_days = set(rng.sample([1, 2, 3, 4, 5, 6, 7], 2))
        gym_days = set(rng.sample([d for d in range(1, 8) if d not in rest_days], 2))
        day = 0
        while len(out) < length and day < 700:
            cur_date = base_dt + timedelta(days=day)
            dow = cur_date.isoweekday()
            cur_home = home2 if dow in rest_days else home
            am = cur_date + timedelta(hours=8, minutes=rng.randrange(90) + clock_shift_min)
            if dow not in rest_days:
                dst = work1 if rng.random() < 0.78 else work2
                add_ride(cur_home, dst, am)
                pm = am + timedelta(hours=9 + rng.randrange(2), minutes=rng.randrange(60))
                if dow in gym_days and rng.random() < 0.82:
                    add_ride(dst, hobby1, pm)
                    add_ride(hobby1, cur_home, pm + timedelta(hours=2, minutes=rng.randrange(40)))
                else:
                    add_ride(dst, cur_home, pm)
            else:
                if rng.random() < 0.75:
                    dst = hobby2 if rng.random() < 0.62 else _radiation_sample(rng, cur_home, extras)
                    t_out = cur_date + timedelta(hours=11 + rng.randrange(4), minutes=rng.randrange(60))
                    add_ride(cur_home, dst, t_out)
                    add_ride(dst, cur_home, t_out + timedelta(hours=4 + rng.randrange(4), minutes=rng.randrange(60)))
            day += 1

    elif arch == "gradual_drift":
        # Smooth logistic preference drift from (work1, hobby1) -> (work2, hobby2) + a mid-stream vacation
        vacation_day = rng.randrange(18, 35)
        vacation_len = rng.randrange(15, 50)
        mid_step = length * rng.uniform(0.38, 0.58)
        slope = rng.uniform(0.08, 0.18)
        day = 0
        while len(out) < length and day < 800:
            if day == vacation_day:
                day += vacation_len
                continue
            cur_date = base_dt + timedelta(days=day)
            is_w = working_day(cur_date)
            p_new_regime = 1.0 / (1.0 + math.exp(-slope * (len(out) - mid_step)))
            am = cur_date + timedelta(hours=8, minutes=rng.randrange(75) + clock_shift_min)
            if is_w:
                dst = work2 if rng.random() < p_new_regime else work1
                if rng.random() < 0.08:
                    dst = _corridor_sample(rng, home, graph, extras)
                add_ride(home, dst, am)
                add_ride(dst, home, am + timedelta(hours=9 + rng.randrange(3), minutes=rng.randrange(60)))
            else:
                if rng.random() < 0.68:
                    dst = hobby2 if rng.random() < p_new_regime else hobby1
                    if rng.random() < 0.25:
                        dst = _radiation_sample(rng, home, extras)
                    t_out = cur_date + timedelta(hours=10 + rng.randrange(5), minutes=rng.randrange(60))
                    add_ride(home, dst, t_out)
                    add_ride(dst, home, t_out + timedelta(hours=4 + rng.randrange(4), minutes=rng.randrange(60)))
            day += 1

    elif arch == "hospital_shift":
        # 5-day or 6-day rotating shift: Day(07:00->17:00), Evening(14:30->23:30), Night(21:30->next day 08:00), Rest, Rest
        cycle = rng.choice([5, 6])
        day = 0
        while len(out) < length and day < 800:
            cur_date = base_dt + timedelta(days=day)
            phase = day % cycle
            if phase == 0:  # Day shift
                t1 = cur_date + timedelta(hours=7, minutes=rng.randrange(45))
                add_ride(home, work1, t1)
                add_ride(work1, home, t1 + timedelta(hours=9, minutes=rng.randrange(50)))
            elif phase == 1:  # Evening shift
                t1 = cur_date + timedelta(hours=14, minutes=rng.randrange(60))
                add_ride(home, work1, t1)
                add_ride(work1, home, t1 + timedelta(hours=8, minutes=30 + rng.randrange(45)))
            elif phase == 2:  # Night shift crossing midnight!
                t1 = cur_date + timedelta(hours=21, minutes=rng.randrange(50))
                add_ride(home, work2 if cycle == 6 else work1, t1)
                add_ride(work2 if cycle == 6 else work1, home, t1 + timedelta(hours=10, minutes=rng.randrange(50)))
            elif phase == 3 and cycle == 6:
                t1 = cur_date + timedelta(hours=11, minutes=rng.randrange(90))
                add_ride(home, hobby1, t1)
                add_ride(hobby1, home, t1 + timedelta(hours=4, minutes=rng.randrange(60)))
            else:  # Rest day
                if rng.random() < 0.45:
                    dst = hobby1 if rng.random() < 0.5 else _radiation_sample(rng, home, extras)
                    t1 = cur_date + timedelta(hours=12 + rng.randrange(4), minutes=rng.randrange(60))
                    add_ride(home, dst, t1)
                    add_ride(dst, home, t1 + timedelta(hours=3 + rng.randrange(4), minutes=rng.randrange(60)))
            day += 1

    elif arch == "erratic_sparse":
        # Heavy-tailed inter-trip intervals, 35% omission rate, mixed corridor/anchor trips
        t = base_dt + timedelta(hours=9, minutes=rng.randrange(60))
        anchors = [work1, work2, hobby1, hobby2]
        while len(out) < length:
            gap_days = min(28.0, math.exp(rng.gauss(0.8, 1.1)))
            t += timedelta(days=gap_days)
            t = t.replace(hour=(8 + rng.randrange(12)) % 24, minute=rng.randrange(60))
            dst = rng.choice(anchors) if rng.random() < 0.65 else _corridor_sample(rng, home, graph, extras)
            add_ride(home, dst, t, mp=0.35)
            if rng.random() < 0.25:
                mid = _corridor_sample(rng, dst, graph, extras)
                add_ride(dst, mid, t + timedelta(hours=2, minutes=rng.randrange(50)), mp=0.35)
                add_ride(mid, home, t + timedelta(hours=5, minutes=rng.randrange(60)), mp=0.35)
            else:
                add_ride(dst, home, t + timedelta(hours=3 + rng.randrange(6), minutes=rng.randrange(60)), mp=0.35)

    elif arch == "corridor_rider":
        # Strongly transfer-averse rider (0-transfer same-line bias + local corridor neighborhood)
        day = 0
        w_work = _corridor_sample(rng, home, graph, extras)
        w_lei = _corridor_sample(rng, home, graph, extras)
        while len(out) < length and day < 700:
            cur_date = base_dt + timedelta(days=day)
            is_w = working_day(cur_date)
            am = cur_date + timedelta(hours=7 + rng.randrange(3), minutes=rng.randrange(60))
            if is_w:
                dst = w_work if rng.random() < 0.80 else _corridor_sample(rng, home, graph, extras)
                add_ride(home, dst, am)
                add_ride(dst, home, am + timedelta(hours=9 + rng.randrange(3), minutes=rng.randrange(60)))
            else:
                if rng.random() < 0.72:
                    dst = w_lei if rng.random() < 0.45 else _corridor_sample(rng, home, graph, extras)
                    t_out = cur_date + timedelta(hours=10 + rng.randrange(5), minutes=rng.randrange(60))
                    add_ride(home, dst, t_out)
                    add_ride(dst, home, t_out + timedelta(hours=4 + rng.randrange(4), minutes=rng.randrange(60)))
            day += 1

    return out[:length]


def realworld_users(graph: Dict[str, object], start: int = 260000, n: int = 156, length: int = 88):
    extras = build_topology_extras(graph)
    users = []
    for i in range(n):
        arch = REALWORLD_ARCHS[i % len(REALWORLD_ARCHS)]
        seq = generate_realworld_user(start + i, arch, graph, extras, length=length)
        if seq:
            users.append((arch, start + i, seq))
    return users


def meta_prior_users(graph: Dict[str, object], start: int = 220000, n: int = 600, length: int = 80):
    """Diverse training-only meta-prior trajectories (domain-randomized clocks, priors, pauses, omissions)."""
    from data_gen import build_split_sequences
    from shift import shift_users

    extras = build_topology_extras(graph)
    n_sta = int(graph["n_stations"])
    users = []

    # 1) 200 domain-randomized permuted/clock-shifted/paused trajectories (teaches OOD prior shrinkage & clock invariance!)
    base_seqs = build_split_sequences(graph, start, n // 3, length)
    for idx, (kind, uid, seq) in enumerate(base_seqs):
        rng = random.Random(uid + 700000)
        permute = rng.random() < 0.55
        if permute:
            nodes = list(range(n_sta))
            rng.shuffle(nodes)
        else:
            nodes = None
        offset = rng.randrange(-240, 241) * 60000
        has_pause = rng.random() < 0.65
        pause_at = rng.randrange(8, max(9, len(seq) - 8))
        pause_days = rng.randrange(14, 75)
        drop_p = rng.uniform(0.05, 0.35)
        end = rng.randint(6, 24) if (kind == "tourist" and rng.random() < 0.6) else len(seq)
        out = []
        for i, (a, b, t) in enumerate(seq[:end]):
            if rng.random() < drop_p:
                continue
            na = nodes[a] if nodes else a
            nb = nodes[b] if nodes else b
            nt = t + offset + (pause_days * 86400000 if (has_pause and i >= pause_at) else 0)
            if out and nt <= out[-1][2]:
                nt = out[-1][2] + 60000
            out.append((na, nb, nt))
        if len(out) >= 4:
            users.append(("meta_rand", uid, out))

    # 2) 200 generalized local-neighborhood / variable-radius / multi-anchor shift trajectories
    for i in range(n // 3):
        seed = start + 10000 + i
        rng = random.Random(seed)
        k_anc = rng.randint(4, 7)
        anchors = rng.sample(range(n_sta), k_anc)
        t = 1767225600000 + rng.randrange(120) * 86400000
        reloc_day = rng.randrange(12, 30)
        pause_days = rng.choice([0, 15, 30, 45, 60, 75])
        radius = rng.choice([20, 30, 40, 55, 80])
        period = rng.choice([2, 3, 4, 5, 7])
        drop_p = rng.uniform(0.10, 0.32)
        seq = []
        n_days = rng.randint(6, 12) if seed % 6 == 0 else rng.randint(32, 52)
        for day in range(n_days):
            t += 86400000
            if day == reloc_day:
                t += pause_days * 86400000
            if rng.random() < 0.20:
                continue
            home = anchors[0] if day < reloc_day else anchors[1]
            if rng.random() < 0.30:
                dest = int(rng.choice(graph["hop_dist"][home].argsort()[1 : radius + 1]))
            elif rng.random() < 0.40:
                dest = rng.choice(anchors[2:])
            else:
                dest = anchors[2 + (day % min(period, k_anc - 2))]
            out_t = t + rng.randrange(540) * 60000
            dwell = rng.randrange(90, 720) * 60000
            for a, b, u in [(home, dest, out_t), (dest, home, out_t + dwell)]:
                if a != b and rng.random() > drop_p:
                    if seq and u <= seq[-1][2]:
                        u = seq[-1][2] + 60000
                    seq.append((a, b, u))
        if len(seq) >= 4:
            users.append(("meta_local", seed, seq[:length]))

    # 3) 200+ generic radiation / transfer-averse / multi-hop / gradual-drift / noisy-anchor prior trajectories
    # (TabPFN prior diversity: teaches general in-context uncertainty calibration & non-workingDay schedules!)
    n_rem = n - 2 * (n // 3)
    for i in range(n_rem):
        seed = start + 20000 + i
        rng = random.Random(seed)
        home = rng.randrange(n_sta)
        home_b = _radiation_sample(rng, home, extras, xfer_penalty=rng.uniform(0.35, 0.85))
        anchors = [_radiation_sample(rng, home, extras, xfer_penalty=rng.uniform(0.35, 0.85)) for _ in range(5)]
        rest = set(rng.sample(range(1, 8), rng.choice([1, 2, 3])))
        t_base = datetime(2026, 1, 1, tzinfo=SH_TZ) + timedelta(days=rng.randrange(260))
        shift_m = rng.randrange(-200, 201)
        drop_p = rng.uniform(0.08, 0.36)
        explore_p = rng.uniform(0.05, 0.45)  # diverse intrinsic novelty / exploration rates!
        use_rad = rng.random() < 0.55
        use_two_homes = rng.random() < 0.30
        use_grad_drift = rng.random() < 0.30
        use_multihop = rng.random() < 0.35
        seq = []
        day = 0
        while len(seq) < length and day < 600:
            d = t_base + timedelta(days=day)
            if rng.random() < 0.18:
                day += 1
                continue
            cur_h = home_b if (use_two_homes and d.isoweekday() in rest) else home
            am = d + timedelta(hours=8 + rng.randrange(4), minutes=rng.randrange(60) + shift_m)
            drift_w = (len(seq) / max(1, length)) if use_grad_drift else 0.0
            if rng.random() < explore_p:
                dst = _radiation_sample(rng, cur_h, extras) if use_rad else _corridor_sample(rng, cur_h, graph, extras)
            elif d.isoweekday() not in rest:
                main_a = anchors[1] if rng.random() < drift_w else anchors[0]
                dst = main_a if rng.random() < 0.72 else rng.choice(anchors[:3])
            else:
                alt_a = anchors[3] if rng.random() < drift_w else anchors[2]
                dst = alt_a if rng.random() < 0.55 else (_radiation_sample(rng, cur_h, extras) if use_rad else _corridor_sample(rng, cur_h, graph, extras))
            cur_t = am
            if cur_h != dst and rng.random() > drop_p:
                ts = int(cur_t.timestamp() * 1000)
                if seq and ts <= seq[-1][2]:
                    ts = seq[-1][2] + 60000
                seq.append((cur_h, dst, ts))
            if use_multihop and rng.random() < 0.45:
                mid = anchors[4] if rng.random() < 0.55 else _corridor_sample(rng, dst, graph, extras)
                cur_t = cur_t + timedelta(hours=3 + rng.randrange(5), minutes=rng.randrange(60))
                if dst != mid and rng.random() > drop_p:
                    ts = int(cur_t.timestamp() * 1000)
                    if seq and ts <= seq[-1][2]:
                        ts = seq[-1][2] + 60000
                    seq.append((dst, mid, ts))
                cur_t = cur_t + timedelta(hours=2 + rng.randrange(3), minutes=rng.randrange(60))
                if mid != cur_h and rng.random() > drop_p:
                    ts = int(cur_t.timestamp() * 1000)
                    if seq and ts <= seq[-1][2]:
                        ts = seq[-1][2] + 60000
                    seq.append((mid, cur_h, ts))
            else:
                pm = cur_t + timedelta(hours=4 + rng.randrange(7), minutes=rng.randrange(60))
                if cur_h != dst and rng.random() > drop_p:
                    ts = int(pm.timestamp() * 1000)
                    if seq and ts <= seq[-1][2]:
                        ts = seq[-1][2] + 60000
                    seq.append((dst, cur_h, ts))
            day += 1
        if len(seq) >= 4:
            users.append(("meta_phys", seed, seq[:length]))

    return users


if __name__ == "__main__":
    from pathlib import Path
    from graph_features import load_metro_graph

    g = load_metro_graph(Path(__file__).resolve().parents[1])
    rw = realworld_users(g, 260000, 156, 88)
    n_trips = sum(len(s) for _, _, s in rw)
    unseen = 0
    for _, _, seq in rw:
        seen = set()
        for a, b, _ in seq:
            if b not in seen:
                unseen += 1
            seen.add(a); seen.add(b)
    print(f"realworld_locked: {len(rw)} users, {n_trips} trips, unseen={unseen} ({unseen/n_trips:.1%})")
