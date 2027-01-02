#!/usr/bin/env python3
"""
Reproducible Locked Benchmark & Paired User-Level Bootstrap Evaluator for AMIE-Apex.

Evaluates exported Dart AOT `.f32` replay predictions across all locked splits:
  val, audit, final, shift2, shift3, perturb, perturb2, realworld_val, realworld_locked, zeroshot_ood, decision
and computes 4,000-draw paired user-level bootstrap 95% CIs against frozen `phase`, `transit`, and `v00c79ce`.
"""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

from apex_cache import AMIE_OUT, ROOT
from apex_model import eval_metrics

ALL_SPLITS = [
    "val",
    "shift_val",
    "perturb_val",
    "realworld_val",
    "audit",
    "final",
    "shift3",
    "perturb2",
    "realworld_locked",
    "zeroshot_ood",
    "decision",
]


def load_probs(ver: str, split: str) -> np.ndarray | None:
    p = AMIE_OUT / ver / f"{split}.f32"
    if not p.exists():
        return None
    return np.fromfile(p, "<f4").reshape(-1, 418)[:, :415]


def build_split_arrays(split: str):
    doc = json.loads((AMIE_OUT / f"{split}.json").read_text())
    users = doc["users"]
    y, novel, u_idx = [], [], []
    for ui, (_, _, seq) in enumerate(users):
        seen = set()
        for a, b, _ in seq:
            y.append(b)
            novel.append(b not in seen)
            u_idx.append(ui)
            seen.add(a)
            seen.add(b)
    return {
        "y": np.array(y, dtype=np.int32),
        "novel": np.array(novel, dtype=bool),
        "u_idx": np.array(u_idx, dtype=np.int32),
        "n_users": len(users),
    }, users


def paired_user_bootstrap(p_new: np.ndarray, p_ref: np.ndarray, ds: dict, draws: int = 4000, seed: int = 2026):
    y = ds["y"]
    nov = ds["novel"]
    u_idx = ds["u_idx"]
    n_u = ds["n_users"]
    ar = np.arange(len(y))

    nll_n = -np.log(p_new[ar, y].clip(1e-10))
    nll_r = -np.log(p_ref[ar, y].clip(1e-10))
    hit_n = (p_new.argmax(1) == y).astype(np.float64)
    hit_r = (p_ref.argmax(1) == y).astype(np.float64)
    top5_n = (np.argsort(-p_new, kind="stable")[:, :5] == y[:, None]).any(1).astype(np.float64)
    top5_r = (np.argsort(-p_ref, kind="stable")[:, :5] == y[:, None]).any(1).astype(np.float64)

    # Aggregate sums per user for fast vectorized 4000-draw paired bootstrap
    cnt_u = np.bincount(u_idx, minlength=n_u).astype(np.float64)
    nov_u = np.bincount(u_idx, weights=nov.astype(np.float64), minlength=n_u)
    dnll_u = np.bincount(u_idx, weights=nll_n - nll_r, minlength=n_u)
    dhit_u = np.bincount(u_idx, weights=hit_n - hit_r, minlength=n_u)
    du5_u = np.bincount(u_idx, weights=(top5_n - top5_r) * nov, minlength=n_u)

    rng = np.random.default_rng(seed)
    idx = rng.integers(0, n_u, size=(draws, n_u))
    tot_q = cnt_u[idx].sum(axis=1)
    tot_nov = np.maximum(nov_u[idx].sum(axis=1), 1.0)
    dnll_b = dnll_u[idx].sum(axis=1) / tot_q
    dhit_b = dhit_u[idx].sum(axis=1) / tot_q
    du5_b = du5_u[idx].sum(axis=1) / tot_nov

    def ci(arr):
        return [float(np.percentile(arr, 2.5)), float(np.percentile(arr, 97.5))]

    return {
        "d_top1": float((hit_n - hit_r).mean()),
        "d_top1_ci95": ci(dhit_b),
        "d_nll": float((nll_n - nll_r).mean()),
        "d_nll_ci95": ci(dnll_b),
        "d_unseen5": float((top5_n[nov] - top5_r[nov]).mean()) if nov.any() else 0.0,
        "d_unseen5_ci95": ci(du5_b),
    }


def main():
    new_ver = sys.argv[1] if len(sys.argv) > 1 else "current"
    out_json = Path(sys.argv[2]) if len(sys.argv) > 2 else ROOT / "docs/experiments/apex/locked_eval.json"
    out_json.parent.mkdir(parents=True, exist_ok=True)

    report = {"version": new_ver, "splits": {}}
    print(f"\n================ LOCKED DART AOT EVALUATION ({new_ver}) ================")
    for sp in ALL_SPLITS:
        if not (AMIE_OUT / f"{sp}.json").exists():
            continue
        p_new = load_probs(new_ver, sp)
        if p_new is None:
            continue
        ds, users = build_split_arrays(sp)
        m_new = eval_metrics(p_new, ds, users, fast=False)
        row = {"n_users": len(users), "n_queries": len(ds["y"]), "n_novel": int(ds["novel"].sum()), new_ver: m_new, "baselines": {}, "bootstrap_vs": {}}
        print(f"\n--- {sp} ({len(users)} users, {len(ds['y'])} queries, {int(ds['novel'].sum())} novel) ---")
        print(f"  {new_ver:10s}: Top1={m_new['top1']*100:6.2f}%  Top5={m_new['top5']*100:6.2f}%  Unseen5={m_new['unseen5']*100:6.2f}%  NLL={m_new['nll']:.4f}  ECE={m_new['ece']:.4f}")
        for ref in ("phase", "transit", "v00c79ce"):
            p_ref = load_probs(ref, sp)
            if p_ref is None:
                continue
            m_ref = eval_metrics(p_ref, ds, users, fast=False)
            bs = paired_user_bootstrap(p_new, p_ref, ds)
            row["baselines"][ref] = m_ref
            row["bootstrap_vs"][ref] = bs
            print(
                f"  {ref:10s}: Top1={m_ref['top1']*100:6.2f}%  Top5={m_ref['top5']*100:6.2f}%  Unseen5={m_ref['unseen5']*100:6.2f}%  NLL={m_ref['nll']:.4f}  ECE={m_ref['ece']:.4f} | "
                f"ΔTop1={bs['d_top1']*100:+.2f}% [{bs['d_top1_ci95'][0]*100:+.2f},{bs['d_top1_ci95'][1]*100:+.2f}] "
                f"ΔNLL={bs['d_nll']:+.4f} [{bs['d_nll_ci95'][0]:+.4f},{bs['d_nll_ci95'][1]:+.4f}] "
                f"ΔU5={bs['d_unseen5']*100:+.2f}%"
            )
        report["splits"][sp] = row

    out_json.write_text(json.dumps(report, indent=2))
    print(f"\nSaved full locked report to {out_json}")


if __name__ == "__main__":
    main()
