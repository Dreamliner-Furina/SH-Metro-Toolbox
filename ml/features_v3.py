#!/usr/bin/env python3
"""
Deterministic Shared Feature Extraction for Trip Transformer V3.

MUST stay bit-compatible with Dart `lib/data/engine/trip_transformer_v3.dart`.
Only canonical Shanghai station IDs (0..414, 415=NONE), static line masks, and
Asia/Shanghai UTC+8 timestamps enter this module.
"""

from __future__ import annotations

import math
from typing import Dict, List, Optional, Tuple

import numpy as np

from data_gen import shanghai_clock, working_day

NONE_STATION = 415
QUERY_FEAT_DIM = 20
MEM_FEAT_DIM = 18
REL_BIAS_DIM = 6
MAX_MEM_WINDOW = 32


def extract_example_features(
    past_newest_first: List[Tuple[int, int, int]],
    origin_id: Optional[int],
    now_ms: int,
    line_masks: np.ndarray,
) -> Dict[str, object]:
    """
    Build query, memory, relative-bias, and station-index arrays for one prediction step.

    past_newest_first: [(from_id, to_id, time_ms), ...] newest first, strictly time_ms < now_ms
    origin_id: None => predict origin station; int in [0, 414] => predict destination station
    """
    current = shanghai_clock(now_ms)
    minute = current.hour * 60 + current.minute
    start = origin_id is None
    cur_wd5 = current.isoweekday() <= 5
    cur_work = working_day(current)
    holiday_override = 1.0 if (cur_work != cur_wd5) else 0.0

    last_trip = past_newest_first[0] if past_newest_first else None
    prev_trip = past_newest_first[1] if len(past_newest_first) > 1 else None
    prev2_trip = past_newest_first[2] if len(past_newest_first) > 2 else None

    q_origin_idx = NONE_STATION if origin_id is None else int(origin_id)
    q_last_to_idx = NONE_STATION if last_trip is None else int(last_trip[1])
    q_last_from_idx = NONE_STATION if last_trip is None else int(last_trip[0])

    anchor_sta = origin_id if origin_id is not None else (last_trip[1] if last_trip is not None else None)
    anchor_mask = int(line_masks[anchor_sta]) if (anchor_sta is not None and 0 <= anchor_sta < len(line_masks)) else 0
    is_transfer_hub = 1.0 if (anchor_mask & (anchor_mask - 1)) != 0 else 0.0

    last_time = current if last_trip is None else shanghai_clock(last_trip[2])
    angle_last = (minute - last_time.hour * 60 - last_time.minute) * math.pi / 720.0
    dt_last_exp = 0.0 if last_trip is None else math.exp(-max(0.0, (now_ms - last_trip[2]) / 36000000.0))

    n_hist = len(past_newest_first)
    q_feat = np.array([
        1.0,
        1.0 if start else -1.0,
        math.sin(minute * math.pi / 720.0),
        math.cos(minute * math.pi / 720.0),
        math.sin(minute * math.pi / 360.0),
        math.cos(minute * math.pi / 360.0),
        math.sin(current.isoweekday() * 2.0 * math.pi / 7.0),
        math.cos(current.isoweekday() * 2.0 * math.pi / 7.0),
        1.0 if cur_wd5 else -1.0,
        1.0 if cur_work else -1.0,
        holiday_override,
        math.log1p(n_hist) / 4.6,
        1.0 if (last_trip is not None and origin_id == last_trip[1]) else 0.0,
        1.0 if (origin_id is not None and last_trip is not None and origin_id == last_trip[0]) else 0.0,
        dt_last_exp,
        math.sin(angle_last),
        math.cos(angle_last),
        1.0 if (last_trip is not None and working_day(last_time) == cur_work) else 0.0,
        is_transfer_hub,
        1.0 if (prev_trip is not None and last_trip is not None and prev_trip[0] == last_trip[1]) else 0.0,
    ], dtype=np.float32)

    mem_feats = []
    mem_label_ids = []
    mem_other_ids = []
    rel_feats = []

    for i, r in enumerate(past_newest_first[:MAX_MEM_WINDOW]):
        frm, to, t_ms = r
        if t_ms >= now_ms:
            continue
        direct = (not start) and (frm == origin_id)
        reverse = (not start) and (to == origin_id)
        label = frm if (start or reverse) else to
        other = to if (start or reverse) else frm
        if (not start) and label == origin_id:
            continue

        dt = shanghai_clock(t_ms)
        angle = (minute - dt.hour * 60 - dt.minute) * math.pi / 720.0
        age_days = max(0.0, (now_ms - t_ms) / 86400000.0)
        diff_min = abs((current.hour - dt.hour) * 60 + current.minute - dt.minute)
        circ_min = min(diff_min, 1440 - diff_min)
        clock_sim = math.exp(-circ_min / 80.0)
        r_wd5 = dt.isoweekday() <= 5
        r_work = working_day(dt)

        prev = past_newest_first[i + 1] if i + 1 < n_hist else None
        prev2 = past_newest_first[i + 2] if i + 2 < n_hist else None
        prev_exact = 1.0 if (prev is not None and last_trip is not None and prev[0] == last_trip[0] and prev[1] == last_trip[1]) else 0.0
        prev2_exact = 1.0 if (prev2 is not None and prev_trip is not None and prev2[0] == prev_trip[0] and prev2[1] == prev_trip[1]) else 0.0
        same_line = 1.0 if ((int(line_masks[label]) & anchor_mask) != 0) else 0.0
        label_matches_last = 1.0 if (last_trip is not None and ((start and label == last_trip[1]) or ((not start) and label == last_trip[0]))) else 0.0

        mem_feats.append([
            1.0,
            1.0 if start else -1.0,
            math.sin(angle),
            math.cos(angle),
            1.0 if current.isoweekday() == dt.isoweekday() else 0.0,
            1.0 if (cur_wd5 == r_wd5) else -1.0,
            1.0 if (cur_work == r_work) else -1.0,
            math.exp(-age_days / 3.0),
            math.exp(-age_days / 21.0),
            clock_sim,
            1.0 if direct else 0.0,
            1.0 if reverse else 0.0,
            same_line,
            1.0 if i == 0 else 0.0,
            1.0 / (1.0 + i),
            label_matches_last,
            prev_exact,
            prev2_exact,
        ])
        rel_feats.append([
            math.log1p(age_days),
            circ_min / 720.0,
            math.log1p(i),
            1.0 if (cur_work == r_work) else -1.0,
            prev_exact,
            1.0 if direct else (0.5 if reverse else 0.0),
        ])
        mem_label_ids.append(int(label))
        mem_other_ids.append(int(other))

    n_mem = len(mem_label_ids)
    same_line_all = np.zeros(len(line_masks), dtype=np.float32)
    if anchor_mask != 0:
        same_line_all = ((line_masks & anchor_mask) != 0).astype(np.float32)

    return {
        "q_feat": q_feat,
        "q_origin_id": q_origin_idx,
        "q_last_to_id": q_last_to_idx,
        "q_last_from_id": q_last_from_idx,
        "mem_feat": np.array(mem_feats, dtype=np.float32) if n_mem > 0 else np.zeros((0, MEM_FEAT_DIM), dtype=np.float32),
        "mem_label_ids": np.array(mem_label_ids, dtype=np.int64),
        "mem_other_ids": np.array(mem_other_ids, dtype=np.int64),
        "rel_feat": np.array(rel_feats, dtype=np.float32) if n_mem > 0 else np.zeros((0, REL_BIAS_DIM), dtype=np.float32),
        "same_line_all": same_line_all,
        "origin_mask_id": -1 if origin_id is None else int(origin_id),
    }
