"""Joint conditional set model. The target never enters the encoder or pool."""

import json
import sys
from regime import evidence
import math
import numpy as np

from transit import (
    OUT,
    ROOT,
    S,
    topology,
    build_split_sequences,
    dataset,
    export,
    load_metro_graph,
    shift_users,
)


def forward(data, params, idx, training=False, pooled=True):
    q, x, u, s, o, y, novel, od = data
    encoder, memory, score, query, key = params
    # Gather occupied slots only. Empty histories have the zero context.
    i = np.arange(len(idx))
    begin, end = np.searchsorted(u, [idx, idx + 1])
    count = end - begin
    row = np.repeat(i, count)
    j = np.arange(len(row)) + np.repeat(begin - count.cumsum() + count, count)
    col = s[j]
    slots = x[j]
    latent = np.tanh(slots @ encoder)
    z = np.zeros((len(idx), encoder.shape[1]), "f")
    norm = np.sqrt(np.maximum(count, 1)).astype("f")[:, None]
    if pooled:
        np.add.at(z, row, latent)
        z /= norm

    a = np.concatenate([slots, z[row]], axis=1)
    h = np.tanh(a @ memory)
    logits = np.full((len(idx), S + 1), -np.inf, "f")
    logits[:, S] = 0
    logits[row, col] = (h @ score)[:, 0]
    ret = softmax(logits)
    # Only novel outcomes contribute to the conditional graph loss.
    k = np.flatnonzero(novel[idx]) if training else i
    b = np.concatenate([q[idx[k]], z[k]], axis=1)
    g = np.tanh(b @ query)
    features = od[o[idx[k]]]
    graph = np.einsum("ij,ikj->ik", g @ key, features)
    graph[np.isfinite(logits[k, :S])] = -np.inf
    graph[np.arange(len(k)), o[idx[k]]] = -np.inf
    geo = softmax(graph)
    if not training:
        return ret[:, :S] + ret[:, S:] * geo

    ret[i, np.where(novel[idx], S, y[idx])] -= 1
    geo[np.arange(len(k)), y[idx[k]]] -= 1
    dr = ret[row, col, None] / len(idx)
    dg = np.einsum("ij,ijk->ik", geo, features) / len(idx)
    dh = (dr @ score.T) * (1 - h * h)
    de = (dg @ key.T) * (1 - g * g)
    dz = np.zeros_like(z)
    if pooled:
        np.add.at(dz, row, dh @ memory[slots.shape[1] :].T)
        dz[k] += de @ query[q.shape[1] :].T
    dlatent = (dz / norm)[row] * (1 - latent * latent)
    return [slots.T @ dlatent, a.T @ dh, h.T @ dr, b.T @ de, g.T @ dg]


def softmax(logits):
    p = np.exp(logits - logits.max(axis=1, keepdims=True))
    return p / p.sum(axis=1, keepdims=True)


def predict(data, weights, pooled=True):
    return np.vstack(
        [forward(data, weights, idx, pooled=pooled) for idx in np.array_split(np.arange(len(data[0])), 24)]
    )


def fit(train, val, pooled, log):
    rng = np.random.default_rng(477)
    dims = train[1].shape[1]
    shapes = [(dims, 12), (dims + 12, 48), (48, 1), (29, 16), (16, 8)]
    weights = [(rng.normal(size=(a, b)) / math.sqrt(a)).astype("f") for a, b in shapes]
    first = [np.zeros_like(w) for w in weights]
    second = [np.zeros_like(w) for w in weights]
    best = float("inf")
    step = 0
    for epoch in range(32):
        ids = rng.permutation(len(train[0]))
        for i in range(0, len(ids), 384):
            step += 1
            grads = forward(train, weights, ids[i : i + 384], True, pooled)
            for j, grad in enumerate(grads):
                first[j] = 0.9 * first[j] + 0.1 * grad
                second[j] = 0.999 * second[j] + 0.001 * grad**2
                lr = 0.009 * (0.25 if epoch >= 24 else 1)
                weights[j] -= (
                    lr * first[j] / (1 - 0.9**step) / (np.sqrt(second[j] / (1 - 0.999**step)) + 1e-7)
                )
        half = [w.astype("e").astype("f") for w in weights]
        p = predict(val, half, pooled)
        y = val[5]
        nll = float(-np.log(p[np.arange(len(y)), y].clip(1e-10)).mean())
        top = float((p.argmax(1) == y).mean())
        log.append(dict(nll=nll, top1=top))
        print(pooled, epoch + 1, nll, top, flush=True)
        if nll < best:
            saved, best = half, nll
    return saved


if __name__ == "__main__":
    OUT.mkdir(parents=True, exist_ok=True)
    g = load_metro_graph(ROOT)
    topo = topology(g)
    options = dict(encode=evidence) if "--regime" in sys.argv else {}
    val = dataset(build_split_sequences(g, 22000, 80, 64) + shift_users(g, 109000, 32), topo, **options)
    train = dataset(build_split_sequences(g, 71000, 800, 80) + shift_users(g, 101000, 360), topo, **options)
    logs = {}
    variants = (
        [("regime", True), ("path", True)] if options else [("collective", True), ("unpooled", False)]
    )
    for name, pooled in variants:
        if name == "path":
            for data in [train, val]:
                data[1][:, -3:] = 0
        logs[name] = []
        weights = fit(train, val, pooled, logs[name])
        np.savez(OUT / (name + ".npz"), *weights)
        (OUT / ("regime.json" if options else "collective.json")).write_text(json.dumps(logs, indent=2))
        if pooled:
            export(
                dict(
                    nodes=topo[0],
                    landmarks=topo[1],
                    encoder=weights[0],
                    memory=weights[1],
                    score=weights[2],
                    query=weights[3],
                    key=weights[4],
                ),
                OUT / (name + ".bin"),
            )
