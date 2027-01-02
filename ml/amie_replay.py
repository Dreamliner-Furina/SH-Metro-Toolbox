"""Build isolated Dart AOT runners. No driver receives a passenger archetype or seed as a feature."""

from pathlib import Path
import subprocess as sp
import json
import argparse

from shift import shift_users, perturb_users
from data_gen import build_split_sequences
from graph_features import load_metro_graph

BASE = "0835f92a849c148459a6da7ff98b6a4322744f3b"
ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "build/amie"
SPLITS = {
    "cal": (182000, 200, 80),
    "shiftcal": (186000, 100),
    "perturbcal": (191000, 100),
    "decision": (203000, 120, 96),
    "audit": (167000, 120, 96),
    "shift3": (171000, 120),
    "perturb2": (175000, 120),
    "perturb": (149000, 120),
    "shift": (93000, 120),
    "shift2": (131000, 120),
    "final": (127000, 120, 100),
    "blind": (89000, 120, 100),
    "train": (14000, 480, 64),
    "val": (22000, 80, 64),
    "dev": (30000, 80, 100),
    "locked": (40000, 120, 100),
    "fresh": (57000, 120, 100),
}


def prepare(version, checkpoint=None):
    tmp = OUT / version
    dst = tmp / "lib/data/engine"
    dst.mkdir(parents=True, exist_ok=True)
    (tmp / "tool").mkdir(exist_ok=True)

    def source(path):
        if version in ("current", "single"):
            return (ROOT / path).read_bytes()
        if version == "transit":
            return sp.check_output(
                ["git", "show", f"a7125f201d873fc93ceccd4ecbfe62d95467832d:{path}"], cwd=ROOT
            )
        ref = "a90c7d9c8d89983f4c4176c984260e9270f5727c" if version == "phase" else BASE
        return sp.check_output(["git", "show", f"{ref}:{path}"], cwd=ROOT)

    for f in (ROOT / "lib/data/engine").glob("*.dart"):
        if version not in ("current", "single") and f.name == "apex.dart":
            continue
        if version not in ("current", "transit", "single") and (
            f.name == "transit.dart" or (version != "phase" and f.name == "amie_residual.dart")
        ):
            continue
        (dst / f.name).write_bytes(source(f.relative_to(ROOT)))
    if checkpoint is not None and version != "current":
        raise ValueError("Only current may override its weights")
    (tmp / "model.bin").write_bytes(
        checkpoint.read_bytes() if checkpoint else source("assets/models/amie_foundation.bin")
    )
    # Instrumentation only: retain the array immediately before utility/rule guards.
    path = dst / "amie_hybrid_ranker.dart"
    code = path.read_text()
    if version == "single":
        call = "finalScores = _alternatives(base, fused, topNames);"
        assert code.count(call) == 1
        code = code.replace(call, "finalScores = base;")
    if version == "fixed":
        for var in ["fast.pFast", "nRes.probs"]:
            s = f"math.log(math.max(1e-5, {var}[tId].toDouble()))"
            assert "-" + s + ".clamp" in code
            code = code.replace("-" + s, "(-" + s + ")")
    marker = "final topNames = _topNames(fused, limit: 6);"
    assert code.count(marker) == 1
    path.write_text(
        code.replace(
            "class AmieHybridRanker {", "class AmieHybridRanker {\n late Float32List benchmarkOutput;"
        ).replace(marker, "benchmarkOutput = fused;\n    " + marker)
    )
    main = tmp / "tool/main.dart"
    main.write_text(
        (ROOT / "tool/amie_corpus.dart")
        .read_text()
        .replace("package:sh_metro_toolbox/", "../lib/")
        .replace("out.observation.trace!.probabilities", "r.benchmarkOutput")
    )
    sp.run(["dart", "compile", "exe", main, "-o", tmp / "run"], check=True)
    return tmp


def corpus(split, graph):
    path = OUT / (split + ".json")
    generator = (
        perturb_users
        if split.startswith("perturb")
        else shift_users if split.startswith("shift") else build_split_sequences
    )
    users = generator(graph, *SPLITS[split])
    assert all(all(a[2] < b[2] for a, b in zip(seq, seq[1:])) for _, _, seq in users)
    path.write_text(
        json.dumps(dict(names=graph["station_names"], masks=graph["line_masks"].tolist(), users=users))
    )
    return path


if __name__ == "__main__":
    p = argparse.ArgumentParser()
    p.add_argument("version", choices=["base", "fixed", "phase", "transit", "current", "single"])
    p.add_argument("splits", nargs="+", choices=SPLITS)
    p.add_argument("--checkpoint", type=Path)
    a = p.parse_args()
    tmp = prepare(a.version, a.checkpoint)
    graph = load_metro_graph(ROOT)
    for split in a.splits:
        path = corpus(split, graph)
        sp.run([tmp / "run", path, tmp / "model.bin", tmp / (split + ".f32")], check=True)
        print("completed", a.version, split, flush=True)
