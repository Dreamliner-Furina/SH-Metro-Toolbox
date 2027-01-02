"""Frozen synthetic replay. Confidence intervals resample whole users, not trips."""

import json
import numpy as np
from collective import OUT, ROOT, dataset, topology, load_metro_graph, predict
from transit_report import metrics, loaded_weights
from regime import evidence
from stack import combine


def read(version, split):
    return np.fromfile(OUT / version / (split + ".f32"), "<f4").reshape(-1, 418)


def report(split, topo):
    users = json.loads((OUT / (split + ".json")).read_text())["users"]
    data = dataset(users, topo, evidence)
    y, novel = data[5:7]
    steps = np.array([i for _, _, seq in users for i in range(len(seq))])
    drift = np.array([a == "drift_relocator" for a, _, seq in users for _ in seq])
    groups = {}
    seen_od, gap, unseen, kinds = [], [], [], []
    for kind, _, seq in users:
        endpoints, od = set(), set()
        for i, (a, b, t) in enumerate(seq):
            assert i < 96 and a != b
            seen_od.append((a, b) in od)
            gap.append(i > 0 and t - seq[i - 1][2] > 30 * 86400000)
            unseen.append(b not in endpoints)
            kinds.append(kind)
            endpoints.update([a, b])
            od.add((a, b))
    assert np.array_equal(unseen, novel)
    seen_od = np.array(seen_od)
    groups.update(
        repeat=seen_od,
        transfer=~seen_od & ~novel,
        afterGap=np.array(gap),
        novelLater=novel & (steps > 0),
        nonWork=data[0][:, 1] == 0,
    )
    for k in sorted(set(kinds)):
        groups[k] = np.array(kinds) == k
    res = {}

    def record(name, p, guard=None):
        res[name] = metrics(p, y, novel, steps, drift)
        if guard is not None:
            hit = p.argmax(1) == y
            top = (np.argsort(-p, kind="stable")[:, :5] == y[:, None]).any(1)
            res[name]["guard1"] = float((guard == 0).mean())
            res[name]["guard5"] = float(((guard >= 0) & (guard < 5)).mean())
            res[name]["guardNovel5"] = float(((guard >= 0) & (guard < 5))[novel].mean())
            res[name]["groups"] = {
                k: dict(n=int(m.sum()), top1=float(hit[m].mean()), top5=float(top[m].mean()))
                for k, m in groups.items()
                if m.any()
            }

    versions = {}
    for name in ["phase", "transit", "current"]:
        a = read(name, split)
        assert len(a) == len(y)
        record(name, a[:, :415], a[:, 415])
        versions[name] = a[:, :415]
    for name in ["regime", "path", "unpooled", "collective"]:
        d = list(data)
        if name == "path":
            d[1] = data[1].copy()
            d[1][:, -3:] = 0
        if name in ("unpooled", "collective"):
            d[1] = data[1][:, :45]
        weights = list(np.load(OUT / (name + ".npz")).values())
        if name == "collective":
            frozen = loaded_weights()
            for key, weight in zip(["encoder", "memory", "score", "query", "key"], weights):
                assert np.array_equal(weight, frozen[key])
            assert np.array_equal(frozen["nodes"], topo[0]) and np.array_equal(frozen["landmarks"], topo[1])
        model = predict(d, weights, pooled=name != "unpooled")
        record(name, model)
    phase = versions["phase"]
    record("fixed", 0.75 * model + 0.25 * phase)
    record("no_uniform", combine(d, model, phase, frozen["stack"], False))
    expected = combine(d, model, phase, frozen["stack"])
    res["max_error"] = float(abs(expected - versions["current"]).max())
    print(split, res["max_error"], flush=True)
    assert res["max_error"] < 2e-5
    # Paired ratios on the same bootstrap draw for each metric.
    rng = np.random.default_rng(865)
    starts = np.flatnonzero(steps == 0)
    sample = rng.integers(len(starts), size=(4000, len(starts)))

    def totals(v):
        return np.add.reduceat(v.astype("d"), starts)[sample].sum(1)

    def outcomes(p):
        return {
            "top1": (p.argmax(1) == y) * 1.0,
            "nll": -np.log(p[np.arange(len(y)), y].clip(1e-10)),
            "unseen5": (np.argsort(-p, kind="stable")[:, :5] == y[:, None]).any(1) * novel * 1.0,
        }

    old = outcomes(versions["transit"])
    res["paired95"] = {
        k: np.quantile(
            totals(v - old[k]) / totals(novel if k == "unseen5" else steps >= 0), [0.025, 0.975]
        ).tolist()
        for k, v in outcomes(versions["current"]).items()
    }
    return res


if __name__ == "__main__":
    topo = topology(load_metro_graph(ROOT))
    results = {}
    for s in ["val", "audit", "shift3", "perturb2"]:
        results[s] = report(s, topo)
        (OUT / "heldout.json").write_text(json.dumps(results, indent=2, allow_nan=False))
