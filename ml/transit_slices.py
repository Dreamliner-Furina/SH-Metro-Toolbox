"""Paired secondary endpoints. The unseen metric uses the entire prior sequence."""
import json

import numpy as np

from amie_replay import OUT
from data_gen import working_day, shanghai_clock


def slices(split):
    users = json.loads((OUT / (split + ".json")).read_text())["users"]
    groups, labels = {}, []
    for kind, _, seq in users:
        visited = set()
        for j, (o, d, t) in enumerate(seq):
            dt = shanghai_clock(t)
            names = [kind, "work" if working_day(dt) else "off"]
            if not working_day(dt) and dt.weekday() < 5:
                names.append("weekday_off")
            if j and t - seq[j-1][2] > 30*86400000:
                names.append("gap30d")
            if d not in visited:
                names.append("unseen")
                if j:
                    names.append("unseen_nonzero")
            if kind == 'drift_relocator' and (40 <= j < 45 or 75 <= j < 80):
                names.append("near_change")
            for name in names:
                groups.setdefault(name, []).append(len(labels))
            labels.append(d)
            visited.update((o, d))
    result = {}
    for version in ["phase", "current"]:
        raw = np.fromfile(OUT/version/(split+".f32"), "<f4").reshape(-1,418)
        p = raw[:,:415]
        rank = np.argsort(-p, kind='stable').argsort()[np.arange(len(p)),labels]
        for name, ix in groups.items():
            row = result.setdefault(name, dict(n=len(ix)))
            row[version] = dict(top1=float((rank[ix]==0).mean()), top5=float((rank[ix]<5).mean()),
                                guardTop1=float((raw[ix,415]==0).mean()))
    return result


if __name__ == "__main__":
    path = OUT / "slices.json"
    path.write_text(json.dumps({s:slices(s) for s in ["final", "shift2", "perturb"]}, indent=2))
