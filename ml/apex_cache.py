#!/usr/bin/env python3
"""Parallel builder & disk cache for AMIE-Apex datasets (strictly seed-disjoint splits)."""

from __future__ import annotations

import json
import os
import time
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

import numpy as np

from apex_features import build_apex_graph, build_dataset
from data_gen import build_split_sequences
from graph_features import load_metro_graph
from realworld_gen import meta_prior_users, realworld_users
from shift import perturb_users, shift_users

ROOT = Path(__file__).resolve().parents[1]
AMIE_OUT = ROOT / "build/amie"
CACHE_DIR = ROOT / "build/apex_cache_v2"

_G = None
_AG = None


def _init_worker():
    global _G, _AG
    _G = load_metro_graph(ROOT)
    _AG = build_apex_graph(_G)


def _encode_chunk(users_chunk):
    return build_dataset(users_chunk, _AG)


def merge_datasets(parts):
    q_behav = np.vstack([p["q_behav"] for p in parts])
    q_geo = np.vstack([p["q_geo"] for p in parts])
    cand_x = np.vstack([p["cand_x"] for p in parts if len(p["cand_x"]) > 0])
    orig = np.concatenate([p["orig"] for p in parts])
    y = np.concatenate([p["y"] for p in parts])
    novel = np.concatenate([p["novel"] for p in parts])
    n_dir = np.concatenate([p["n_dir"] for p in parts])
    home_id = np.concatenate([p["home_id"] for p in parts])
    user_mask = np.concatenate([p["user_mask"] for p in parts])
    user_spec = np.vstack([p["user_spec"] for p in parts])

    cand_u_list, cand_s_list = [], []
    offsets_list = [np.array([0], dtype=np.int32)]
    u_base = 0
    c_base = 0
    for p in parts:
        n_q = len(p["y"])
        if len(p["cand_u"]) > 0:
            cand_u_list.append(p["cand_u"] + u_base)
            cand_s_list.append(p["cand_s"])
        offsets_list.append(p["offsets"][1:] + c_base)
        c_base += len(p["cand_s"])
        u_base += n_q

    return {
        "q_behav": q_behav,
        "q_geo": q_geo,
        "cand_x": cand_x,
        "cand_u": np.concatenate(cand_u_list) if cand_u_list else np.empty(0, dtype=np.int32),
        "cand_s": np.concatenate(cand_s_list) if cand_s_list else np.empty(0, dtype=np.int32),
        "offsets": np.concatenate(offsets_list),
        "orig": orig,
        "y": y,
        "novel": novel,
        "n_dir": n_dir,
        "home_id": home_id,
        "user_mask": user_mask,
        "user_spec": user_spec,
    }


def build_parallel(users, n_workers: int = 4):
    if len(users) <= 64 or n_workers <= 1:
        g = load_metro_graph(ROOT)
        return build_dataset(users, build_apex_graph(g))
    chunks = [users[i::n_workers] for i in range(n_workers)]
    # Preserve user order by contiguous slicing!
    sz = (len(users) + n_workers - 1) // n_workers
    chunks = [users[i : i + sz] for i in range(0, len(users), sz)]
    with ProcessPoolExecutor(max_workers=n_workers, initializer=_init_worker) as ex:
        parts = list(ex.map(_encode_chunk, chunks))
    return merge_datasets(parts)


def save_ds(name: str, ds: dict, users):
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    np.savez(CACHE_DIR / f"{name}.npz", **ds)
    # Save compact user metadata (arch, len) for metrics & paired bootstrap
    meta = [(kind, int(uid), len(seq)) for kind, uid, seq in users]
    (CACHE_DIR / f"{name}_meta.json").write_text(json.dumps(meta))


def load_ds(name: str):
    d = dict(np.load(CACHE_DIR / f"{name}.npz"))
    meta = json.loads((CACHE_DIR / f"{name}_meta.json").read_text())
    # Reconstruct lightweight dummy users tuple for eval_metrics (kind, uid, [0]*length)
    users = [(k, uid, [None] * ln) for k, uid, ln in meta]
    return d, users


def ensure_all_cached(n_workers: int = 4):
    CACHE_DIR.mkdir(parents=True, exist_ok=True)
    g = load_metro_graph(ROOT)

    # Exact baseline training corpus (identical seeds to Codex 00c79ce!)
    # Plus diverse meta-prior augmentation (strictly disjoint seeds!)
    specs = {
        "train_base": lambda: build_split_sequences(g, 71000, 800, 80) + shift_users(g, 101000, 360),
        "train_extra": lambda: (
            build_split_sequences(g, 73000, 500, 80)
            + shift_users(g, 103000, 260)
            + meta_prior_users(g, 220000, 900, 80)
        ),
        "val": lambda: json.loads((AMIE_OUT / "val.json").read_text())["users"],
        "shift_val": lambda: json.loads((AMIE_OUT / "shift_val.json").read_text())["users"],
        "perturb_val": lambda: json.loads((AMIE_OUT / "perturb_val.json").read_text())["users"],
        "realworld_val": lambda: json.loads((AMIE_OUT / "realworld_val.json").read_text())["users"],
        "audit": lambda: json.loads((AMIE_OUT / "audit.json").read_text())["users"],
        "final": lambda: json.loads((AMIE_OUT / "final.json").read_text())["users"],
        "shift3": lambda: json.loads((AMIE_OUT / "shift3.json").read_text())["users"],
        "perturb2": lambda: json.loads((AMIE_OUT / "perturb2.json").read_text())["users"],
        "realworld_locked": lambda: json.loads((AMIE_OUT / "realworld_locked.json").read_text())["users"],
        "decision": lambda: json.loads((AMIE_OUT / "decision.json").read_text())["users"],
    }

    for name, fn in specs.items():
        if (CACHE_DIR / f"{name}.npz").exists():
            print(f"[cache hit] {name}", flush=True)
            continue
        t0 = time.perf_counter()
        users = fn()
        ds = build_parallel(users, n_workers=n_workers)
        save_ds(name, ds, users)
        dt = time.perf_counter() - t0
        print(f"[built] {name:18s}: {len(users):4d} users, {len(ds['y']):6d} queries, {len(ds['cand_s']):7d} cands in {dt:.1f}s", flush=True)


if __name__ == "__main__":
    ensure_all_cached(n_workers=4)
