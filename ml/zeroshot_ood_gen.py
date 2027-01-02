#!/usr/bin/env python3
"""
Completely Unseen Zero-Shot Out-of-Distribution (OOD) Mobility Benchmark (`zeroshot_ood`).

STRICTLY TEST-ONLY! None of these 6 generative mechanisms EVER appear in `data_gen.py`,
`shift.py`, `realworld_gen.py`, or any training prior:
  1. seasonal_switch        : 3-phase reversible+irreversible routine (A -> B -> A+C)
  2. biweekly_custody       : Exact 14-day period (even vs odd weeks; NOT in BMA's 11 hypotheses!)
  3. weekend_intercity_hub  : Regular commute + Fri/Sun trips to major rail/airport hubs & multi-day trips
  4. night_owl_bar_hopper   : Reverse nocturnal clock (18:00-04:00) with 3-hop social chains
  5. transfer_ring_rider    : Strictly 0-transfer / adjacent-hop exploration along connected metro rings
  6. bursty_gig_worker      : 4-6 sequential point-to-point deliveries/day with 45-min dwells & 25% omissions

Seed range: 300000 .. 300119 (120 users x 80 trips).
"""

from __future__ import annotations

import json
import math
import random
from datetime import datetime, timedelta
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np

from data_gen import SH_TZ, working_day
from graph_features import load_metro_graph
from realworld_gen import build_topology_extras, _sample_from_weights

ZEROSHOT_ARCHS = [
    "seasonal_switch",
    "biweekly_custody",
    "weekend_intercity_hub",
    "night_owl_bar_hopper",
    "transfer_ring_rider",
    "bursty_gig_worker",
]


def _ring_sample(rng: random.Random, origin: int, graph: Dict[str, object], extras: Dict[str, np.ndarray]) -> int:
    xfer = extras["min_xfer"][origin]
    hop = graph["hop_dist"][origin]
    w = np.where(xfer == 0, 6.0, np.where(xfer == 1, 0.8, 0.05)) * np.exp(-np.abs(hop - 4.0) / 5.0)
    w[origin] = 0.0
    return _sample_from_weights(rng, w)


def _hub_sample(rng: random.Random, origin: int, graph: Dict[str, object]) -> int:
    hubs = [int(s) for s in graph["roles"]["super_hub"] if int(s) != origin]
    if hubs:
        return rng.choice(hubs)
    return (origin + 1) % int(graph["n_stations"])


def generate_zeroshot_user(
    seed: int,
    arch: str,
    graph: Dict[str, object],
    extras: Dict[str, np.ndarray],
    length: int = 80,
) -> List[Tuple[int, int, int]]:
    rng = random.Random(seed)
    n_sta = int(graph["n_stations"])
    base_dt = datetime(2026, 1, 1, 0, 0, tzinfo=SH_TZ) + timedelta(days=rng.randrange(0, 220))
    out: List[Tuple[int, int, int]] = []
    miss_p = rng.uniform(0.10, 0.22)

    def add_ride(a: int, b: int, dt: datetime, mp: float | None = None):
        if len(out) >= length or a == b:
            return
        if rng.random() < (miss_p if mp is None else mp):
            return
        ts = int(dt.timestamp() * 1000)
        if out and ts <= out[-1][2]:
            ts = out[-1][2] + 60000
        out.append((a, b, ts))

    home = rng.randrange(n_sta)
    workA = rng.randrange(n_sta)
    workB = rng.randrange(n_sta)
    workC = rng.randrange(n_sta)
    homeB = rng.randrange(n_sta)
    lei = [int(s) for s in graph["roles"]["leisure"]]
    hubs = [int(s) for s in graph["roles"]["super_hub"]]

    if arch == "seasonal_switch":
        # 3 phases: trips 0..26 (home<->workA), trips 27..52 (homeB<->workB), trips 53..79 (home<->workC)
        day = 0
        while len(out) < length and day < 700:
            d = base_dt + timedelta(days=day)
            if working_day(d):
                if len(out) < 26:
                    h, w = home, workA
                elif len(out) < 52:
                    h, w = homeB, workB
                else:
                    h, w = home, workC
                am = d + timedelta(hours=8, minutes=rng.randrange(60))
                add_ride(h, w, am)
                add_ride(w, h, am + timedelta(hours=9, minutes=rng.randrange(60)))
            else:
                if rng.random() < 0.55:
                    h = homeB if (26 <= len(out) < 52) else home
                    dst = rng.choice(lei) if rng.random() < 0.7 else _ring_sample(rng, h, graph, extras)
                    t1 = d + timedelta(hours=11 + rng.randrange(4), minutes=rng.randrange(60))
                    add_ride(h, dst, t1)
                    add_ride(dst, h, t1 + timedelta(hours=4, minutes=rng.randrange(60)))
            day += 1

    elif arch == "biweekly_custody":
        # True 14-day cycle: even ISO weeks use (home, workA), odd ISO weeks use (homeB, workB)
        day = 0
        while len(out) < length and day < 700:
            d = base_dt + timedelta(days=day)
            week_parity = (day // 7) & 1
            h = home if week_parity == 0 else homeB
            w = workA if week_parity == 0 else workB
            if d.isoweekday() <= 5:
                am = d + timedelta(hours=7 + rng.randrange(2), minutes=rng.randrange(60))
                add_ride(h, w, am)
                add_ride(w, h, am + timedelta(hours=9 + rng.randrange(2), minutes=rng.randrange(60)))
            elif d.isoweekday() == 6 and rng.random() < 0.65:
                dst = workC if week_parity == 0 else rng.choice(lei)
                t1 = d + timedelta(hours=10 + rng.randrange(4), minutes=rng.randrange(60))
                add_ride(h, dst, t1)
                add_ride(dst, h, t1 + timedelta(hours=4, minutes=rng.randrange(60)))
            day += 1

    elif arch == "weekend_intercity_hub":
        # Mon-Thu normal commute; Fri evening home/work -> super_hub; Sun evening super_hub -> home
        hub_main = _hub_sample(rng, home, graph)
        hub_alt = _hub_sample(rng, home, graph)
        day = 0
        while len(out) < length and day < 700:
            d = base_dt + timedelta(days=day)
            dow = d.isoweekday()
            if dow <= 4:
                am = d + timedelta(hours=8, minutes=rng.randrange(50))
                add_ride(home, workA, am)
                add_ride(workA, home, am + timedelta(hours=9, minutes=rng.randrange(50)))
            elif dow == 5:
                am = d + timedelta(hours=8, minutes=rng.randrange(50))
                add_ride(home, workA, am)
                hb = hub_main if rng.random() < 0.78 else hub_alt
                add_ride(workA, hb, am + timedelta(hours=9, minutes=rng.randrange(60)))
            elif dow == 7:
                hb = hub_main if rng.random() < 0.78 else hub_alt
                add_ride(hb, home, d + timedelta(hours=19 + rng.randrange(3), minutes=rng.randrange(60)))
            day += 1

    elif arch == "night_owl_bar_hopper":
        # Nocturnal 3-hop chains (18:00 -> 21:00 -> 00:30 -> 02:30), 25% novel leisure/ring
        spots = [rng.choice(lei) for _ in range(4)]
        day = 0
        while len(out) < length and day < 600:
            d = base_dt + timedelta(days=day)
            if rng.random() < 0.35:
                day += 1
                continue
            s1 = spots[0] if rng.random() < 0.65 else rng.choice(spots)
            s2 = spots[1] if rng.random() < 0.55 else (rng.choice(lei) if rng.random() < 0.6 else _ring_sample(rng, s1, graph, extras))
            t1 = d + timedelta(hours=18 + rng.randrange(3), minutes=rng.randrange(60))
            add_ride(home, s1, t1)
            add_ride(s1, s2, t1 + timedelta(hours=2 + rng.randrange(2), minutes=rng.randrange(50)))
            add_ride(s2, home, t1 + timedelta(hours=5 + rng.randrange(3), minutes=rng.randrange(50)))
            day += 1

    elif arch == "transfer_ring_rider":
        # Strictly 0-transfer / near-ring commute + frequent 0-transfer explorations
        w0 = _ring_sample(rng, home, graph, extras)
        w1 = _ring_sample(rng, home, graph, extras)
        day = 0
        while len(out) < length and day < 600:
            d = base_dt + timedelta(days=day)
            if working_day(d):
                dst = w0 if rng.random() < 0.72 else (w1 if rng.random() < 0.5 else _ring_sample(rng, home, graph, extras))
                t1 = d + timedelta(hours=8 + rng.randrange(2), minutes=rng.randrange(60))
                add_ride(home, dst, t1)
                add_ride(dst, home, t1 + timedelta(hours=8 + rng.randrange(3), minutes=rng.randrange(60)))
            elif rng.random() < 0.70:
                dst = _ring_sample(rng, home, graph, extras)
                t1 = d + timedelta(hours=11 + rng.randrange(4), minutes=rng.randrange(60))
                add_ride(home, dst, t1)
                add_ride(dst, home, t1 + timedelta(hours=3 + rng.randrange(3), minutes=rng.randrange(60)))
            day += 1

    elif arch == "bursty_gig_worker":
        # Point-to-point metro courier: 4-5 stops/day across a recurring + exploratory hub set, 25% missing logs
        zone = [home] + [_ring_sample(rng, home, graph, extras) for _ in range(5)] + [rng.choice(hubs) for _ in range(2)]
        day = 0
        while len(out) < length and day < 500:
            d = base_dt + timedelta(days=day)
            if rng.random() < 0.25:
                day += 1
                continue
            cur = home
            t = d + timedelta(hours=9 + rng.randrange(2), minutes=rng.randrange(60))
            n_legs = rng.randint(3, 5)
            for _ in range(n_legs):
                if rng.random() < 0.72:
                    cands = [z for z in zone if z != cur]
                    nxt = rng.choice(cands)
                else:
                    nxt = _ring_sample(rng, cur, graph, extras)
                add_ride(cur, nxt, t, mp=0.25)
                cur = nxt
                t += timedelta(minutes=45 + rng.randrange(75))
            if cur != home:
                add_ride(cur, home, t + timedelta(minutes=45 + rng.randrange(60)), mp=0.25)
            day += 1

    return out[:length]


def build_zeroshot_ood(graph: Dict[str, object], start: int = 300000, n: int = 120, length: int = 80):
    extras = build_topology_extras(graph)
    users = []
    for i in range(n):
        arch = ZEROSHOT_ARCHS[i % len(ZEROSHOT_ARCHS)]
        seq = generate_zeroshot_user(start + i, arch, graph, extras, length=length)
        if seq:
            users.append((arch, start + i, seq))
    return users


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    g = load_metro_graph(root)
    users = build_zeroshot_ood(g)
    out_p = root / "build/amie/zeroshot_ood.json"
    out_p.write_text(json.dumps(dict(names=g["station_names"], masks=g["line_masks"].tolist(), users=users)))
    n_q = sum(len(s) for _, _, s in users)
    print(f"Wrote {out_p}: {len(users)} users, {n_q} queries across {len(ZEROSHOT_ARCHS)} completely unseen OOD regimes")
