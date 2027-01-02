#!/usr/bin/env python3
"""Deep diagnostic & error-anatomy analyzer for AMIE-Apex v2/v3 checkpoints vs frozen Dart baselines."""

from __future__ import annotations

import json
import sys
from pathlib import Path

import numpy as np

from apex_cache import AMIE_OUT, ROOT, load_ds
from apex_features import build_apex_graph
from apex_model import ApexConfig, eval_metrics, forward_backward
from apex_v3 import ApexV3Config, forward_backward_v3
from apex_v4 import ApexV4Config, forward_backward_v4
from graph_features import load_metro_graph


def load_ckpt(path_or_name: str):
    p = Path(path_or_name)
    if not p.exists():
        for d in (ROOT / "build/apex_exp_v4", ROOT / "build/apex_exp_v3", ROOT / "build/apex_exp_v2"):
            cand = d / f"{path_or_name}.json"
            if cand.exists():
                p = cand
                break
    p = p.with_suffix(".json")
    meta = json.loads(p.read_text())
    params = dict(np.load(p.with_suffix(".npz")))
    if meta.get("version") == "v4" or "work_drop" in meta["cfg"]:
        return params, ApexV4Config(**meta["cfg"]), meta, "v4"
    elif "n_set_layers" in meta["cfg"]:
        return params, ApexV3Config(**meta["cfg"]), meta, "v3"
    else:
        return params, ApexConfig(**meta["cfg"]), meta, "v2"


def infer_with_aux(ds, ag, params, cfg, ver, batch_size: int = 512):
    n = len(ds["y"])
    probs = np.empty((n, 415), dtype=np.float32)
    pis = np.empty((n, 3), dtype=np.float32)
    n_sp = 4 if ver in ("v3", "v4") else 3
    wsps = np.empty((n, n_sp), dtype=np.float32)
    p_sp = np.empty((n, 415), dtype=np.float32)
    fn = forward_backward_v4 if ver == "v4" else (forward_backward_v3 if ver == "v3" else forward_backward)
    for start in range(0, n, batch_size):
        idx = np.arange(start, min(n, start + batch_size), dtype=np.int32)
        p, aux = fn(ds, ag, params, idx, cfg, training=False)
        probs[start : start + len(idx)] = p
        pis[start : start + len(idx)] = aux["pi"]
        wsps[start : start + len(idx)] = aux["w_sp"]
        p_sp[start : start + len(idx)] = aux["P_sp"]
    return probs, pis, wsps, p_sp


def analyze_split(name: str, split: str, ag: dict, compare_ver: str = "v00c79ce"):
    params, cfg, meta, is_v3 = load_ckpt(name)
    ds, _ = load_ds(split)
    users = json.loads((AMIE_OUT / f"{split}.json").read_text())["users"]
    y = ds["y"]
    novel = ds["novel"]
    n = len(y)

    probs, pis, wsps, p_sp = infer_with_aux(ds, ag, params, cfg, is_v3)
    m = eval_metrics(probs, ds, users)

    base_f = AMIE_OUT / compare_ver / f"{split}.f32"
    bm = None
    bp = None
    if base_f.exists():
        bp = np.fromfile(base_f, "<f4").reshape(-1, 418)[:, :415]
        bm = eval_metrics(bp, ds, users)

    i = np.arange(n)
    seen_mask = np.zeros((n, 415), dtype=bool)
    if len(ds["cand_u"]):
        seen_mask[ds["cand_u"], ds["cand_s"]] = True
    p_seen = (probs * seen_mask).sum(1)
    p_nov = 1.0 - p_seen
    nll = -np.log(probs[i, y].clip(1e-10))
    br_nll = -np.log(np.where(novel, p_nov, p_seen).clip(1e-10))
    cd_nll = nll - br_nll
    hits = probs.argmax(1) == y
    top5 = (np.argsort(-probs, kind="stable")[:, :5] == y[:, None]).any(1)

    # Check optimal scalar temperature scaling on P_final (diagnostic for over/under-confidence!)
    best_t, best_tnll = 1.0, float(nll.mean())
    lp = np.log(probs.clip(1e-10))
    for T in (0.85, 0.90, 0.95, 1.00, 1.05, 1.10, 1.15, 1.20):
        z = lp / T
        z -= z.max(1, keepdims=True)
        ez = np.exp(z)
        ez[i, ds["orig"]] = 0.0
        pt = ez / ez.sum(1, keepdims=True)
        tn = float(-np.log(pt[i, y].clip(1e-10)).mean())
        if tn < best_tnll:
            best_tnll, best_t = tn, T

    # Calibration of branch prob p_nov vs empirical novel rate
    print(f"\n=== [{split}] {meta['name']} ({is_v3}) vs {compare_ver} ===")
    if bm:
        print(
            f"  BASE ({compare_ver}): Top1={bm['top1']*100:6.2f}%  Top5={bm['top5']*100:6.2f}%  Unseen5={bm['unseen5']*100:6.2f}%  NLL={bm['nll']:.4f}  ECE={bm['ece']:.4f}"
        )
    print(
        f"  APEX ({meta['name']}): Top1={m['top1']*100:6.2f}%  Top5={m['top5']*100:6.2f}%  Unseen5={m['unseen5']*100:6.2f}%  NLL={m['nll']:.4f}  ECE={m['ece']:.4f}"
    )
    if bm:
        print(
            f"  DELTA        : Top1={(m['top1']-bm['top1'])*100:+6.2f}%  Top5={(m['top5']-bm['top5'])*100:+6.2f}%  Unseen5={(m['unseen5']-bm['unseen5'])*100:+6.2f}%  NLL={m['nll']-bm['nll']:+.4f}  ECE={m['ece']-bm['ece']:+.4f}"
        )
    print(
        f"  NLL decomp   : total={nll.mean():.4f} = branch({br_nll.mean():.4f}) + cond({cd_nll.mean():.4f}) | maxNLL={nll.max():.2f} | opt_T={best_t:.2f}->NLL={best_tnll:.4f}"
    )
    print(
        f"    Known ({(~novel).sum():5d}): Top1={hits[~novel].mean()*100:5.2f}%, condNLL={cd_nll[~novel].mean():.4f}, brNLL={br_nll[~novel].mean():.4f}, mean_p_seen={p_seen[~novel].mean():.3f}"
    )
    print(
        f"    Novel ({novel.sum():5d}): Top5={top5[novel].mean()*100:5.2f}%, condNLL={cd_nll[novel].mean():.4f}, brNLL={br_nll[novel].mean():.4f}, mean_p_nov={p_nov[novel].mean():.3f} (emp_nov={novel.mean():.3f}, pred_nov={p_nov.mean():.3f})"
    )
    if is_v3 in ("v3", "v4"):
        print(
            f"  Gates mean   : pi=[mem={pis[:,0].mean():.3f}, epr={pis[:,1].mean():.3f}, nov={pis[:,2].mean():.3f}] | w_sp=[role={wsps[:,0].mean():.3f}, rad={wsps[:,1].mean():.3f}, topo={wsps[:,2].mean():.3f}, unif={wsps[:,3].mean():.3f}]"
        )
    else:
        print(
            f"  Gates mean   : pi=[mem={pis[:,0].mean():.3f}, epr={pis[:,1].mean():.3f}, nov={pis[:,2].mean():.3f}] | w_sp=[grav={wsps[:,0].mean():.3f}, topo={wsps[:,1].mean():.3f}, unif={wsps[:,2].mean():.3f}]"
        )
    print(f"  Few-shot Top1: { {k: round(v*100, 1) for k, v in m['few'].items()} }")

    kinds = np.array([k for k, _, seq in users for _ in seq])
    uniq_k = sorted(set(kinds.tolist()))
    if len(uniq_k) > 1:
        print("  Per-archetype:")
        for k in uniq_k:
            mk = kinds == k
            kn = mk & (~novel)
            nv = mk & novel
            b_str = ""
            if bp is not None:
                bh = (bp.argmax(1) == y)[mk].mean() * 100
                bn = (-np.log(bp[i, y].clip(1e-10)))[mk].mean()
                b_str = f" (base {bh:5.1f}%/{bn:.3f})"
            print(
                f"    {k:18s}: Top1={hits[mk].mean()*100:5.1f}% NLL={nll[mk].mean():.3f}{b_str} | known1={hits[kn].mean()*100 if kn.any() else 0:5.1f}% knC={cd_nll[kn].mean() if kn.any() else 0:.3f} | nov5={top5[nv].mean()*100 if nv.any() else 0:5.1f}% nvC={cd_nll[nv].mean() if nv.any() else 0:.2f} (n={nv.sum()})"
            )


if __name__ == "__main__":
    name = sys.argv[1]
    splits = sys.argv[2:] if len(sys.argv) > 2 else ["val", "shift_val", "perturb_val", "realworld_val"]
    g = load_metro_graph(ROOT)
    ag = build_apex_graph(g)
    for sp in splits:
        analyze_split(name, sp, ag)
