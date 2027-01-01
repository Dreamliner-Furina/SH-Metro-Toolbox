#!/usr/bin/env python3
"""
Export trained AMIE-ANP Foundation Model to compact on-device binary:
  1. `assets/models/amie_foundation.bin`
     - Magic: b'AMIE', uint32 version=1, uint32 flags (bit0=fp16), uint32 header_len
     - Bakes `station_table` (416 x d_model) + `station_prior` (415,) directly into asset
     - EXPLICITLY DISCARDS offline-only `jepa_predictor` (0 deploy bytes, 0 deploy FLOPs!)
     - Strictly enforces < 20,000,000 bytes hard limit and embeds SHA-256 digest.
  2. `test/fixtures/amie_parity.json`
     - 4 diverse exact PyTorch reference traces (N=0 zero-history, N=1 cold-start,
       N=8 few-shot origin, N=20 mature dest) with exact `probs`, `p_global`, `p_ptr`,
       `repeat_gate`, `z_user` norm & first 8 dims, and `attentions[loop][head][mem]`
       for automated Dart AOT numerical parity testing (< 2e-4 tolerance).
"""

from __future__ import annotations

import argparse
import hashlib
import json
import struct
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np
import torch

from amie_models import AMIEAttentiveNP, AMIEConfig
from data_gen import generate_persona_sequence
from features_v3 import extract_example_features
from graph_features import load_metro_graph

AMIE_TENSOR_ORDER = [
    "station_table",         # (416, d) baked from station_id_emb + graph_mlp + station_norm
    "station_prior",         # (415,) public structural ridership prior for Fast-Path Bayesian Tier 0
    "q_feat_proj.weight",    # (d, 20)
    "q_feat_proj.bias",      # (d,)
    "q_origin_proj.weight",  # (d, d)
    "q_last_proj.weight",    # (d, d)
    "m_feat_proj.weight",    # (d, 18)
    "m_feat_proj.bias",      # (d,)
    "m_label_proj.weight",   # (d, d)
    "m_other_proj.weight",   # (d, d)
    "user_proj.weight",      # (d, d)  -- Gradient-Free Personal Latent User State z_user!
    "user_proj.bias",        # (d,)
    "user_norm.weight",      # (d,)
    "user_to_q.weight",      # (d, d)
    "norm_q.weight",         # (d,)
    "norm_ff.weight",        # (d,)
    "wq.weight",             # (d, d)
    "wk.weight",             # (d, d)
    "wv.weight",             # (d, d)
    "wo.weight",             # (d, d)
    "w_up.weight",           # (ff, d)
    "w_down.weight",         # (d, ff)
    "step_emb",              # (T, d)
    "loop_input_alpha",      # (T,)
    "loop_res_gain",         # (T,)
    "rel_bias",              # (H, 6)
    "norm_out.weight",       # (d,)
    "w_explore.weight",      # (d, d)  -- Explore Head (unvisited 415-station graph)
    "w_explore_user.weight", # (d, d)
    "station_bias",          # (415,)
    "same_line_scale",       # (1,)
    "w_repeat.weight",       # (d, d)  -- Repeat Head (personal episodic pointer)
    "repeat_log_temp",       # (1,)
    "gate_h.weight",         # (1, d)  -- Calibrated Repeat-Explore Gate
    "gate_h.bias",           # (1,)
    "gate_user.weight",      # (1, d)
    "gate_stats.weight",     # (1, 4)
]


def export_amie(ckpt_path: Path, out_bin: Path, out_parity: Path, use_fp16: bool = True):
    repo_root = Path(__file__).resolve().parents[1]
    graph = load_metro_graph(repo_root)

    ckpt = torch.load(ckpt_path, map_location="cpu", weights_only=False)
    cfg = AMIEConfig(**ckpt["config"])
    model = AMIEAttentiveNP(cfg, graph["graph_features"])
    model.load_state_dict(ckpt["model_state"])
    model.eval()

    with torch.no_grad():
        baked_sta = model.station_table().cpu().numpy().astype(np.float32)

    sd = model.state_dict()
    tensors: List[Tuple[str, np.ndarray]] = []
    total_floats = 0
    for name in AMIE_TENSOR_ORDER:
        if name == "station_table":
            arr = baked_sta
        elif name == "station_prior":
            arr = graph["station_prior"].astype(np.float32)
        else:
            arr = sd[name].detach().cpu().numpy().astype(np.float32)
            if arr.ndim == 0:
                arr = arr.reshape(1)
        tensors.append((name, arr))
        total_floats += int(arr.size)

    dtype = np.float16 if use_fp16 else np.float32
    blob_parts = []
    manifest = []
    offset = 0
    rt_tensors: Dict[str, np.ndarray] = {}
    for name, arr in tensors:
        q_arr = arr.astype(dtype)
        rt_tensors[name] = q_arr.astype(np.float32)
        raw = q_arr.tobytes(order="C")
        manifest.append({"name": name, "shape": list(arr.shape), "numel": int(arr.size), "offset": offset})
        blob_parts.append(raw)
        offset += len(raw)

    blob = b"".join(blob_parts)
    blob_sha256 = hashlib.sha256(blob).hexdigest()

    header = {
        "format": "amie_foundation",
        "model_name": ckpt.get("name", "amie_anp_jepa"),
        "version": 1,
        "dtype": "fp16" if use_fp16 else "fp32",
        "n_stations": cfg.n_stations,
        "d_model": cfg.d_model,
        "n_heads": cfg.n_heads,
        "ff_dim": cfg.ff_dim,
        "n_loops": cfg.n_loops,
        "use_user_latent": cfg.use_user_latent,
        "use_repeat_explore": cfg.use_repeat_explore,
        "jepa_pretrained": cfg.use_jepa,
        "jepa_discarded_at_export": True,
        "total_params": total_floats,
        "blob_bytes": len(blob),
        "blob_sha256": blob_sha256,
        "tensors": manifest,
    }
    header_bytes = json.dumps(header, separators=(",", ":")).encode("utf-8")

    out_bin.parent.mkdir(parents=True, exist_ok=True)
    with out_bin.open("wb") as f:
        f.write(b"AMIE")
        f.write(struct.pack("<III", 1, 1 if use_fp16 else 0, len(header_bytes)))
        f.write(header_bytes)
        f.write(blob)

    size_bytes = out_bin.stat().st_size
    assert size_bytes <= 20_000_000, f"Exceeded 20,000,000 bytes hard limit: {size_bytes}"
    file_sha256 = hashlib.sha256(out_bin.read_bytes()).hexdigest()
    print(
        f"Exported AMIE binary -> {out_bin} ({size_bytes:,} bytes = {size_bytes/1024:.1f} KiB, "
        f"{total_floats:,} params, dtype={header['dtype']}, sha256={file_sha256[:12]})",
        flush=True,
    )

    # Load round-tripped FP16->FP32 weights back into model to generate exact parity fixtures
    with torch.no_grad():
        for name, arr in rt_tensors.items():
            if name in ("station_table", "station_prior"):
                continue
            t = torch.from_numpy(arr)
            if sd[name].ndim == 0:
                t = t.reshape(())
            sd[name].copy_(t)
        model.load_state_dict(sd)
        baked_rt = torch.from_numpy(rt_tensors["station_table"])
        model.station_table = lambda: baked_rt

    seq = generate_persona_sequence(30007, "commuter", graph, length=24)
    cases = []
    for label, step, is_origin in [
        ("zero_history_dest", 0, False),
        ("one_trip_dest", 1, False),
        ("few_shot_origin", 8, True),
        ("mature_dest", 20, False),
    ]:
        past = list(reversed(seq[:step]))
        frm, to, t_ms = seq[step]
        origin_id = None if is_origin else frm
        ex = extract_example_features(past, origin_id, t_ms, graph["line_masks"])
        m = len(ex["mem_label_ids"])
        with torch.no_grad():
            out = model.forward_batch(
                torch.from_numpy(ex["q_feat"]).unsqueeze(0),
                torch.tensor([ex["q_origin_id"]], dtype=torch.long),
                torch.tensor([ex["q_last_to_id"]], dtype=torch.long),
                torch.from_numpy(ex["mem_feat"]).unsqueeze(0),
                torch.from_numpy(ex["mem_label_ids"]).unsqueeze(0),
                torch.from_numpy(ex["mem_other_ids"]).unsqueeze(0),
                torch.from_numpy(ex["rel_feat"]).unsqueeze(0),
                torch.ones((1, m), dtype=torch.bool),
                torch.from_numpy(ex["same_line_all"]).unsqueeze(0),
                torch.tensor([ex["origin_mask_id"]], dtype=torch.long),
                return_details=True,
            )
        probs = out["probs"][0].numpy()
        p_glob = out["p_global"][0].numpy()
        p_ptr = out["p_ptr"][0].numpy()
        z_user = out["z_user"][0].numpy()
        top5 = np.argsort(-probs)[:5].tolist()
        cases.append({
            "case": label,
            "origin_name": None if origin_id is None else graph["station_names"][origin_id],
            "now_ms": t_ms,
            "past": [{"from": graph["station_names"][f], "to": graph["station_names"][t], "time": ts} for f, t, ts in past],
            "repeat_gate": round(float(out["copy_gate"][0].item()), 6),
            "z_user_norm": round(float(np.linalg.norm(z_user)), 6),
            "z_user_head8": [round(float(x), 6) for x in z_user[:8]],
            "top5_ids": top5,
            "top5_names": [graph["station_names"][i] for i in top5],
            "top5_probs": [round(float(probs[i]), 6) for i in top5],
            "top5_p_global": [round(float(p_glob[i]), 6) for i in top5],
            "top5_p_ptr": [round(float(p_ptr[i]), 6) for i in top5],
            "attentions": out["attentions"][0].numpy().round(6).tolist() if "attentions" in out else [],
        })

    out_parity.parent.mkdir(parents=True, exist_ok=True)
    out_parity.write_text(json.dumps({"model_sha256": file_sha256, "cases": cases}, indent=2, ensure_ascii=False))
    print(f"Exported AMIE parity fixture -> {out_parity} ({len(cases)} cases)", flush=True)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--ckpt", required=True)
    ap.add_argument("--out-bin", default="assets/models/amie_foundation.bin")
    ap.add_argument("--out-parity", default="test/fixtures/amie_parity.json")
    ap.add_argument("--fp32", action="store_true")
    args = ap.parse_args()
    export_amie(Path(args.ckpt), Path(args.out_bin), Path(args.out_parity), use_fp16=not args.fp32)
