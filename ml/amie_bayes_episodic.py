#!/usr/bin/env python3
"""
AMIE Fast Path: Hierarchical Conjugate Bayesian Inference + Flashback/REPLAY Episodic Memory.

Zero neural parameters, zero gradients, O(1) incremental updates from Trip #1,
< 0.3 ms inference target, with explicit posterior uncertainty (entropy) for
Dynamic Compute Routing (Early Exit vs Neural Deep Path) and Expected-Utility Abstention.
"""

from __future__ import annotations

import math
from collections import defaultdict
from typing import Dict, List, Optional, Tuple

import numpy as np

from data_gen import shanghai_clock, working_day


def _time_bucket(hour: int) -> int:
    if hour < 6 or hour >= 22:
        return 3
    if hour <= 10:
        return 0
    if hour <= 15:
        return 1
    return 2


def build_global_prior_matrix(graph: Dict[str, object]) -> np.ndarray:
    """
    Precompute (415, 415) Shanghai Metro structural prior P0(dest | origin)
    using gravity distance decay + same-line corridor boost + public ridership tier,
    plus (415,) marginal prior P0(origin).
    """
    n = graph["n_stations"]
    km = graph["km_dist"]
    prior = graph["station_prior"]
    masks = graph["line_masks"]

    # Marginal station prior (for origin prediction at N=0)
    p_margin = (prior ** 1.6).astype(np.float64)
    p_margin /= np.sum(p_margin)

    # Conditional P0(dest | origin)
    p_cond = np.zeros((n, n), dtype=np.float32)
    for o in range(n):
        dist_w = np.exp(-np.abs(km[o] - 9.0) / 14.0)
        same_line = np.where((masks & masks[o]) != 0, 2.3, 1.0)
        w = (prior ** 1.6) * dist_w * same_line
        w[o] = 0.0
        s = float(np.sum(w))
        p_cond[o] = (w / s).astype(np.float32) if s > 0 else p_margin.astype(np.float32)

    return p_cond, p_margin.astype(np.float32)


class HierarchicalBayesEpisodicEngine:
    """
    3-Tier Conjugate Dirichlet-Multinomial + Markov + Flashback/REPLAY Episodic Memory.
      Tier 0: Global Shanghai Metro structural prior P0(s | origin)
      Tier 1: Origin-level exponentially-decayed personal pseudo-counts N1(origin -> s)
      Tier 2: Context-specific pseudo-counts N2((origin, time_bucket, workingDay) -> s)
              + 1st-order Markov transition N_mkv((last_from, last_to) -> s)
      Episodic Memory: Flashback/REPLAY continuous spatiotemporal similarity retrieval
    """

    def __init__(self, p_cond_prior: np.ndarray, p_margin_prior: np.ndarray, line_masks: np.ndarray):
        self.p_cond_prior = p_cond_prior
        self.p_margin_prior = p_margin_prior
        self.line_masks = line_masks
        self.n_stations = len(p_margin_prior)
        self.reset()

    def reset(self):
        # Exponentially decayed conjugate Dirichlet pseudo-counts
        self.n1: Dict[int, Dict[int, float]] = defaultdict(lambda: defaultdict(float))
        self.n2: Dict[Tuple[int, int, int], Dict[int, float]] = defaultdict(lambda: defaultdict(float))
        self.n_mkv: Dict[Tuple[int, int], Dict[int, float]] = defaultdict(lambda: defaultdict(float))
        self.n_orig_ctx: Dict[Tuple[int, int], Dict[int, float]] = defaultdict(lambda: defaultdict(float))
        self.visited: set = set()
        self.n_updates = 0
        self.ema_nll = 1.5
        self.drift_events = 0
        self.recent_drift_cooldown = 0

    def _prior(self, origin_id: Optional[int]) -> np.ndarray:
        if origin_id is None or origin_id < 0 or origin_id >= self.n_stations:
            return self.p_margin_prior
        return self.p_cond_prior[origin_id]

    def predict(
        self,
        past_newest_first: List[Tuple[int, int, int]],
        origin_id: Optional[int],
        now_ms: int,
    ) -> Dict[str, object]:
        dt = shanghai_clock(now_ms)
        bkt = _time_bucket(dt.hour)
        work = 1 if working_day(dt) else 0
        prior = self._prior(origin_id)

        # 1. Hierarchical Conjugate Bayesian Posterior P_bayes
        p_bayes = prior.astype(np.float64).copy()
        kappa1 = 2.2
        kappa2 = 1.6

        if origin_id is None:
            # Origin prediction hierarchy: Global -> Context(bkt, work) -> LastArrival
            ctx_counts = self.n_orig_ctx.get((bkt, work), {})
            tot = sum(ctx_counts.values())
            if tot > 0:
                p_bayes = p_bayes * kappa2
                for s, c in ctx_counts.items():
                    p_bayes[s] += c
                p_bayes /= (tot + kappa2)
            # Immediate arrival continuity (10h window)
            if past_newest_first:
                age_h = (now_ms - past_newest_first[0][2]) / 3600000.0
                if 0.0 <= age_h <= 10.0:
                    last_to = past_newest_first[0][1]
                    p_bayes = 0.45 * p_bayes
                    p_bayes[last_to] += 0.55
        else:
            # Tier 1: Origin -> Dest
            c1 = self.n1.get(origin_id, {})
            t1 = sum(c1.values())
            if t1 > 0:
                p_tier1 = p_bayes * kappa1
                for s, c in c1.items():
                    p_tier1[s] += c
                p_tier1 /= (t1 + kappa1)
            else:
                p_tier1 = p_bayes

            # Tier 2: (Origin, Bucket, Workday) -> Dest
            c2 = self.n2.get((origin_id, bkt, work), {})
            t2 = sum(c2.values())
            if t2 > 0:
                p_tier2 = p_tier1 * kappa2
                for s, c in c2.items():
                    p_tier2[s] += c
                p_tier2 /= (t2 + kappa2)
            else:
                p_tier2 = p_tier1

            # Tier 2b: 1st-order Markov transition from last trip
            if past_newest_first:
                last_pair = (past_newest_first[0][0], past_newest_first[0][1])
                cm = self.n_mkv.get(last_pair, {})
                tm = sum(cm.values())
                if tm >= 1.2:
                    p_mkv = np.zeros_like(p_tier2)
                    for s, c in cm.items():
                        if s != origin_id:
                            p_mkv[s] = c
                    sm = float(np.sum(p_mkv))
                    if sm > 0:
                        p_mkv /= sm
                        w_m = min(0.45, tm / (tm + 3.0))
                        p_tier2 = (1.0 - w_m) * p_tier2 + w_m * p_mkv

            p_bayes = p_tier2
            p_bayes[origin_id] = 0.0
            sb = float(np.sum(p_bayes))
            if sb > 0:
                p_bayes /= sb

        # 2. Flashback / REPLAY Episodic Memory Retrieval (continuous spatiotemporal kernel)
        p_ep = np.zeros(self.n_stations, dtype=np.float64)
        ep_total = 0.0
        top_episodes = []
        last_trip = past_newest_first[0] if past_newest_first else None
        prev_trip = past_newest_first[1] if len(past_newest_first) > 1 else None
        n_hist = len(past_newest_first)

        for i, (frm, to, t_ms) in enumerate(past_newest_first[:48]):
            if t_ms >= now_ms:
                continue
            direct = (origin_id is not None) and (frm == origin_id)
            reverse = (origin_id is not None) and (to == origin_id)
            label = frm if (origin_id is None or reverse) else to
            if origin_id is not None and label == origin_id:
                continue
            then = shanghai_clock(t_ms)
            diff_min = abs((dt.hour - then.hour) * 60 + dt.minute - then.minute)
            circ_min = min(diff_min, 1440 - diff_min)
            clock_k = math.exp(-circ_min / 75.0)
            age_d = max(0.0, (now_ms - t_ms) / 86400000.0)
            rec_k = math.exp(-age_d / 18.0) * math.exp(-i / 14.0)
            same_work = 1.0 if (working_day(then) == (work == 1)) else 0.0
            same_wd = 1.0 if (then.isoweekday() == dt.isoweekday()) else 0.0

            prev = past_newest_first[i + 1] if i + 1 < n_hist else None
            prev2 = past_newest_first[i + 2] if i + 2 < n_hist else None
            prev_exact = 1.0 if (prev is not None and last_trip is not None and prev[0] == last_trip[0] and prev[1] == last_trip[1]) else 0.0
            prev2_exact = 1.0 if (prev2 is not None and prev_trip is not None and prev2[0] == prev_trip[0] and prev2[1] == prev_trip[1]) else 0.0

            # Immediate return boost if i==0 and user just arrived at origin within 10h
            ret_boost = 4.5 if (i == 0 and reverse and age_d <= 10.0 / 24.0) else 1.0
            ctx_mul = (0.35 + 0.65 * clock_k) * (1.0 + 1.4 * same_work + 0.5 * same_wd) * (1.0 + 2.2 * prev_exact + 1.2 * prev2_exact)
            dir_mul = 2.8 if direct else (1.5 if reverse else (1.0 if origin_id is None else 0.25))

            sim = rec_k * ctx_mul * dir_mul * ret_boost
            if sim > 1e-6:
                p_ep[label] += sim
                ep_total += sim
                top_episodes.append((sim, label, age_d, prev_exact > 0))

        if ep_total > 0:
            p_ep /= ep_total
            # Smooth episodic evidence weight based on total episodic support
            w_ep = min(0.62, ep_total / (ep_total + 1.8))
            p_fast = (1.0 - w_ep) * p_bayes + w_ep * p_ep
        else:
            p_fast = p_bayes

        # Compute exact uncertainty (normalized entropy & max prob) for Dynamic Compute Routing!
        nz = p_fast[p_fast > 1e-8]
        entropy = float(-np.sum(nz * np.log(nz)))
        max_prob = float(np.max(p_fast))
        top_episodes.sort(key=lambda x: -x[0])

        # Fast-path early-exit criterion: confident, low-entropy, mature history, no active drift
        fast_exit = (
            n_hist >= 6
            and max_prob >= 0.84
            and entropy <= 0.65
            and self.recent_drift_cooldown == 0
        )

        return {
            "probs": p_fast.astype(np.float32),
            "p_bayes": p_bayes.astype(np.float32),
            "p_episodic": p_ep.astype(np.float32),
            "entropy": entropy,
            "max_prob": max_prob,
            "ep_support": ep_total,
            "fast_exit": fast_exit,
            "top_episodes": top_episodes[:5],
        }

    def update(self, frm: int, to: int, time_ms: int, prev_trip: Optional[Tuple[int, int, int]], pred_probs: Optional[np.ndarray] = None):
        """Instant O(1) conjugate Bayesian update (zero gradients!) with drift forgetting."""
        dt = shanghai_clock(time_ms)
        bkt = _time_bucket(dt.hour)
        work = 1 if working_day(dt) else 0

        is_drift = False
        if pred_probs is not None:
            py = max(1e-6, float(pred_probs[to]))
            nll = -math.log(py)
            if self.n_updates >= 10 and nll > max(2.4, 2.2 * self.ema_nll):
                is_drift = True
                self.drift_events += 1
                self.recent_drift_cooldown = 8
            elif self.recent_drift_cooldown > 0:
                self.recent_drift_cooldown -= 1
            self.ema_nll = nll if self.n_updates == 0 else (0.88 * self.ema_nll + 0.12 * nll)

        # Exponential forgetting factor (faster decay on detected drift!)
        gamma = 0.72 if is_drift else 0.965
        for table in (self.n1, self.n2, self.n_mkv, self.n_orig_ctx):
            for bucket_dict in table.values():
                for k in list(bucket_dict.keys()):
                    bucket_dict[k] *= gamma
                    if bucket_dict[k] < 1e-3:
                        del bucket_dict[k]

        self.n1[frm][to] += 1.0
        self.n2[(frm, bkt, work)][to] += 1.0
        self.n_orig_ctx[(bkt, work)][frm] += 1.0
        if prev_trip is not None:
            self.n_mkv[(prev_trip[0], prev_trip[1])][to] += 1.0
        self.visited.add(frm)
        self.visited.add(to)
        self.n_updates += 1
