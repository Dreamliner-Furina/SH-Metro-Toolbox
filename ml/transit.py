"""Train disjoint return / new station distributions, using only causal prefixes."""
import sys
from shift import shift_users
import hashlib
import json
import math
import struct
import subprocess
from functools import lru_cache

import numpy as np
from amie_replay import ROOT, OUT
from data_gen import build_split_sequences, working_day, shanghai_clock
from graph_features import load_metro_graph
from phase import phase_evidence

PHASE = "a90c7d9c8d89983f4c4176c984260e9270f5727c"
S = 415


def topology(g):
    # Farthest-first landmarks; triangle inequality before quantization.
    km = g["km_dist"]
    anchors = [int(g["station_prior"].argmax())]
    for _ in range(7):
        anchors.append(int(km[anchors].min(0).argmax()))
    nodes = np.column_stack([np.log(g["station_prior"])] +
                            [np.isin(np.arange(S), g["roles"][k])
                             for k in ("cbd", "university", "leisure", "super_hub", "residential")])
    geo = km[:, anchors].astype("e").astype("f")
    nodes = nodes.astype("e").astype("f")
    dist = abs(geo[:, None] - geo).max(2)
    masks = g["line_masks"]
    od = np.empty((S, S, 8), 'f')
    od[:, :, :6] = nodes
    od[:, :, 6] = (masks[:, None] & masks) != 0
    od[:, :, 7] = abs(dist - 9) / 14
    return nodes, geo, od


@lru_cache(8192)
def clock(t):
    d = shanghai_clock(t)
    return d.hour, int(working_day(d)), (t + 28800000) // 86400000


def prefix(past, o, t, nodes, od):
    h, w, day = clock(t)
    mem = {}
    phase = np.zeros((S, 20), 'f')
    phase_evidence(phase, past, o, t)
    direct = 0
    last = -1
    for i, (a, b, u) in enumerate(past):
        assert u < t
        hour, work, date = clock(u)
        rec = 1 / (i + 1)
        x = mem.setdefault(a, [0.] * 15)
        x[0] += 1
        x[1] = max(rec, x[1])
        x[2] += b == o
        x[3] += hour < 11
        x[4] += rec
        x = mem.setdefault(b, [0.] * 15)
        x[5] += 1
        x[6] = max(rec, x[6])
        x[7] += rec
        if a == o:
            if last < 0:
                last = b
            direct += 1
            x[8] += 1
            x[9] += w == work
            x[10] += (day - date) % 7 == 0
            x[11] += 1 / (1 + abs(hour - h))
            x[12] += 1 / direct
            x[13] = max(x[13], 1 / direct)
            x[14] = max(x[14], 1 / (1 + day - date))
    gap = (t - past[0][2]) / 3600000 if past else 0
    q = [1, w, h / 24, h < 11, h >= 16, math.log1p(len(past)) / 4,
         math.log1p(direct) / 4, math.log1p(gap) / 5,
         bool(past and past[0][1] == o), len(mem) / (len(past) + 1),
         math.log1p(mem.get(o, [0])[0]) / 4, *nodes[o]]
    rows = []
    for b, x in mem.items():
        if b == o:
            continue
        rows.append((b, [*q, *od[o, b], *map(math.log1p, x),
                         x[8] / max(1, direct), b == last, *phase[b, 17:20]]))
    return q, rows


def dataset(users, graph, encode=prefix):
    nodes, geo, od = graph
    qs, xs, ids, orig, labels = [], [], [], [], []
    for _, _, seq in users:
        for i, (o, b, t) in enumerate(seq):
            q, rows = encode(seq[max(0, i-96):i][::-1], o, t, nodes, od)
            for s, row in rows:
                xs.append(row)
                ids.append((len(qs), s))
            qs.append(q)
            orig.append(o)
            labels.append(b)
    y = np.array(labels)
    u, s = np.array(ids).T
    unseen = np.ones(len(y), bool)
    unseen[u[s == y[u]]] = False
    return np.array(qs, 'f'), np.array(xs, 'f'), u, s, np.array(orig), y, unseen, od


def forward(data, weights, idx, graph=False, training=False):
    q, x, u, s, o, y, unseen, od = data
    a, b = weights
    i = np.arange(len(idx))
    lo, hi = np.searchsorted(u, [idx, idx+1])
    counts = hi-lo
    rows = np.repeat(i, counts)
    j = np.arange(len(rows)) + np.repeat(lo - counts.cumsum() + counts, counts)
    cols = s[j]
    z = q[idx] if graph else x[j]
    hidden = np.tanh(z @ a)
    v = hidden @ b
    if graph:
        features = od[o[idx]]
        logits = np.einsum('ij,ikj->ik', v, features)
        logits[rows, cols] = -np.inf
        logits[i, o[idx]] = -np.inf
    else:
        logits = np.full((len(idx), S+1), -np.inf, 'f')
        logits[:, S] = 0
        logits[rows, cols] = v[:, 0]
    p = np.exp(logits - logits.max(1, keepdims=True))
    p /= p.sum(1, keepdims=True)
    if not training:
        return p
    p[i, y[idx] if graph else np.where(unseen[idx], S, y[idx])] -= 1
    grad = (np.einsum('ij,ijk->ik', p, features) if graph else p[rows, cols, None]) / len(i)
    return [z.T @ ((grad @ b.T) * (1-hidden**2)), hidden.T @ grad]


def predict(data, weights, graph):
    return np.vstack([forward(data, weights, i, graph)
                      for i in np.array_split(np.arange(len(data[0])), 24)])


def fit(train, val, graph, width, log):
    rng = np.random.default_rng(291)
    d = train[0 if graph else 1].shape[1]
    weights = [(rng.normal(size=(a, b)) / math.sqrt(a)).astype('f')
               for a, b in [(d, width), (width, 8 if graph else 1)]]
    m, v = np.zeros_like(weights[0]), np.zeros_like(weights[1])
    moments = [m, v]
    second = [m.copy(), v.copy()]
    best = float('inf')
    steps = 0
    for epoch in range(28):
        ids = rng.permutation(np.flatnonzero(train[6]) if graph else len(train[0]))
        for i in range(0, len(ids), 256):
            steps += 1
            grads = forward(train, weights, ids[i:i+256], graph, True)
            for k, g in enumerate(grads):
                moments[k] = .9 * moments[k] + .1 * g
                second[k] = .999 * second[k] + .001 * g**2
                rate = .012 * (.35 if epoch >= 20 else 1)
                weights[k] -= rate * moments[k] / (1-.9**steps) / (np.sqrt(second[k]/(1-.999**steps))+1e-7)
        half = [w.astype('e').astype('f') for w in weights]
        p = predict(val, half, graph)
        y, unseen = val[5:7]
        j = np.flatnonzero(unseen) if graph else np.arange(len(y))
        target = y if graph else np.where(unseen, S, y)
        loss = float(-np.log(p[j, target[j]]).mean())
        log.append(loss)
        if loss < best:
            best, saved = loss, half
        print(graph, width, epoch, loss, flush=True)
    return saved


def export(weights, path):
    raw = subprocess.check_output(['git','show',PHASE+':assets/models/amie_foundation.bin'],cwd=ROOT)
    end = 16 + struct.unpack_from('<I', raw, 12)[0]
    h, blob = json.loads(raw[16:end]), raw[end:]
    for name, a in weights.items():
        h['tensors'].append(dict(name='transit.'+name, shape=list(a.shape), numel=a.size, offset=len(blob)))
        blob += a.astype('<f2').tobytes()
        h['total_params'] += a.size
    h.update(blob_sha256=hashlib.sha256(blob).hexdigest(), blob_bytes=len(blob), model_name='AMIE Transit')
    head = json.dumps(h, separators=(',', ':')).encode()
    path.write_bytes(raw[:12]+struct.pack('<I', len(head))+head+blob)
    assert path.stat().st_size < 20000000


if __name__ == '__main__':
    OUT.mkdir(parents=True, exist_ok=True)
    g = load_metro_graph(ROOT)
    topo = topology(g)
    val = dataset(build_split_sequences(g, 22000, 80, 64), topo)
    users = build_split_sequences(g, 71000, 800, 80)
    if '--original' not in sys.argv:
        users += shift_users(g, 101000, 360)
        val = dataset(build_split_sequences(g, 22000, 80, 64)+shift_users(g, 109000, 32), topo)
    train = dataset(users, topo)
    log = {}
    for name, graph, width in [('geo', True, 16), ('memory', False, 48), ('small', False, 8)]:
        log[name] = []
        weights = fit(train, val, graph, width, log[name])
        np.savez(OUT/(name+'.npz'), *weights)
        if graph:
            geo = weights
        else:
            export(dict(nodes=topo[0], landmarks=topo[1], query=geo[0], key=geo[1],
                        memory=weights[0], score=weights[1]), OUT/(name+'.bin'))
        (OUT/'train.json').write_text(json.dumps(log, indent=2))
