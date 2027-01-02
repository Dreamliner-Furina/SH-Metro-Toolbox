"""Replay the historical Python evaluation using the published FP16 binary."""

import json
import struct
import subprocess
import torch
import numpy as np
from amie_replay import ROOT, BASE, OUT
from amie_models import AMIEAttentiveNP, AMIEConfig
from train_amie_final import evaluate_amie_calibrated, build_global_prior_matrix
from data_gen import build_split_sequences
from graph_features import load_metro_graph


def unpack(raw):
    length = struct.unpack_from("<I", raw, 12)[0]
    h = json.loads(raw[16 : 16 + length])
    blob = raw[16 + length :]
    return (
        h,
        blob,
        {
            t["name"]: np.frombuffer(blob, "<f2", t["numel"], t["offset"]).astype("f").reshape(t["shape"])
            for t in h["tensors"]
        },
    )


def foundation():
    return subprocess.check_output(["git", "show", f"{BASE}:assets/models/amie_foundation.bin"], cwd=ROOT)


def baked(graph):
    _, _, arrays = unpack(foundation())
    model = AMIEAttentiveNP(AMIEConfig(), graph["graph_features"])
    sd = model.state_dict()
    for k, v in arrays.items():
        if k in sd:
            sd[k].copy_(torch.tensor(v).reshape_as(sd[k]))
    table = torch.tensor(arrays["station_table"])
    model.station_table = lambda: table
    return model.eval()


if __name__ == "__main__":
    torch.set_num_threads(1)
    graph = load_metro_graph(ROOT)
    seqs = build_split_sequences(graph, 40000, 120, 100)
    report = {}
    for name in ["rule", "bayes_episodic", "neural_only", "amie_hybrid"]:
        report[name] = evaluate_amie_calibrated(
            name, baked(graph), seqs, graph, *build_global_prior_matrix(graph), torch.device("cpu")
        )
        print(name, report[name], flush=True)
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / "reproduction.json").write_text(json.dumps(report, indent=2))
