#!/usr/bin/env python3
"""
AMIE-Apex v2 Controlled Training, Ablation, Multi-Seed Ensemble & Knowledge Distillation Suite.

All model/hyperparameter selection occurs strictly on validation splits:
  (val, shift_val, perturb_val, realworld_val).
Locked evaluation splits (audit, final, shift3, perturb2, realworld_locked, decision)
remain completely untouched during selection.
"""

from __future__ import annotations

import json
import sys
import time
from pathlib import Path

import numpy as np

from apex_cache import CACHE_DIR, ROOT, load_ds, merge_datasets
from apex_features import build_apex_graph
from apex_model import ApexConfig, count_params, eval_metrics, init_params, predict_all, train_apex
from graph_features import load_metro_graph

EXP_DIR = ROOT / "build/apex_exp_v2"
VAL_NAMES = ("val", "shift_val", "perturb_val", "realworld_val")
VAL_WEIGHTS = {"val": 0.35, "shift_val": 0.20, "perturb_val": 0.20, "realworld_val": 0.25}


def load_val_splits():
    return {name: load_ds(name) for name in VAL_NAMES}


def save_checkpoint(name: str, params: dict, cfg: ApexConfig, history: list):
    EXP_DIR.mkdir(parents=True, exist_ok=True)
    np.savez(EXP_DIR / f"{name}.npz", **params)
    # Last entry in history has epoch == -1 with exact stable-sort metrics on best_params
    exact = history[-1]
    best_ep = int(min((h for h in history if h["epoch"] > 0), key=lambda h: h["val_score"])["epoch"])
    meta = {
        "name": name,
        "params_count": count_params(params),
        "cfg": cfg.__dict__,
        "best_epoch": best_ep,
        "best_val_score": float(exact["val_score"]),
        "best_val_metrics": exact["metrics"],
        "history": [h for h in history if h["epoch"] > 0],
    }
    (EXP_DIR / f"{name}.json").write_text(json.dumps(meta, indent=2))
    return meta


def run_named(names):
    EXP_DIR.mkdir(parents=True, exist_ok=True)
    g = load_metro_graph(ROOT)
    ag = build_apex_graph(g)
    val_splits = load_val_splits()
    ds_base, _ = load_ds("train_base")
    ds_extra, _ = load_ds("train_extra")
    ds_full = merge_datasets([ds_base, ds_extra])

    specs = {
        # Wave 1: Pure architecture proof (EXACT same data as 00c79ce!) + Full Meta-Prior
        "E0_same_data": (ds_base, ApexConfig(d_mem=64, dropout=0.12, prior_drop=0.08, cal_drop=0.15), 24, 512, 0.0045, 3e-4, 101),
        "E1_full_d64": (ds_full, ApexConfig(d_mem=64, dropout=0.12, prior_drop=0.08, cal_drop=0.15), 24, 640, 0.0045, 3e-4, 101),

        # Controlled Architectural Ablations (identical full corpus, seed=101, 20 epochs)
        "A1_no_set_attn": (ds_full, ApexConfig(d_mem=64, use_set_attn=False, dropout=0.12, prior_drop=0.08, cal_drop=0.15), 20, 640, 0.0045, 3e-4, 101),
        "A2_no_topo_expert": (ds_full, ApexConfig(d_mem=64, use_topo_expert=False, dropout=0.12, prior_drop=0.08, cal_drop=0.15), 20, 640, 0.0045, 3e-4, 101),
        "A3_no_unif_floor": (ds_full, ApexConfig(d_mem=64, use_unif_floor=False, dropout=0.12, prior_drop=0.08, cal_drop=0.15), 20, 640, 0.0045, 3e-4, 101),
        "A4_no_epr_3way": (ds_full, ApexConfig(d_mem=64, use_epr_3way=False, dropout=0.12, prior_drop=0.08, cal_drop=0.15), 20, 640, 0.0045, 3e-4, 101),
        "A5_no_sp_to_mem": (ds_full, ApexConfig(d_mem=64, use_sp_to_mem=False, dropout=0.12, prior_drop=0.08, cal_drop=0.15), 20, 640, 0.0045, 3e-4, 101),
        "A6_no_bayes_floor": (ds_full, ApexConfig(d_mem=64, use_bayes_floor=False, dropout=0.12, prior_drop=0.08, cal_drop=0.15), 20, 640, 0.0045, 3e-4, 101),

        # Scaling / Multi-Seed Teachers for Ensemble & Knowledge Distillation
        "T1_d96_s101": (ds_full, ApexConfig(d_mem=96, d_geo1=96, d_geo2=64, d_gate=48, dropout=0.14, prior_drop=0.08, cal_drop=0.15), 26, 640, 0.0042, 3e-4, 101),
        "T2_d96_s202": (ds_full, ApexConfig(d_mem=96, d_geo1=96, d_geo2=64, d_gate=48, dropout=0.14, prior_drop=0.08, cal_drop=0.15), 26, 640, 0.0042, 3e-4, 202),
        "T3_d80_s303": (ds_full, ApexConfig(d_mem=80, d_geo1=80, d_geo2=56, d_gate=40, dropout=0.12, prior_drop=0.08, cal_drop=0.15), 26, 640, 0.0044, 3e-4, 303),
    }

    for name in names:
        if (EXP_DIR / f"{name}.npz").exists() and "--force" not in sys.argv:
            print(f"[skip existing] {name}", flush=True)
            continue
        tds, cfg, eps, bs, lr, wd, seed = specs[name]
        print(f"\n================ RUN {name} (params={count_params(init_params(cfg))}) ================", flush=True)
        t0 = time.perf_counter()
        best_p, hist = train_apex(
            tds, val_splits, ag, cfg, epochs=eps, batch_size=bs, lr_max=lr, weight_decay=wd, seed=seed, val_weights=VAL_WEIGHTS
        )
        meta = save_checkpoint(name, best_p, cfg, hist)
        print(f"Finished {name} in {time.perf_counter()-t0:.1f}s | best_ep={meta['best_epoch']} val_comb={meta['best_val_score']:.4f}", flush=True)


def run_distill(teacher_names, student_name="S_distill_d64", d_mem=64, soft_alpha=0.35, epochs=26):
    """Build calibrated ensemble soft targets from teachers and distill into one fast on-device student!"""
    EXP_DIR.mkdir(parents=True, exist_ok=True)
    g = load_metro_graph(ROOT)
    ag = build_apex_graph(g)
    val_splits = load_val_splits()
    ds_base, _ = load_ds("train_base")
    ds_extra, _ = load_ds("train_extra")
    ds_full = merge_datasets([ds_base, ds_extra])
    n_tr = len(ds_full["y"])

    print(f"Computing ensemble soft targets from {teacher_names} over {n_tr} train queries...", flush=True)
    t0 = time.perf_counter()
    # Evaluate ensemble on val first to log teacher ensemble ceiling!
    ens_val_sc = 0.0
    for sname, (vds, vusers) in val_splits.items():
        p_sum = np.zeros((len(vds["y"]), 415), dtype=np.float32)
        for tn in teacher_names:
            meta = json.loads((EXP_DIR / f"{tn}.json").read_text())
            tcfg = ApexConfig(**meta["cfg"])
            tp = dict(np.load(EXP_DIR / f"{tn}.npz"))
            p_sum += predict_all(vds, ag, tp, tcfg, batch_size=1024)
        p_ens = p_sum / len(teacher_names)
        m = eval_metrics(p_ens, vds, vusers, fast=False)
        ens_val_sc += VAL_WEIGHTS[sname] * m["nll"]
        print(f"  [TEACHER ENSEMBLE] {sname:14s}: Top1={m['top1']*100:6.2f}%  Top5={m['top5']*100:6.2f}%  Unseen5={m['unseen5']*100:6.2f}%  NLL={m['nll']:.4f}  ECE={m['ece']:.4f}", flush=True)
    print(f"  [TEACHER ENSEMBLE] combined val NLL = {ens_val_sc:.4f}", flush=True)

    # Compute soft targets on train_full (~300 MB float32, fits easily in 2.8 GB RAM!)
    soft_tr = np.zeros((n_tr, 415), dtype=np.float32)
    for tn in teacher_names:
        meta = json.loads((EXP_DIR / f"{tn}.json").read_text())
        tcfg = ApexConfig(**meta["cfg"])
        tp = dict(np.load(EXP_DIR / f"{tn}.npz"))
        soft_tr += predict_all(ds_full, ag, tp, tcfg, batch_size=1024)
    soft_tr /= float(len(teacher_names))
    print(f"Teacher soft targets computed in {time.perf_counter()-t0:.1f}s", flush=True)

    scfg = ApexConfig(d_mem=d_mem, d_geo1=64 if d_mem == 64 else 80, d_geo2=48 if d_mem == 64 else 56, d_gate=32 if d_mem == 64 else 40, dropout=0.06, prior_drop=0.04, cal_drop=0.10)
    print(f"\n================ DISTILL {student_name} (params={count_params(init_params(scfg))}, alpha={soft_alpha}) ================", flush=True)
    t1 = time.perf_counter()
    best_p, hist = train_apex(
        ds_full, val_splits, ag, scfg, epochs=epochs, batch_size=640, lr_max=0.0045, weight_decay=2e-4, seed=777,
        val_weights=VAL_WEIGHTS, soft_targets=soft_tr, soft_alpha=soft_alpha
    )
    meta = save_checkpoint(student_name, best_p, scfg, hist)
    print(f"Finished {student_name} in {time.perf_counter()-t1:.1f}s | best_ep={meta['best_epoch']} val_comb={meta['best_val_score']:.4f}", flush=True)


def summarize():
    print("\n================ V2 VALIDATION SUMMARY ================")
    for jf in sorted(EXP_DIR.glob("*.json")):
        m = json.loads(jf.read_text())
        if "best_val_metrics" not in m:
            continue
        print(f"\n{m['name']} (params={m['params_count']}, best_ep={m['best_epoch']}, comb_nll={m['best_val_score']:.4f}):")
        for s in VAL_NAMES:
            r = m["best_val_metrics"][s]
            print(f"  {s:14s}: Top1={r['top1']*100:6.2f}%  Top5={r['top5']*100:6.2f}%  Unseen5={r['unseen5']*100:6.2f}%  NLL={r['nll']:.4f}  ECE={r['ece']:.4f}")


if __name__ == "__main__":
    cmd = sys.argv[1] if len(sys.argv) > 1 else "summary"
    if cmd == "run":
        run_named([a for a in sys.argv[2:] if not a.startswith("--")])
    elif cmd == "distill":
        # Usage: distill <student_name> <d_mem> <alpha> <teacher1> <teacher2> ...
        sname, dm, alpha = sys.argv[2], int(sys.argv[3]), float(sys.argv[4])
        run_distill(sys.argv[5:], student_name=sname, d_mem=dm, soft_alpha=alpha)
    elif cmd == "summary":
        summarize()
