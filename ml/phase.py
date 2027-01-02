import math
import numpy as np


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


