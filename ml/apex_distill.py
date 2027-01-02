#!/usr/bin/env python3
"""
5-Teacher Ensemble Evaluation, FP16 Soft-Target Generation & Fast Multi-Student Distillation for AMIE-Apex v4.
"""

from __future__ import annotations

import json
import math
import sys
import time
from pathlib import Path

import numpy as np

from apex_cache import ROOT, load_ds, merge_datasets
from apex_diag import load_ckpt
from apex_features import S, build_apex_graph
from apex_model import count_params, eval_metrics, fp16_round
from apex_v4 import EXP_V4_DIR, VAL_NAMES, VAL_WEIGHTS, ApexV4Config, forward_backward_v4, init_v4_params, predict_v4
from graph_features import load_metro_graph

TEACHERS = [
    ("V4_pfn_d96_s202", 0.27),
    ("V4_pfn_d80_s303", 0.27),
    ("V4_pfn_d64_s101", 0.16),
    ("V4_d64_s101", 0.16),
    ("E1_full_d64", 0.14),
]
SOFT_PATH = EXP_V4_DIR / "soft_5t_fp16.npy"


def _predict_any(ds, ag, par, cfg, ver):
    if ver == "v4":
        return predict_v4(ds, ag, par, cfg, batch_size=1024)
    elif ver == "v3":
        from apex_v3 import predict_v3
        return predict_v3(ds, ag, par, cfg, batch_size=1024)
    else:
        from apex_model import predict_all
        return predict_all(ds, ag, par, cfg, batch_size=1024)


def build_soft_targets():
    EXP_V4_DIR.mkdir(parents=True, exist_ok=True)
    g = load_metro_graph(ROOT)
    ag = build_apex_graph(g)
    val_splits = {n: load_ds(n) for n in VAL_NAMES}
    loaded = [(name, wt, *load_ckpt(name)) for name, wt in TEACHERS]

    print("================ 5-TEACHER ENSEMBLE VALIDATION CEILING ================", flush=True)
    ens_sc = 0.0
    ens_val = {}
    for vn, (vds, vusers) in val_splits.items():
        ps = np.zeros((len(vds["y"]), S), dtype=np.float32)
        for name, wt, par, cfg, meta, ver in loaded:
            ps += np.float32(wt) * _predict_any(vds, ag, par, cfg, ver)
        m = eval_metrics(ps, vds, vusers, fast=False)
        ens_val[vn] = m
        ens_sc += VAL_WEIGHTS[vn] * m["nll"]
        print(
            f"  [5T-ENS] {vn:14s}: Top1={m['top1']*100:6.2f}%  Top5={m['top5']*100:6.2f}%  "
            f"Unseen5={m['unseen5']*100:6.2f}%  NLL={m['nll']:.4f}  ECE={m['ece']:.4f}",
            flush=True,
        )
    print(f"  [5T-ENS] COMBINED VAL NLL = {ens_sc:.4f} (vs 00c79ce = 1.4216 -> {ens_sc - 1.4216:+.4f}!)", flush=True)
    (EXP_V4_DIR / "ensemble_5t_val.json").write_text(json.dumps({"teachers": TEACHERS, "comb_nll": ens_sc, "metrics": ens_val}, indent=2))

    ds_base, _ = load_ds("train_base")
    ds_extra, _ = load_ds("train_extra")
    ds_pfn, _ = load_ds("train_pfn")
    train_ds = merge_datasets([ds_base, ds_extra, ds_pfn])
    n_tr = len(train_ds["y"])

    t0 = time.perf_counter()
    soft = np.zeros((n_tr, S), dtype=np.float32)
    for name, wt, par, cfg, meta, ver in loaded:
        t1 = time.perf_counter()
        soft += np.float32(wt) * _predict_any(train_ds, ag, par, cfg, ver)
        print(f"  predicted {name} (wt={wt:.2f}) on {n_tr} train queries in {time.perf_counter()-t1:.1f}s", flush=True)
    # Renormalize cleanly and save compact FP16
    soft /= np.maximum(soft.sum(axis=1, keepdims=True), 1e-12)
    np.save(SOFT_PATH, soft.astype(np.float16))
    print(f"Saved {SOFT_PATH} ({SOFT_PATH.stat().st_size:,} bytes) in {time.perf_counter()-t0:.1f}s", flush=True)


def run_student(name: str, dm: int, epochs: int, alpha: float, lr_max: float, seed: int, warm_start: str | None = None):
    g = load_metro_graph(ROOT)
    ag = build_apex_graph(g)
    val_splits = {n: load_ds(n) for n in VAL_NAMES}
    ds_base, _ = load_ds("train_base")
    ds_extra, _ = load_ds("train_extra")
    ds_pfn, _ = load_ds("train_pfn")
    train_ds = merge_datasets([ds_base, ds_extra, ds_pfn])
    soft_fp16 = np.load(SOFT_PATH, mmap_mode="r")

    cfg = ApexV4Config(
        d_mem=dm,
        d_geo1=80 if dm <= 64 else 96,
        d_geo2=64 if dm <= 64 else 72,
        d_gate=40 if dm <= 64 else 48,
        dropout=0.06,
        drop_path=0.04,
        prior_drop=0.04,
        work_drop=0.08,
        clk_drop=0.05,
        gap_drop=0.04,
        cand_noise=0.006,
        lambda_nov=0.40,
    )

    if warm_start:
        params, _, _, _ = load_ckpt(warm_start)
        params = {k: v.astype(np.float32).copy() for k, v in params.items()}
        print(f"\n================ DISTILL-WS {name} from {warm_start} (params={count_params(params)}, alpha={alpha}, lr={lr_max}, ep={epochs}) ================", flush=True)
    else:
        params = init_v4_params(cfg, seed=seed)
        print(f"\n================ DISTILL {name} (params={count_params(params)}, alpha={alpha}, lr={lr_max}, ep={epochs}) ================", flush=True)

    m = {k: np.zeros_like(v) for k, v in params.items()}
    v = {k: np.zeros_like(val) for k, val in params.items()}
    ema = {k: val.copy() for k, val in params.items()}

    rng = np.random.default_rng(seed + 555)
    n_train = len(train_ds["y"])
    batch_size = 640
    steps_per_ep = max(1, (n_train + batch_size - 1) // batch_size)
    total_steps = epochs * steps_per_ep
    warmup_steps = max(1, int((0.12 if warm_start else 0.08) * total_steps))
    weight_decay = 4e-4

    best_score = float("inf")
    best_params = None
    history = []
    step = 0
    t0 = time.perf_counter()

    # Evaluate warm-start baseline before epoch 1
    if warm_start:
        cand0 = fp16_round(params)
        sc0 = 0.0
        res0 = {}
        for sname, (vds, vusers) in val_splits.items():
            m0 = eval_metrics(predict_v4(vds, ag, cand0, cfg), vds, vusers, fast=True)
            res0[sname] = m0
            sc0 += VAL_WEIGHTS[sname] * m0["nll"]
        best_score = sc0
        best_params = {k: v.copy() for k, v in cand0.items()}
        print(f"ep00 (ws) comb={sc0:.4f}* | " + " | ".join(f"{k}:{res0[k]['top1']*100:.2f}%/u5={res0[k]['unseen5']*100:.1f}%/nll={res0[k]['nll']:.4f}" for k in VAL_NAMES), flush=True)

    for ep in range(1, epochs + 1):
        perm = rng.permutation(n_train)
        ep_loss = 0.0
        ep_batches = 0
        for start in range(0, n_train, batch_size):
            step += 1
            idx = perm[start : start + batch_size]
            st = np.asarray(soft_fp16[idx], dtype=np.float32)
            loss, grads = forward_backward_v4(
                train_ds, ag, params, idx, cfg, training=True, rng=rng, soft_targets=st, soft_alpha=alpha
            )
            ep_loss += loss
            ep_batches += 1

            gnorm = math.sqrt(sum(float((g0 * g0).sum()) for g0 in grads.values()))
            clip = 2.0 / gnorm if gnorm > 2.0 else 1.0
            if step <= warmup_steps:
                lr = lr_max * (step / warmup_steps)
            else:
                prog = (step - warmup_steps) / max(1, total_steps - warmup_steps)
                lr = lr_max * (0.04 + 0.96 * 0.5 * (1.0 + math.cos(math.pi * prog)))

            b1c = 1.0 - 0.9 ** step
            b2c = 1.0 - 0.999 ** step
            ema_decay = min(0.995, (1.0 + step) / (10.0 + step))
            for k in params:
                gg = grads[k] * clip
                m[k] = 0.9 * m[k] + 0.1 * gg
                v[k] = 0.999 * v[k] + 0.001 * (gg * gg)
                if params[k].ndim >= 2:
                    params[k] *= 1.0 - lr * weight_decay
                params[k] -= lr * (m[k] / b1c) / (np.sqrt(v[k] / b2c) + 1e-8)
                ema[k] = ema_decay * ema[k] + (1.0 - ema_decay) * params[k]

        if not warm_start and ep < epochs - 3 and ep % 2 == 1 and ep > 1:
            continue

        cand_ema = fp16_round(ema)
        res = {}
        sc = 0.0
        for sname, (vds, vusers) in val_splits.items():
            me = eval_metrics(predict_v4(vds, ag, cand_ema, cfg), vds, vusers, fast=True)
            res[sname] = me
            sc += VAL_WEIGHTS[sname] * me["nll"]
        chosen = cand_ema
        if ep >= epochs - 3 or warm_start:
            cand_raw = fp16_round(params)
            res_r = {}
            sc_r = 0.0
            for sname, (vds, vusers) in val_splits.items():
                mr = eval_metrics(predict_v4(vds, ag, cand_raw, cfg), vds, vusers, fast=True)
                res_r[sname] = mr
                sc_r += VAL_WEIGHTS[sname] * mr["nll"]
            if sc_r < sc:
                sc, res, chosen = sc_r, res_r, cand_raw

        if sc < best_score:
            best_score = sc
            best_params = {k: v.copy() for k, v in chosen.items()}
            np.savez(EXP_V4_DIR / f"{name}.npz", **best_params)
            (EXP_V4_DIR / f"{name}.json").write_text(json.dumps({
                "name": name, "version": "v4", "params_count": count_params(best_params),
                "cfg": cfg.__dict__, "best_epoch": ep, "best_val_score": sc, "best_val_metrics": res,
            }, indent=2))

        history.append({"epoch": ep, "train_loss": ep_loss / ep_batches, "val_score": sc, "metrics": res})
        parts = [f"ep{ep:02d} tr={ep_loss/ep_batches:.4f} comb={sc:.4f}{'*' if sc==best_score else ''}"]
        for sname, mdict in res.items():
            parts.append(f"{sname}:{mdict['top1']*100:.2f}%/u5={mdict['unseen5']*100:.1f}%/nll={mdict['nll']:.4f}")
        print(" | ".join(parts), flush=True)

    exact_res = {}
    exact_sc = 0.0
    for sname, (vds, vusers) in val_splits.items():
        m_ex = eval_metrics(predict_v4(vds, ag, best_params, cfg), vds, vusers, fast=False)
        exact_res[sname] = m_ex
        exact_sc += VAL_WEIGHTS[sname] * m_ex["nll"]

    np.savez(EXP_V4_DIR / f"{name}.npz", **best_params)
    best_ep = int(min(history, key=lambda h: h["val_score"])["epoch"]) if history else 0
    meta = {
        "name": name, "version": "v4", "params_count": count_params(best_params),
        "cfg": cfg.__dict__, "best_epoch": best_ep, "best_val_score": exact_sc,
        "best_val_metrics": exact_res, "history": history, "teachers": TEACHERS, "warm_start": warm_start,
    }
    (EXP_V4_DIR / f"{name}.json").write_text(json.dumps(meta, indent=2))
    print(f"Finished {name} in {time.perf_counter()-t0:.1f}s | best_ep={best_ep} val_comb={exact_sc:.4f}", flush=True)


if __name__ == "__main__":
    cmd = sys.argv[1]
    if cmd == "soft":
        build_soft_targets()
    elif cmd == "student":
        # student <name> <d_mem> <epochs> <alpha> <lr> <seed> [warm_start]
        name = sys.argv[2]
        dm = int(sys.argv[3])
        eps = int(sys.argv[4])
        alpha = float(sys.argv[5])
        lr = float(sys.argv[6])
        seed = int(sys.argv[7])
        ws = sys.argv[8] if len(sys.argv) > 8 else None
        run_student(name, dm, eps, alpha, lr, seed, warm_start=ws)
