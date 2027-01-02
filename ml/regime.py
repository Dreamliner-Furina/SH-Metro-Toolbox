"""Causal transition retrieval and run-length filtering at a fixed origin."""

import math
from collections import defaultdict
from transit import clock, prefix


def posterior(events):
    """events newest first. Dirichlet(1/414) per class, 4% hazard per departure."""
    # weights[r-1] = posterior of a final segment with r observations.
    weights = []
    for i in range(len(events) - 1, -1, -1):
        post = [0.04 / 414]
        hits = 0
        for r, weight in enumerate(weights, 1):
            hits += events[i + r] == events[i]
            post.append(0.96 * weight * (hits + 1 / 414) / (1 + r))
        total = sum(post)
        weights = [v / total for v in post]
    # Swap the order of the sums over suffix lengths and station occurrences.
    result = defaultdict(float)
    suffix = 0.0
    for i in range(len(weights) - 1, -1, -1):
        suffix += weights[i] / (i + 2)
        result[events[i]] += suffix
    return result, suffix, sum(weights[:2])


def evidence(past, o, t, nodes, od):
    q, rows = prefix(past, o, t, nodes, od)
    h, w, day = clock(t)
    direct = []
    evidence = defaultdict(lambda: [0.0] * 9)
    for i, (a, b, ts) in enumerate(past):
        hour, work, date = clock(ts)
        x = evidence[b]
        if a == o and w == work:
            direct.append(b)
        # Recurrence of (previous leg, origin) -> b, with no lookahead.
        if a == o and i + 1 < len(past) and past[i + 1][:2] == past[0][:2]:
            x[0] += 1
        if a == o and work == w:
            x[1] = max(x[1], 1 / len(direct))
        if a == o:
            x[2] += math.exp(-abs(h - hour) / 1.5 - (day - date) / 10)
        if b == o:
            evidence[a][3] += 1 / (1 + i)
        if i == 1 and b == past[0][0] and past[0][1] == o and t - ts < 86400000:
            evidence[a][4] = 1
        if a == o and i + 1 < len(past) and past[i + 1][1] == o:
            x[5] += math.exp(-abs((t - past[0][2]) - (ts - past[i + 1][2])) / 7200000)
    mass, prior, short = posterior(direct)
    for b, row in rows:
        x = evidence[b]
        row.extend([math.log1p(v) for v in x[:6]] + [mass[b], prior, short])
    return q, rows
