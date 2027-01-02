#!/usr/bin/env python3
"""
Export an AMIE-Apex v3 checkpoint + exact compact uint8 graph tables into the v1 AMIE binary format.

Retains a90c7d9 legacy ANP + AmieResidual tensors (~140 KB) so existing parity fixtures
(amie_parity.json, amie_context.json), origin prediction, and Observatory remain 100% compatible.
Total exported file size is ~1.0 MB (< 5.5% of the 20,000,000-byte hard limit).
"""

from __future__ import annotations

import hashlib
import json
import struct
import subprocess
import sys
from pathlib import Path

import numpy as np

from apex_features import build_apex_graph
from graph_features import load_metro_graph

ROOT = Path(__file__).resolve().parents[1]
PHASE_COMMIT = "a90c7d9c8d89983f4c4176c984260e9270f5727c"


def export_apex_bin(ckpt_prefix: Path, out_path: Path):
    g = load_metro_graph(ROOT)
    ag = build_apex_graph(g)
    meta = json.loads(ckpt_prefix.with_suffix(".json").read_text())
    params = dict(np.load(ckpt_prefix.with_suffix(".npz")))
    cfg = meta["cfg"]

    raw = subprocess.check_output(["git", "show", f"{PHASE_COMMIT}:assets/models/amie_foundation.bin"], cwd=ROOT)
    end = 16 + struct.unpack_from("<I", raw, 12)[0]
    header = json.loads(raw[16:end])
    blob = bytearray(raw[end:])

    def add_fp16(name: str, arr: np.ndarray):
        a16 = np.asarray(arr, dtype=np.float16)
        assert np.isfinite(a16).all(), f"Non-finite values in {name}"
        header["tensors"].append(
            {
                "name": f"apex.{name}",
                "shape": list(a16.shape),
                "numel": int(a16.size),
                "offset": len(blob),
            }
        )
        blob.extend(a16.astype("<f2").tobytes())
        header["total_params"] += int(a16.size)

    def add_u8(name: str, arr: np.ndarray):
        au8 = np.asarray(arr, dtype=np.uint8)
        header.setdefault("tables", []).append(
            {
                "name": f"apex.{name}",
                "shape": list(au8.shape),
                "numel": int(au8.size),
                "offset": len(blob),
                "dtype": "u8",
            }
        )
        blob.extend(au8.tobytes())

    # Static FP16 node features & empirical reference baselines
    add_fp16("nodes", ag["nodes"])
    add_fp16("refs", ag["refs"])

    # Neural FP16 weights (exact deterministic order)
    for k in sorted(params.keys()):
        add_fp16(k, params[k])

    # Compact exact uint8 graph lookup tables (verified inside same SHA-256 blob!)
    for tname in ("km_u8", "hop_xfer_u8", "rank_u8", "rad_u8"):
        add_u8(tname, ag[tname])

    is_v4 = ("g_tau_w" in params) or (meta.get("version") == "v4")
    blob_bytes = bytes(blob)
    header["apex_config"] = {
        "version": 4 if is_v4 else 3,
        "d_mem": int(cfg["d_mem"]),
        "n_heads": int(cfg["n_heads"]),
        "n_set_layers": int(cfg["n_set_layers"]),
        "d_geo1": int(cfg["d_geo1"]),
        "d_geo2": int(cfg["d_geo2"]),
        "d_gate": int(cfg["d_gate"]),
    }
    header["blob_sha256"] = hashlib.sha256(blob_bytes).hexdigest()
    header["blob_bytes"] = len(blob_bytes)
    header["model_name"] = "AMIE Apex v4" if is_v4 else "AMIE Apex v3"

    head_bytes = json.dumps(header, separators=(",", ":")).encode("utf-8")
    out_bytes = raw[:12] + struct.pack("<I", len(head_bytes)) + head_bytes + blob_bytes
    assert len(out_bytes) < 20_000_000, f"Exceeded 20MB cap: {len(out_bytes)}"
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(out_bytes)
    print(
        f"Exported {out_path} ({len(out_bytes):,} bytes, {header['total_params']:,} FP16 params + "
        f"{sum(t['numel'] for t in header['tables']):,} u8 table bytes, "
        f"sha256={hashlib.sha256(out_bytes).hexdigest()[:16]}...)"
    )


if __name__ == "__main__":
    ckpt = Path(sys.argv[1])
    out = Path(sys.argv[2])
    export_apex_bin(ckpt, out)
