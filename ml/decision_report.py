"""Measure shortlist effects before UI overrides, conditional on the same prefix."""

import json
import numpy as np
from collective_report import read, OUT


def evaluate():
    users = json.loads((OUT / "decision.json").read_text())["users"]
    novel = []
    for _, _, seq in users:
        endpoints = set()
        for o, d, _ in seq:
            novel.append(d not in endpoints)
            endpoints.update([o, d])
    result = {}
    for name in ["transit", "single", "current"]:
        rows = read(name, "decision")
        assert len(rows) == len(novel)
        if name == "single":
            frozen = rows
        if name == "current":
            assert np.array_equal(frozen[:, :415], rows[:, :415])
            assert np.array_equal(frozen[:, 415] == 0, rows[:, 415] == 0)
        r = rows[:, 415]
        result[name] = {}
        for key, mask in [
            ("all", np.ones(len(novel), bool)),
            ("novel", np.array(novel)),
            ("known", ~np.array(novel)),
        ]:
            hits = {str(k): int(((r[mask] >= 0) & (r[mask] < k)).sum()) for k in [1, 3, 5, 6]}
            result[name][key] = dict(n=int(mask.sum()), hits=hits)
    return result


if __name__ == "__main__":
    result = evaluate()
    print(result)
    (OUT / "decision_metrics.json").write_text(json.dumps(result, indent=2))
