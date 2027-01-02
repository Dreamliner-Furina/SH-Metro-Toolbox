"""Causal station-wise residual stacker. Inputs are out-of-sample Dart predictions."""

import hashlib
import json
import struct
import math
import argparse
import numpy as np
import torch
from torch import nn
from torch.nn import functional as F
from amie_replay import OUT, ROOT, SPLITS
from reproduce_amie import foundation, unpack
from graph_features import load_metro_graph
from data_gen import shanghai_clock, working_day

S, D = 415, 20


def static_table(graph):
    # Schematic geometry, not passenger distances. Keep public graph roles only.
    return graph["graph_features"][:S, [0, 1, 22, 23, 25, 26, 28]].astype("<f2").astype("f")


def phase_evidence(x, past, origin, now):
    """Online code length of a periodic partition relative to exchangeable draws.

    Score *before* inserting each transition. A phase backs off to the running
    global marginal with strength one. Hypothesis 0 is the stationary model.
    """
    direct = [((t + 28800000) // 86400000, b) for a, b, t in reversed(past) if a == origin]
    if not direct:
        return
    periods = (2, 3, 4, 5, 6, 7)
    evidence = [0.0] + [-math.log(len(periods))] * len(periods)
    bins = [{} for _ in periods]
    global_counts = {}
    for i, (day, b) in enumerate(direct):
        marginal = (global_counts.get(b, 0) + 1 / 414) / (i + 1)
        for j, period in enumerate(periods):
            counts = bins[j].setdefault(day % period, {-1: 0})
            hits = counts.get(b, 0)
            evidence[j + 1] += math.log((1 + hits / marginal) / (1 + counts[-1]))
            counts[b] = hits + 1
            counts[-1] += 1
        global_counts[b] = global_counts.get(b, 0) + 1
    weights = np.exp(np.array(evidence) - max(evidence))
    weights /= weights.sum()
    day = (now + 28800000) // 86400000
    for b, c in global_counts.items():
        base = (c + 1 / 414) / (len(direct) + 1)
        post = weights[0] * base
        for j, period in enumerate(periods):
            counts = bins[j].get(day % period, {})
            post += weights[j + 1] * (counts.get(b, 0) + base) / (1 + counts.get(-1, 0))
        x[b, 17] = post
        x[b, 18] = math.log(post / base)
        x[b, 19] = 1 - weights[0]


def features(x, p, past, origin, now, stations, lines, phase=False):
    assert all(t < now for _, _, t in past)
    dt = shanghai_clock(now)
    x[:, 0] = np.log(np.maximum(p, 1e-10)) / 8
    x[:, 1] = p
    x[:, 2] = p.max()
    x[:, 3] = np.log1p(len(past)) / 4
    x[:, 4] = float(working_day(dt))
    x[:, 5] = dt.hour / 12 - 1
    x[:, 6] = (lines & lines[origin]) != 0
    x[:, 7] = np.linalg.norm(stations[:, :2] - stations[origin, :2], axis=1)
    x[:, 8:13] = stations[:, 2:]
    # Relative evidence, newest first. No user IDs, archetypes or future counts.
    for i, (a, b, t) in enumerate(past):
        x[a, 13] += 1
        x[b, 14] += 1
        if a == origin:
            x[b, 15] += 1
            x[b, 16] = max(x[b, 16], 1 / (i + 1))
            diff = (now + 28800000) // 86400000 - (t + 28800000) // 86400000
            for period in [3, 4, 7]:
                if diff > 0 and diff % period == 0:
                    x[b, {3: 17, 4: 18, 7: 19}[period]] += 1
    for k in [13, 14, 15, 17, 18, 19]:
        x[:, k] = np.log1p(x[:, k])

    if phase:
        x[:, 17:] = 0
        phase_evidence(x, past, origin, now)


def dataset(split, graph, phase=False):
    assert split in ("train", "val")
    data = json.loads((OUT / (split + ".json")).read_text())
    raw = np.fromfile(OUT / "fixed" / (split + ".f32"), "<f4").reshape(-1, S + 3)
    x = np.zeros((len(raw), S, D), dtype="f")
    targets = []
    table = static_table(graph)
    for _, uid, seq in data["users"]:
        start, n, _ = SPLITS[split]
        assert start <= uid < start + n
        for j, (a, b, t) in enumerate(seq):
            i = len(targets)
            features(x[i], raw[i, :S], seq[:j][::-1], a, t, table, graph["line_masks"], phase)
            targets.append(b)
    assert len(targets) == len(raw)
    return (
        torch.from_numpy(x),
        torch.tensor(targets),
        torch.tensor([a for _, _, seq in data["users"] for a, _, _ in seq]),
    )


def scores(p, y):
    conf, index = p.max(1)
    ok = (index == y).float()
    ece = sum(abs((conf - ok)[(conf * 5).long().clamp_max(4) == j].sum()) for j in range(5)) / len(y)
    return dict(top1=ok.mean().item(), ece=ece.item(), loss=F.nll_loss(p.clamp_min(1e-10).log(), y).item())


def pack(net, table, phase):
    header, blob, _ = unpack(foundation())
    tensors = {
        "context.station": table,
        "context.weight": net[0].weight.detach().numpy(),
        "context.bias": net[0].bias.detach().numpy(),
        "context.readout": net[2].weight.detach().numpy(),
    }
    for name, w in tensors.items():
        header["tensors"].append(dict(name=name, shape=list(w.shape), offset=len(blob), numel=w.size))
        blob += w.astype("<f2").tobytes()
    header.update(
        model_name="amie_anp_context",
        phase_evidence=phase,
        context_width=net[0].out_features,
        total_params=len(blob) // 2,
        blob_bytes=len(blob),
        blob_sha256=hashlib.sha256(blob).hexdigest(),
    )
    h = json.dumps(header, separators=(",", ":")).encode()
    binary = b"AMIE" + struct.pack("<III", 1, 1, len(h)) + h + blob
    assert len(binary) < 20_000_000
    return binary


def logits(net, x, a):
    out = x[:, :, 0] * 8
    if net is not None:
        out = out + net(x).squeeze(-1)
    return out.scatter(1, a[:, None], -1e9)


@torch.no_grad()
def infer(net, x, a):
    return torch.cat([logits(net, xx, aa) for xx, aa in zip(x.split(256), a.split(256))])


def fit(name, h, lr, train, val, table, teacher=None, ablate=False, pre=False, phase=False):
    torch.manual_seed(973)
    net = nn.Sequential(nn.Linear(D, h), nn.ReLU(), nn.Linear(h, 1, bias=False))
    opt = torch.optim.AdamW(net.parameters(), lr=lr, weight_decay=0.02)
    x, y, a = train
    vx, vy, va = val
    best = float("inf")
    curve = []
    epochs = 10
    cold = torch.where(x[:, 0, 3] < 0.54)[0]
    for ep in range(-int(pre), epochs):
        idx = cold if ep < 0 else torch.arange(len(y))
        for j in idx[torch.randperm(len(idx))].split(256):
            opt.zero_grad(set_to_none=True)
            pred = logits(net, x[j], a[j])
            loss = F.cross_entropy(pred, y[j])
            if teacher is not None:
                loss = 0.6 * loss + 0.4 * F.cross_entropy(pred, teacher[j])
            loss.backward()
            opt.step()
            if ablate:
                with torch.no_grad():
                    net[0].weight[:, 13:] = 0
        pred = infer(net, vx, va)
        rec = scores(pred.softmax(1), vy)
        curve.append(round(rec["loss"], 6))
        print(name, ep, rec, flush=True)
        if rec["loss"] < best:
            best = rec["loss"]
            state = {k: v.detach().clone() for k, v in net.state_dict().items()}
            best_epoch = ep
    net.load_state_dict(state)
    net.half().float()
    binary = pack(net, table, phase)
    (OUT / (name + ".bin")).write_bytes(binary)
    result = dict(
        name=name,
        phase=phase,
        hidden=h,
        lr=lr,
        bytes=len(binary),
        nll=curve,
        best_epoch=best_epoch,
        **scores(infer(net, vx, va).softmax(1), vy),
    )
    return net, result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--phase", action="store_true", help="second round, after first search")
    phase = parser.parse_args().phase
    torch.set_num_threads(1)
    graph = load_metro_graph(ROOT)
    train = dataset("train", graph, phase)
    val = dataset("val", graph, phase)
    x, y, a = val
    base = scores(infer(None, x, a).softmax(1), y)
    table = static_table(graph)
    results = json.loads((OUT / "round1.json").read_text())["runs"] if phase else []
    nets = {}

    def run(name, h, lr, **kw):
        net, res = fit(name, h, lr, train, val, table, phase=phase, **kw)
        results.append(res)
        nets[name] = net
        (OUT / "search.json").write_text(json.dumps(results, indent=2))
        return net

    if phase:
        teacher = run("Phase24", 24, 0.012, pre=True)
        soft = infer(teacher, train[0], train[2]).softmax(1)
        run("Phase12-KD", 12, 0.015, teacher=soft, pre=True)
        run("Phase8-KD", 8, 0.02, teacher=soft, pre=True)
    else:
        teacher = run("H24", 24, 0.012, pre=True)
        soft = infer(teacher, train[0], train[2]).softmax(1)
        run("H6", 6, 0.02)
        run("H6-KD", 6, 0.02, teacher=soft)
        run("H12-static", 12, 0.015, ablate=True)
        run("H12", 12, 0.015)
        run("H12-KD", 12, 0.015, teacher=soft, pre=True)
    # Choose smallest head within 0.01 nats of best validation log-loss.
    best = min(r["loss"] for r in results)
    chosen = min((r for r in results if r["loss"] <= best + 0.01), key=lambda r: (r["bytes"], r["loss"]))
    name = chosen["name"]
    print("control", base, "selected", chosen)
    report = dict(control=base, selected=name, runs=results, test=[])
    (ROOT / "assets/data/amie_research.json").write_text(json.dumps(report, indent=2))
    if not phase:
        (OUT / "round1.json").write_text(json.dumps(report))
    if name not in nets:
        return
    (ROOT / "assets/models/amie_foundation.bin").write_bytes((OUT / (name + ".bin")).read_bytes())
    # Raw input and output from independent Python implementation of the new head.
    data = json.loads((OUT / "val.json").read_text())
    raw = np.fromfile(OUT / "fixed/val.f32", "<f4").reshape(-1, S + 3)
    out = infer(nets[name], x, a).softmax(1)
    cases = []
    for i in [0, 1, 9, 31, 63, 210, 511]:
        seq = data["users"][i // 64][2]
        j = i % 64
        cases.append(
            dict(
                past=seq[:j][::-1],
                origin=seq[j][0],
                now=seq[j][2],
                fused=raw[i, :S].tolist(),
                p=out[i].tolist(),
            )
        )
    (ROOT / "test/fixtures/amie_context.json").write_text(json.dumps(cases, separators=(",", ":")))


if __name__ == "__main__":
    main()
