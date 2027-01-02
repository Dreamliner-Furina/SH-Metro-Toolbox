"""Fit disjoint predictive stacking gates on independent, chronological replays."""

import json
import numpy as np
from collective import OUT, ROOT, topology, dataset, predict, load_metro_graph, export
import sys

WIDTH = 22 if "--roles" in sys.argv else 16


def inputs(data, model, phase):
    q, x, u, s, o, y, novel, _ = data
    idx = np.arange(len(y))
    known = np.zeros_like(model, bool)
    known[u, s] = True
    candidates = ~known
    candidates[idx, o] = False
    count = candidates.sum(1)
    mean = np.bincount(u, weights=x[:, 17], minlength=len(y)) / np.maximum(known.sum(1), 1)
    # Variance-stabilized evidence about the alignment of visited endpoints with the network prior.
    size = np.sqrt(known.sum(1))
    roles = [np.bincount(u, weights=x[:, i], minlength=len(y)) / np.maximum(size, 1) for i in range(18, 23)]

    def branch(p):
        a, b = p * known, p * candidates
        pa, pb = a.sum(1, dtype="d"), b.sum(1, dtype="d")
        return (
            pb / (pa + pb),
            a.max(1),
            a / np.maximum(pa, 1e-30)[:, None],
            b / np.maximum(pb, 1e-30)[:, None],
        )

    am, ap, ak, an = branch(model)
    bm, bp, bk, bn = branch(phase)
    features = np.column_stack((q[:, :11], mean, am, bm, ap, bp, size, *roles))[:, :WIDTH]
    return features, (am, bm, ak, bk, an, bn, candidates / count[:, None])


def examples(data, model, phase):
    x, (am, bm, ak, bk, an, bn, flat) = inputs(data, model, phase)
    y, novel = data[5:7]
    t = (np.arange(len(y)), y)
    return np.column_stack((x, am, bm, ak[t], bk[t], an[t], bn[t], flat[t], novel))


def fit(train):
    x = train[:, :WIDTH]
    am, bm, ak, bk, an, bn, flat, novel = train[:, WIDTH:].T
    w = np.zeros((WIDTH, 4))
    w[0] = [1.0, 1.0, 1.0, -4.0]
    m, v = 0, 0
    for step in range(1, 401):
        gates = 1 / (1 + np.exp(-x @ w))
        a, b, c, d = gates.T
        mass = bm + a * (am - bm)
        known = bk + b * (ak - bk)
        geo = bn + c * (an - bn)
        unseen = geo + d * (flat - geo)
        # Chain rule for -log P(set) - log P(station|set).
        grad = np.column_stack(
            (
                (mass - novel) / np.maximum(mass * (1 - mass), 1e-20) * (am - bm),
                (1 - novel) * (bk - ak) / np.maximum(known, 1e-20),
                novel * (1 - d) * (bn - an) / np.maximum(unseen, 1e-20),
                novel * (geo - flat) / np.maximum(unseen, 1e-20),
            )
        )
        g = x.T @ (grad * gates * (1 - gates)) / len(x) + 0.00004 * w
        m, v = 0.9 * m + 0.1 * g, 0.999 * v + 0.001 * g * g
        w -= 0.055 * m / (1 - 0.9**step) / (np.sqrt(v / (1 - 0.999**step)) + 1e-8)
    return w.astype("e").astype("f")


def combine(data, model, phase, w, flat=True):
    x, (am, bm, ak, bk, an, bn, uniform) = inputs(data, model, phase)
    a, b, c, d = (1 / (1 + np.exp(-x @ w))).T
    if not flat:
        d = np.zeros_like(d)
    mass = bm + a * (am - bm)
    new = bn + c[:, None] * (an - bn)
    p = (1 - mass[:, None]) * (bk + b[:, None] * (ak - bk)) + mass[:, None] * (
        new + d[:, None] * (uniform - new)
    )
    return p


def load(split, topo, weights):
    users = json.loads((OUT / (split + ".json")).read_text())["users"]
    data = dataset(users, topo)
    phase = np.fromfile(OUT / "phase" / (split + ".f32"), "<f4").reshape(-1, 418)[:, :415]
    return data, predict(data, weights), phase


if __name__ == "__main__":
    topo = topology(load_metro_graph(ROOT))
    weights = list(np.load(OUT / "collective.npz").values())
    train = []
    for split in ("cal", "shiftcal", "perturbcal"):
        train.append(examples(*load(split, topo, weights)))
        print(split, train[-1].shape, flush=True)
    w = fit(np.vstack(train))
    for split in ("val", "shift", "perturb"):
        data, model, phase = load(split, topo, weights)
        y, novel = data[5:7]
        for name, p in [
            ("fixed", 0.75 * model + 0.25 * phase),
            ("stack", combine(data, model, phase, w, False)),
            ("robust", combine(data, model, phase, w)),
        ]:
            assert np.allclose(p.sum(1), 1, atol=1e-5)
            hit = p.argmax(1) == y
            r = np.argsort(-p[novel], kind="stable")[:, :5]
            print(
                split,
                name,
                hit.mean(),
                -np.log(p[np.arange(len(y)), y].clip(1e-10)).mean(),
                (r == y[novel, None]).any(1).mean(),
                flush=True,
            )
    export(
        dict(
            nodes=topo[0],
            landmarks=topo[1],
            encoder=weights[0],
            memory=weights[1],
            score=weights[2],
            query=weights[3],
            key=weights[4],
            stack=w,
        ),
        OUT / ("roles.bin" if WIDTH == 22 else "stack.bin"),
    )
