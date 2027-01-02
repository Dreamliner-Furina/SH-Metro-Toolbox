#!/usr/bin/env python3
"""
Leak-Free Multi-Persona Mobility Data Generator for Trip Transformer V3.

Strictly separated seed partitions:
  - Pretrain Train:       seeds 10000 .. 19999 (diverse personas on real 415-station SH Metro graph)
  - Pretrain Validation:  seeds 20000 .. 20999 (early stopping / LR schedule / scale selection)
  - Cold-Start Dev Bench: seeds 30000 .. 30099 (100 unseen dev users across 10 archetypes)
  - Repo Stress Dev:      seeds [13, 47, 101, 211, 307] (exact tool/evaluate.dart dev protocol)
  - LOCKED Held-Out Multi-Archetype Test: seeds 40000 .. 40199 (200 unseen test users)
  - LOCKED Repo Stress Held-Out:          seeds [503, 617, 733, 839, 947]

Every sequence is chronological [(from_id, to_id, timestamp_ms), ...], interpreted in
Asia/Shanghai UTC+8 with official 2026/2027 holiday/makeup-workday calendar.
"""

from __future__ import annotations

import math
import random
from datetime import datetime, timedelta, timezone
from typing import Dict, List, Tuple

import numpy as np

SH_TZ = timezone(timedelta(hours=8))

ARCHETYPES = [
    "commuter",          # Regular residential <-> CBD/work on workingDay + weekend leisure
    "student",           # Campus/dorm <-> university/city + class schedule variation
    "shift_worker",      # 2-on-2-off or 3-day rotating shift + night shift
    "tourist",           # Short multi-day gateway <-> landmarks/leisure (high unseen-station ratio!)
    "low_freq",          # Sparse 1-2 trips/week across hubs & corridors
    "holiday_sensitive", # Strong divergence on official Chinese holidays & makeup workdays
    "multi_hop_chain",   # Daily 3-hop chain: Home -> Work -> Third place -> Home
    "drift_relocator",   # Mid-trajectory relocation or routine reversal
    "random_explorer",   # Gravity-model random outbound + regular return leg
    "reverse_schedule",  # Works weekends/holidays, rests on weekdays
]


def shanghai_clock(ms: int) -> datetime:
    return datetime.fromtimestamp(ms / 1000.0, tz=timezone.utc) + timedelta(hours=8)


def working_day(day: datetime) -> bool:
    n = day.month * 100 + day.day
    if day.year == 2026:
        if n in {104, 214, 228, 509, 920, 1010}:
            return True
        if (
            n <= 103
            or 215 <= n <= 223
            or 404 <= n <= 406
            or 501 <= n <= 505
            or 619 <= n <= 621
            or 925 <= n <= 927
            or 1001 <= n <= 1007
        ):
            return False
    elif day.year == 2027:
        if n in {131, 214, 508, 926, 1009}:
            return True
        if (
            n <= 103
            or 205 <= n <= 213
            or 403 <= n <= 405
            or 501 <= n <= 505
            or n == 609
            or n == 915
            or 1001 <= n <= 1007
        ):
            return False
    return day.isoweekday() <= 5


def _gravity_sample(
    rng: random.Random,
    origin: int,
    graph: Dict[str, object],
    candidate_pool: List[int] | None = None,
    same_line_boost: float = 2.4,
    dist_scale_km: float = 14.0,
    prior_power: float = 1.6,
) -> int:
    """Sample a plausible Shanghai Metro destination using a gravity + same-line corridor model."""
    km_row = graph["km_dist"][origin]
    prior = graph["station_prior"]
    masks = graph["line_masks"]
    omask = int(masks[origin])
    pool = candidate_pool if candidate_pool is not None else graph["roles"]["all"]

    weights = []
    valid = []
    for s in pool:
        if s == origin:
            continue
        d = float(km_row[s])
        # Realistic trip length peaks between 3 km and 25 km (very short 1-stop or ultra-long penalized)
        dist_w = math.exp(-abs(d - 9.0) / dist_scale_km)
        line_w = same_line_boost if (int(masks[s]) & omask) != 0 else 1.0
        w = (float(prior[s]) ** prior_power) * dist_w * line_w
        if w > 0:
            valid.append(s)
            weights.append(w)
    if not valid:
        s = rng.randrange(graph["n_stations"])
        return (s + 1) % graph["n_stations"] if s == origin else s
    total = sum(weights)
    r = rng.random() * total
    acc = 0.0
    for s, w in zip(valid, weights):
        acc += w
        if acc >= r:
            return s
    return valid[-1]


def generate_persona_sequence(
    seed: int,
    archetype: str,
    graph: Dict[str, object],
    length: int = 124,
) -> List[Tuple[int, int, int]]:
    """
    Generate one chronological passenger trajectory on the real 415-station Shanghai Metro graph.
    Returns list of (from_id, to_id, timestamp_ms).
    """
    rng = random.Random(seed)
    n_sta = graph["n_stations"]
    roles = graph["roles"]

    # Random start date across 2026-01-01 .. 2026-10-15 so holidays/seasons vary widely
    start_day_offset = rng.randrange(0, 280)
    base_dt = datetime(2026, 1, 1, 0, 0, tzinfo=SH_TZ) + timedelta(days=start_day_offset)

    # Pick realistic home/work/secondary anchors using gravity model
    home_pool = roles["residential"] if rng.random() < 0.72 else roles["all"]
    home = rng.choice(home_pool)
    work = _gravity_sample(rng, home, graph, roles["cbd"] if rng.random() < 0.75 else roles["all"], same_line_boost=2.8)
    work2 = _gravity_sample(rng, home, graph, roles["cbd"] if rng.random() < 0.65 else roles["all"], same_line_boost=2.0)
    if work2 == work:
        work2 = _gravity_sample(rng, home, graph, roles["all"])
    work3 = _gravity_sample(rng, home, graph, roles["all"], same_line_boost=1.8)
    leisure1 = _gravity_sample(rng, home, graph, roles["leisure"], same_line_boost=1.8, prior_power=1.8)
    leisure2 = _gravity_sample(rng, home, graph, roles["leisure"], same_line_boost=1.4, prior_power=1.6)
    uni = _gravity_sample(rng, home, graph, roles["university"], same_line_boost=2.2)

    out: List[Tuple[int, int, int]] = []
    miss_prob = rng.uniform(0.08, 0.22)
    am_base_hour = rng.choice([7, 7, 8, 8, 8, 9])

    def add_ride(frm: int, to: int, dt_obj: datetime, allow_miss: bool = True):
        if len(out) >= length or frm == to:
            return
        if allow_miss and rng.random() < miss_prob:
            return
        ts = int(dt_obj.timestamp() * 1000)
        if out and ts <= out[-1][2]:
            ts = out[-1][2] + 60000
        out.append((frm, to, ts))

    day = 0
    max_days = 900
    while len(out) < length and day < max_days:
        cur_date = base_dt + timedelta(days=day)
        is_work = working_day(cur_date)
        is_wd5 = cur_date.isoweekday() <= 5
        am = cur_date + timedelta(hours=am_base_hour + rng.randrange(2), minutes=rng.randrange(60))

        if archetype == "commuter":
            # Standard Shanghai commuter: residential <-> CBD on workingDay, leisure on weekend
            if is_work:
                dst = _gravity_sample(rng, home, graph, roles["super_hub"]) if rng.random() < 0.10 else work
                add_ride(home, dst, am)
                if rng.random() < 0.15:
                    mid = _gravity_sample(rng, dst, graph, roles["cbd"], dist_scale_km=8.0)
                    add_ride(dst, mid, am + timedelta(hours=4, minutes=rng.randrange(40)))
                    add_ride(mid, dst, am + timedelta(hours=6, minutes=rng.randrange(30)))
                add_ride(dst, home, am + timedelta(hours=9 + rng.randrange(3), minutes=rng.randrange(60)))
            else:
                if rng.random() < 0.72:
                    dst = leisure1 if rng.random() < 0.55 else (leisure2 if rng.random() < 0.5 else _gravity_sample(rng, home, graph, roles["leisure"]))
                    t_out = cur_date + timedelta(hours=10 + rng.randrange(5), minutes=rng.randrange(60))
                    add_ride(home, dst, t_out)
                    add_ride(dst, home, t_out + timedelta(hours=4 + rng.randrange(5), minutes=rng.randrange(60)))

        elif archetype == "student":
            if is_wd5:
                # Some weekdays go to campus, Tue/Thu may visit another hub/library
                dst = uni if (cur_date.isoweekday() in {1, 3, 5} or rng.random() < 0.72) else leisure1
                t_out = cur_date + timedelta(hours=7 + rng.randrange(3), minutes=rng.randrange(60))
                add_ride(home, dst, t_out)
                add_ride(dst, home, t_out + timedelta(hours=6 + rng.randrange(5), minutes=rng.randrange(60)))
            else:
                if rng.random() < 0.78:
                    dst = leisure1 if rng.random() < 0.5 else _gravity_sample(rng, home, graph, roles["leisure"])
                    t_out = cur_date + timedelta(hours=11 + rng.randrange(5), minutes=rng.randrange(60))
                    add_ride(home, dst, t_out)
                    add_ride(dst, home, t_out + timedelta(hours=4 + rng.randrange(4), minutes=rng.randrange(60)))

        elif archetype == "shift_worker":
            cycle = rng.choice([4, 4, 3]) if day == 0 else getattr(rng, "_shift_cycle", 4)
            setattr(rng, "_shift_cycle", cycle)
            if cycle == 4:
                dst = work if (day % 4 < 2) else work2
            else:
                dst = [work, work2, work3][day % 3]
            is_night = (day % 6 >= 4) and (seed % 3 == 0)
            t_out = cur_date + timedelta(hours=(20 if is_night else 7) + rng.randrange(2), minutes=rng.randrange(60))
            add_ride(home, dst, t_out)
            add_ride(dst, home, t_out + timedelta(hours=9 + rng.randrange(3), minutes=rng.randrange(60)))

        elif archetype == "tourist":
            # Multi-hop sightseeing starting from rail/air gateway or hotel near hub
            cur = rng.choice(roles["gateway"]) if len(out) == 0 else home
            t_cur = cur_date + timedelta(hours=9 + rng.randrange(2), minutes=rng.randrange(60))
            stops = rng.randint(2, 4)
            for _ in range(stops):
                nxt = _gravity_sample(rng, cur, graph, roles["leisure"] + roles["super_hub"], same_line_boost=2.2, prior_power=2.0)
                add_ride(cur, nxt, t_cur, allow_miss=False)
                cur = nxt
                t_cur += timedelta(hours=2 + rng.randrange(3), minutes=rng.randrange(45))
            if rng.random() < 0.7:
                add_ride(cur, home, t_cur, allow_miss=False)

        elif archetype == "low_freq":
            # Only rides 1-3 days per week, mostly to major hubs or same-line hubs
            if rng.random() < 0.30:
                dst = work if rng.random() < 0.45 else _gravity_sample(rng, home, graph, roles["super_hub"] + roles["leisure"], same_line_boost=2.6)
                t_out = cur_date + timedelta(hours=9 + rng.randrange(7), minutes=rng.randrange(60))
                add_ride(home, dst, t_out)
                add_ride(dst, home, t_out + timedelta(hours=3 + rng.randrange(5), minutes=rng.randrange(60)))

        elif archetype == "holiday_sensitive":
            dst = work if is_work else leisure1
            add_ride(home, dst, am)
            if rng.random() < 0.18:
                add_ride(dst, home, am + timedelta(hours=4))
            add_ride(dst, home, am + timedelta(hours=9 + rng.randrange(3), minutes=rng.randrange(60)))

        elif archetype == "multi_hop_chain":
            # Home -> Work -> Leisure/Gym -> Home
            if is_work:
                add_ride(home, work, am)
                mid_t = am + timedelta(hours=9, minutes=rng.randrange(40))
                if rng.random() < 0.78:
                    add_ride(work, leisure1, mid_t)
                    add_ride(leisure1, home, mid_t + timedelta(hours=2, minutes=rng.randrange(40)))
                else:
                    add_ride(work, home, mid_t)
            else:
                if rng.random() < 0.65:
                    t_out = cur_date + timedelta(hours=11 + rng.randrange(4), minutes=rng.randrange(60))
                    add_ride(home, leisure2, t_out)
                    add_ride(leisure2, home, t_out + timedelta(hours=4, minutes=rng.randrange(60)))

        elif archetype == "drift_relocator":
            # Regime change mid-stream (at 40% and 75% of target length)
            frac = len(out) / max(1, length)
            if frac < 0.40:
                dst = work if is_work else leisure1
            elif frac < 0.75:
                dst = work2 if is_work else leisure2
            else:
                dst = work3 if is_work else work
            add_ride(home, dst, am)
            add_ride(dst, home, am + timedelta(hours=9 + rng.randrange(3), minutes=rng.randrange(60)))

        elif archetype == "random_explorer":
            # Random gravity-model destination outbound, regular return to home
            dst = _gravity_sample(rng, home, graph, roles["all"], same_line_boost=2.4, prior_power=1.6)
            add_ride(home, dst, am)
            add_ride(dst, home, am + timedelta(hours=4 + rng.randrange(7), minutes=rng.randrange(60)))

        elif archetype == "reverse_schedule":
            # Works weekends/holidays, rests on weekdays
            dst = work if (not is_work) else leisure1
            add_ride(home, dst, am)
            add_ride(dst, home, am + timedelta(hours=9 + rng.randrange(3), minutes=rng.randrange(60)))

        else:
            raise ValueError(f"Unknown archetype: {archetype}")

        day += 1

    return out[:length]


def generate_repo_stress_sequence(seed: int, name: str, graph: Dict[str, object]) -> List[Tuple[int, int, int]]:
    """
    Reproduce the repo's 5 stress scenarios (shift, move, wander, calendar, errands)
    on the 8 real Shanghai endpoints (exact structure as tool/evaluate.dart).
    """
    rng = random.Random(seed)
    n2i = graph["name_to_id"]
    places = [n2i[p] for p in ["莘庄", "龙华", "徐家汇", "张江高科", "人民广场", "龙阳路", "迪士尼", "世纪大道"]]
    rng.shuffle(places)
    out: List[Tuple[int, int, int]] = []
    base_dt = datetime(2026, 1, 5, 0, 0, tzinfo=SH_TZ)
    day = 0
    while len(out) < 124:
        am = base_dt + timedelta(days=day, hours=7 + rng.randrange(2), minutes=rng.randrange(60))
        work = working_day(am)
        if name == "shift":
            target = 1 if (day % 4 < 2) else 2
        elif name == "move":
            target = 1 if day < 40 else (2 if day < 74 else 3)
        elif name == "wander":
            target = 1 + rng.randrange(7)
        elif name == "calendar":
            target = 1 if work else 2
        else:  # errands
            target = (1 + rng.randrange(7)) if rng.random() < 0.18 else (1 if am.isoweekday() <= 5 else 2)

        def ride(f_idx: int, t_idx: int, dt_obj: datetime):
            if len(out) < 124 and rng.random() > 0.18:
                out.append((places[f_idx], places[t_idx], int(dt_obj.timestamp() * 1000)))

        ride(0, target, am)
        if rng.random() < 0.22:
            ride(target, 0, am + timedelta(hours=4))
        ride(target, 0, am + timedelta(hours=9 + rng.randrange(4)))
        day += 1
    return out


def build_split_sequences(
    graph: Dict[str, object],
    seed_start: int,
    n_users: int,
    seq_len: int = 96,
) -> List[Tuple[str, int, List[Tuple[int, int, int]]]]:
    """Generate a balanced multi-archetype dataset split."""
    seqs = []
    for i in range(n_users):
        arch = ARCHETYPES[i % len(ARCHETYPES)]
        seed = seed_start + i
        # Tourists have shorter sequences (12-28 trips) mixed with full sequences for cold-start realism
        actual_len = min(seq_len, 24) if (arch == "tourist" and i % 2 == 0) else seq_len
        seq = generate_persona_sequence(seed, arch, graph, length=actual_len)
        seqs.append((arch, seed, seq))
    return seqs


if __name__ == "__main__":
    from pathlib import Path
    from graph_features import load_metro_graph

    g = load_metro_graph(Path(__file__).resolve().parents[1])
    sample = build_split_sequences(g, 10000, 20, seq_len=64)
    total_trips = sum(len(s[2]) for s in sample)
    unseen = 0
    for _, _, seq in sample:
        seen = set()
        for f, t, _ in seq:
            if t not in seen:
                unseen += 1
            seen.add(f)
            seen.add(t)
    print(f"Generated {len(sample)} sample trajectories, {total_trips} trips, unseen dest ratio={unseen/total_trips:.2%}")
