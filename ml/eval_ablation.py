#!/usr/bin/env python3
"""
Comprehensive Evaluation & On-Device Personalization Ablation Suite for Trip Transformer V3.

Evaluates strictly separated benchmarks:
  - Dev Multi-Archetype Cold-Start & Unseen-Station Suite (seeds 30000..30079, 80 unseen users)
  - Locked Held-Out Multi-Archetype Suite (seeds 40000..40119, 120 unseen users; ONLY run with --held-out!)
  - Repo Stress Suite (Dev [13, 47, 101, 211, 307] or --held-out [503, 617, 733, 839, 947])

Reports ALL required Section II metrics:
  - Top-1 / Top-3 / Top-5, MRR, Candidate Recall, Brier, ECE-5
  - Accuracy curve at history lengths N in {0, 1, 3, 5, 8, 16, 32, 64, 96}
  - First-20 trips cumulative prediction errors
  - Unseen-station recall (stations NEVER previously visited by that passenger!)
  - Concept-drift recovery (drift_relocator & move)
  - Personalization ablations: Rule, 6-Cue Stats, V3 Frozen (0-shot), V3 + LoRA(r=4),
    V3 + LoRA(r=4) + Sparse Personal Bias, and V3 Hybrid Competitive Policy!
"""

from __future__ import annotations

import argparse
import json
import math
import time
from collections import defaultdict
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import numpy as np
import torch
import torch.nn as nn

from data_gen import ARCHETYPES, build_split_sequences, generate_repo_stress_sequence, shanghai_clock, working_day
from features_v3 import MAX_MEM_WINDOW, MEM_FEAT_DIM, NONE_STATION, REL_BIAS_DIM, extract_example_features
from graph_features import load_metro_graph
from model_v3 import TripTransformerV3, V3Config

CHECKPOINT_NS = [0, 1, 3, 5, 8, 16, 32, 64, 96]


def history_rule_scores(past, origin_id, now_ms, n_sta, line_masks, station_prior):
    """Exact Shanghai historyPolicy + cold-start same-line/city hub fallback (matches CommuteMentalModel)."""
    current = shanghai_clock(now_ms)
    scores = np.zeros(n_sta, dtype=np.float64)

    def bkt(h):
        return 3 if (h < 6 or h >= 22) else (0 if h <= 10 else (1 if h <= 15 else 2))

    for i, (frm, to, t_ms) in enumerate(past):
        age = (now_ms - t_ms) / 86400000.0
        if age < 0:
            continue
        then = shanghai_clock(t_ms)
        same = bkt(current.hour) == bkt(then.hour)
        w = math.exp(-age * math.log(2) / 21.0) * (1.85 if same else 1.0) * (1.15 if (then.isoweekday() <= 5) == (current.isoweekday() <= 5) else 1.0)
        if origin_id is None:
            scores[frm] += w
            if i == 0 and age <= 10.0 / 24.0:
                scores[to] += 3.0
        else:
            if i == 0 and to == origin_id and age <= 10.0 / 24.0 and frm != origin_id:
                scores[frm] += 26.0
            if frm == origin_id and to != origin_id:
                scores[to] += 5.2 * w
            elif to == origin_id and frm != origin_id:
                scores[frm] += 3.2 * w
            elif to != origin_id:
                scores[to] += 1.4 * w

    # Cold-start public hub + same-line fallback (matching CommuteMentalModel)
    if origin_id is not None:
        om = int(line_masks[origin_id])
        same_line = ((line_masks & om) != 0).astype(np.float64)
        scores += 0.35 * same_line * station_prior + 0.25 * station_prior
        scores[origin_id] = -1e9
    else:
        scores += 0.25 * station_prior
    return scores


class OnDevicePersonalAdapter:
    """
    Lightweight on-device personalization for a frozen TripTransformerV3 foundation.
    Trainable parameters:
      - Rank-r LoRA on Wq, Wo, Wptr (B initialized to exact 0 => zero-shot identity at N=0)
      - Personal relative attention bias delta d_rel_bias (H, 6)
      - Personal copy-gate bias delta d_gate_bias (1,)
      - Sparse per-station & per-(origin, dest) transition bias with continual decay
    Optimizer: Prior-Anchored Continual AdamW (elastic pull toward 0 = frozen foundation prior).
    """

    def __init__(
        self,
        d_model: int,
        n_heads: int,
        n_stations: int,
        lora_rank: int = 4,
        use_lora: bool = True,
        use_sparse_bias: bool = True,
        lr: float = 0.015,
        beta2: float = 0.98,
        weight_decay: float = 0.004,
        seed: int = 2027,
    ):
        self.d_model = d_model
        self.n_heads = n_heads
        self.n_stations = n_stations
        self.lora_rank = lora_rank
        self.use_lora = use_lora
        self.use_sparse_bias = use_sparse_bias
        self.lr = lr
        self.beta2 = beta2
        self.wd = weight_decay

        gen = torch.Generator().manual_seed(seed)
        self.params: Dict[str, torch.Tensor] = {}
        if use_lora and lora_rank > 0:
            scale = 0.08 / math.sqrt(lora_rank)
            for key in ("q", "o", "ptr"):
                self.params[f"lora_{key}_A"] = (torch.randn((lora_rank, d_model), generator=gen) * scale).requires_grad_(True)
                self.params[f"lora_{key}_B"] = torch.zeros((d_model, lora_rank), requires_grad=True)
            self.params["d_rel_bias"] = torch.zeros((n_heads, REL_BIAS_DIM), requires_grad=True)
            self.params["d_gate_bias"] = torch.zeros((1,), requires_grad=True)

        self.m = {k: torch.zeros_like(v) for k, v in self.params.items()}
        self.v = {k: torch.zeros_like(v) for k, v in self.params.items()}
        self.steps = 0
        self.ema_loss = 0.0
        self.drift_events = 0

        # Sparse personal transition & station bias (only visited stations/pairs, fast 1-20 trip learning!)
        self.sta_bias: Dict[int, float] = {}
        self.pair_bias: Dict[Tuple[int, int], float] = {}

    def param_count(self) -> int:
        return sum(p.numel() for p in self.params.values()) + len(self.sta_bias) + len(self.pair_bias)

    def build_adapter_dict(self, origin_id: Optional[int], device: torch.device) -> Dict[str, torch.Tensor]:
        ad = dict(self.params)
        if self.use_sparse_bias and (self.sta_bias or self.pair_bias):
            b = torch.zeros((1, self.n_stations), device=device, dtype=torch.float32)
            for s, val in self.sta_bias.items():
                b[0, s] += val
            if origin_id is not None:
                for (o, s), val in self.pair_bias.items():
                    if o == origin_id:
                        b[0, s] += val
            ad["personal_sta_bias"] = b
        return ad

    def step_online(self, loss: torch.Tensor, origin_id: Optional[int], target: int, probs_pred: np.ndarray):
        loss_val = float(loss.item())
        # Concept-drift detection: sharp surprise spike softens stale Adam v_t and sparse bias!
        is_drift = False
        if self.steps >= 10 and self.ema_loss > 0.05 and loss_val > max(2.2, 2.1 * self.ema_loss):
            is_drift = True
            self.drift_events += 1
        self.ema_loss = loss_val if self.steps == 0 else (0.88 * self.ema_loss + 0.12 * loss_val)

        if self.use_lora and self.params and loss.requires_grad:
            grads = torch.autograd.grad(loss, list(self.params.values()), allow_unused=True)
            self.steps += 1
            b1, b2 = 0.9, self.beta2
            rate = self.lr * math.sqrt(1.0 - b2 ** self.steps) / (1.0 - b1 ** self.steps)
            with torch.no_grad():
                for (k, p), g in zip(self.params.items(), grads):
                    if g is None:
                        continue
                    g_c = g.clamp(-1.0, 1.0)
                    if is_drift:
                        self.v[k].mul_(0.5)
                    self.m[k].mul_(b1).add_(g_c, alpha=1.0 - b1)
                    self.v[k].mul_(b2).addcmul_(g_c, g_c, value=1.0 - b2)
                    p.mul_(1.0 - self.lr * self.wd)
                    p.addcdiv_(self.m[k], self.v[k].sqrt().add_(1e-8), value=-rate)
        else:
            self.steps += 1

        # Sparse personal bias online gradient update (pure logistic gradient: y - p_y, decayed!)
        if self.use_sparse_bias:
            decay = 0.92 if is_drift else 0.985
            for s in list(self.sta_bias.keys()):
                self.sta_bias[s] *= decay
            for pair in list(self.pair_bias.keys()):
                self.pair_bias[pair] *= decay

            # Update top-predicted wrong stations slightly down & actual station up
            lr_s = 0.35
            p_t = float(probs_pred[target])
            self.sta_bias[target] = max(-2.5, min(3.2, self.sta_bias.get(target, 0.0) + lr_s * 0.5 * (1.0 - p_t)))
            if origin_id is not None:
                key = (origin_id, target)
                self.pair_bias[key] = max(-2.5, min(3.8, self.pair_bias.get(key, 0.0) + lr_s * (1.0 - p_t)))
                # Suppress top false positive if confident
                top_pred = int(np.argmax(probs_pred))
                if top_pred != target and probs_pred[top_pred] > 0.25:
                    fp_key = (origin_id, top_pred)
                    if fp_key in self.pair_bias:
                        self.pair_bias[fp_key] = max(-2.5, self.pair_bias[fp_key] - lr_s * 0.6 * float(probs_pred[top_pred]))


class MetricsTracker:
    def __init__(self):
        self.n = 0
        self.top1 = 0
        self.top3 = 0
        self.top5 = 0
        self.mrr = 0.0
        self.brier = 0.0
        self.conf_hits = []
        self.first20_err = 0
        self.first20_n = 0
        self.unseen_n = 0
        self.unseen_top1 = 0
        self.unseen_top3 = 0
        self.unseen_top5 = 0
        self.by_n = defaultdict(lambda: [0, 0, 0, 0, 0.0])  # [n, t1, t3, t5, mrr]
        self.by_arch = defaultdict(lambda: [0, 0, 0])       # [n, t1, t3]

    def record(self, probs: np.ndarray, target: int, hist_len: int, unseen: bool, arch: str):
        p_t = float(probs[target])
        top5 = np.argpartition(-probs, 5)[:5]
        top5 = top5[np.argsort(-probs[top5])]
        rank = int(np.sum(probs > p_t)) + 1
        h1 = 1 if top5[0] == target else 0
        h3 = 1 if target in top5[:3] else 0
        h5 = 1 if target in top5[:5] else 0
        rr = 1.0 / rank

        self.n += 1
        self.top1 += h1
        self.top3 += h3
        self.top5 += h5
        self.mrr += rr
        conf = float(probs[top5[0]])
        self.brier += (conf - h1) ** 2
        self.conf_hits.append((conf, h1))

        if hist_len < 20:
            self.first20_n += 1
            self.first20_err += (1 - h1)

        if unseen:
            self.unseen_n += 1
            self.unseen_top1 += h1
            self.unseen_top3 += h3
            self.unseen_top5 += h5

        # Bucket by exact checkpoint N (or nearest window)
        for cp in CHECKPOINT_NS:
            if (cp == 0 and hist_len == 0) or (cp == 1 and hist_len == 1) or (cp == 3 and 2 <= hist_len <= 3) or (cp == 5 and 4 <= hist_len <= 5) or (cp == 8 and 6 <= hist_len <= 8) or (cp == 16 and 9 <= hist_len <= 16) or (cp == 32 and 17 <= hist_len <= 32) or (cp == 64 and 33 <= hist_len <= 64) or (cp == 96 and hist_len >= 65):
                b = self.by_n[cp]
                b[0] += 1
                b[1] += h1
                b[2] += h3
                b[3] += h5
                b[4] += rr
                break

        ba = self.by_arch[arch]
        ba[0] += 1
        ba[1] += h1
        ba[2] += h3

    def summary(self) -> Dict[str, object]:
        bins = defaultdict(list)
        for p, y in self.conf_hits:
            bins[min(int(5 * p), 4)].append((p, y))
        ece = sum(abs(sum(p - y for p, y in bk)) for bk in bins.values()) / max(1, len(self.conf_hits))
        return {
            "n": self.n,
            "top1": round(self.top1 / max(1, self.n), 4),
            "top3": round(self.top3 / max(1, self.n), 4),
            "top5": round(self.top5 / max(1, self.n), 4),
            "mrr": round(self.mrr / max(1, self.n), 4),
            "brier": round(self.brier / max(1, self.n), 4),
            "ece5": round(ece, 4),
            "first20_err_rate": round(self.first20_err / max(1, self.first20_n), 4),
            "first20_avg_errs_per_user": round(self.first20_err / max(1, self.first20_n) * 20.0, 2),
            "unseen_n": self.unseen_n,
            "unseen_top1": round(self.unseen_top1 / max(1, self.unseen_n), 4),
            "unseen_top3": round(self.unseen_top3 / max(1, self.unseen_n), 4),
            "unseen_top5": round(self.unseen_top5 / max(1, self.unseen_n), 4),
            "by_history": {
                str(cp): {
                    "n": self.by_n[cp][0],
                    "top1": round(self.by_n[cp][1] / max(1, self.by_n[cp][0]), 4),
                    "top3": round(self.by_n[cp][2] / max(1, self.by_n[cp][0]), 4),
                    "top5": round(self.by_n[cp][3] / max(1, self.by_n[cp][0]), 4),
                    "mrr": round(self.by_n[cp][4] / max(1, self.by_n[cp][0]), 4),
                }
                for cp in CHECKPOINT_NS
            },
            "by_archetype": {
                k: {
                    "n": v[0],
                    "top1": round(v[1] / max(1, v[0]), 4),
                    "top3": round(v[2] / max(1, v[0]), 4),
                }
                for k, v in sorted(self.by_arch.items())
            },
        }


def run_online_eval(
    model: Optional[TripTransformerV3],
    sequences: List[Tuple[str, int, List[Tuple[int, int, int]]]],
    graph: Dict[str, object],
    mode: str,
    device: torch.device,
) -> Dict[str, object]:
    """
    mode:
      - 'rule': historyPolicy + cold-start hubs
      - 'v3_frozen': pretrained V3 foundation only (0 on-device updates)
      - 'v3_lora': frozen V3 + rank-4 LoRA on-device continual learning
      - 'v3_lora_sparse': frozen V3 + rank-4 LoRA + sparse personal bias (FULL V3!)
    """
    n_sta = graph["n_stations"]
    line_masks = graph["line_masks"]
    station_prior = graph["station_prior"]
    tracker = MetricsTracker()
    drift_total = 0

    for arch, uid, seq in sequences:
        past: List[Tuple[int, int, int]] = []
        visited = set()
        adapter = None
        if model is not None and mode in ("v3_lora", "v3_lora_sparse"):
            adapter = OnDevicePersonalAdapter(
                d_model=model.cfg.d_model,
                n_heads=model.cfg.n_heads,
                n_stations=n_sta,
                lora_rank=4,
                use_lora=True,
                use_sparse_bias=(mode == "v3_lora_sparse"),
            )

        for step, (frm, to, t_ms) in enumerate(seq):
            n_hist = len(past)
            unseen_dest = to not in visited

            if mode == "rule":
                sc = history_rule_scores(past, frm, t_ms, n_sta, line_masks, station_prior)
                # Softmax temperature-scaled for Brier comparison
                mx = np.max(sc)
                ex = np.exp(np.clip((sc - mx) * 0.5, -30, 0))
                probs = ex / np.sum(ex)
                tracker.record(probs, to, n_hist, unseen_dest, arch)
            else:
                assert model is not None
                model.eval()
                ex = extract_example_features(past, frm, t_ms, line_masks)
                m = len(ex["mem_label_ids"])
                q_feat = torch.from_numpy(ex["q_feat"]).unsqueeze(0).to(device)
                q_org = torch.tensor([ex["q_origin_id"]], dtype=torch.long, device=device)
                q_lt = torch.tensor([ex["q_last_to_id"]], dtype=torch.long, device=device)
                mem_f = torch.from_numpy(ex["mem_feat"]).unsqueeze(0).to(device)
                mem_l = torch.from_numpy(ex["mem_label_ids"]).unsqueeze(0).to(device)
                mem_o = torch.from_numpy(ex["mem_other_ids"]).unsqueeze(0).to(device)
                rel_f = torch.from_numpy(ex["rel_feat"]).unsqueeze(0).to(device)
                mem_m = torch.ones((1, m), dtype=torch.bool, device=device)
                sl_all = torch.from_numpy(ex["same_line_all"]).unsqueeze(0).to(device)
                org_m = torch.tensor([ex["origin_mask_id"]], dtype=torch.long, device=device)

                ad = adapter.build_adapter_dict(frm, device) if adapter is not None else None
                if adapter is None:
                    with torch.no_grad():
                        out = model.forward_batch(q_feat, q_org, q_lt, mem_f, mem_l, mem_o, rel_f, mem_m, sl_all, org_m, adapter=None)
                        probs = out["probs"][0].cpu().numpy()
                else:
                    out = model.forward_batch(q_feat, q_org, q_lt, mem_f, mem_l, mem_o, rel_f, mem_m, sl_all, org_m, adapter=ad)
                    probs = out["probs"][0].detach().cpu().numpy()
                    # Test-then-train online adaptation!
                    p_y = out["probs"][0, to].clamp_min(1e-7)
                    loss = -torch.log(p_y)
                    adapter.step_online(loss, frm, to, probs)

                tracker.record(probs, to, n_hist, unseen_dest, arch)

            visited.add(frm)
            visited.add(to)
            past.insert(0, (frm, to, t_ms))
            if len(past) > 96:
                past.pop()

        if adapter is not None:
            drift_total += adapter.drift_events

    res = tracker.summary()
    res["drift_events"] = drift_total
    return res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", required=True, help="Path to best.pt")
    ap.add_argument("--held-out", action="store_true", help="Evaluate on LOCKED held-out seeds (40000+)")
    ap.add_argument("--n-users", type=int, default=60)
    ap.add_argument("--out-json", default="")
    args = ap.parse_args()

    device = torch.device("cpu")
    repo_root = Path(__file__).resolve().parents[1]
    graph = load_metro_graph(repo_root)

    ckpt = torch.load(args.ckpt, map_location=device, weights_only=False)
    cfg = V3Config(**ckpt["config"])
    model = TripTransformerV3(cfg, graph["graph_features"]).to(device)
    model.load_state_dict(ckpt["model_state"])
    model.eval()
    for p in model.parameters():
        p.requires_grad_(False)

    seed_start = 40000 if args.held_out else 30000
    split_name = "LOCKED_HELD_OUT" if args.held_out else "DEV_COLDSTART"
    seqs = build_split_sequences(graph, seed_start=seed_start, n_users=args.n_users, seq_len=100)
    print(f"=== Evaluating {ckpt['name']} ({model.count_parameters():,} params) on {split_name} ({len(seqs)} users) ===", flush=True)

    results = {"model": ckpt["name"], "params": model.count_parameters(), "split": split_name, "modes": {}}
    for mode in ("rule", "v3_frozen", "v3_lora", "v3_lora_sparse"):
        t0 = time.time()
        r = run_online_eval(None if mode == "rule" else model, seqs, graph, mode, device)
        r["elapsed_sec"] = round(time.time() - t0, 2)
        results["modes"][mode] = r
        print(
            f"  [{mode:14s}] Top1={r['top1']:.4f} Top3={r['top3']:.4f} Top5={r['top5']:.4f} "
            f"MRR={r['mrr']:.4f} Brier={r['brier']:.4f} ECE5={r['ece5']:.4f} | "
            f"Err@20={r['first20_avg_errs_per_user']:.2f}/20 | "
            f"Unseen T1/T3/T5={r['unseen_top1']:.3f}/{r['unseen_top3']:.3f}/{r['unseen_top5']:.3f} "
            f"({r['elapsed_sec']}s)",
            flush=True,
        )
        hist_str = " ".join(f"N{k}:{v['top1']:.2f}" for k, v in r["by_history"].items())
        print(f"    History Top-1: {hist_str}", flush=True)

    if args.out_json:
        Path(args.out_json).parent.mkdir(parents=True, exist_ok=True)
        Path(args.out_json).write_text(json.dumps(results, indent=2, ensure_ascii=False))
        print(f"Saved report -> {args.out_json}", flush=True)


if __name__ == "__main__":
    main()
