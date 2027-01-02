"""Prequential whole-user estimation. Run only after freezing the checkpoint."""

import json
import numpy as np
from amie_replay import ROOT, OUT, SPLITS


def summarize(name, split):
    users = json.loads((OUT / (split + ".json")).read_text())["users"]
    rows = np.fromfile(OUT / name / (split + ".f32"), "<f4").reshape(-1, 418)
    steps = []
    targets = []
    unseen = []
    drift = []
    for arch, uid, seq in users:
        visited = set()
        for step, (a, b, t) in enumerate(seq):
            targets.append(b)
            steps.append(step)
            unseen.append(b not in visited)
            drift.append(arch == "drift_relocator")
            visited.update([a, b])
    p = rows[:, :415]
    assert len(p) == len(targets) and np.allclose(p.sum(1), 1, atol=1e-5)
    idx = np.arange(len(p))
    ranks = np.argsort(-p, axis=1, kind="stable").argsort(axis=1)[idx, targets]
    losses = -np.log(p[idx, targets].astype("d").clip(1e-10))
    peak = p.max(1)
    bins = np.minimum((peak * 5).astype(int), 4)
    hit = ranks == 0
    step = np.array(steps)
    err = peak - hit
    metrics = dict(
        name=name,
        n=len(p),
        top1=hit.mean(),
        top3=(ranks < 3).mean(),
        top5=(ranks < 5).mean(),
        nll=losses.mean(),
        ece=sum(abs(err[bins == i].sum()) for i in range(5)) / len(p),
        unseen5=(ranks[unseen] < 5).mean(),
        unseenN=sum(unseen),
        zero=hit[step == 0].mean(),
        few=hit[(step >= 1) & (step <= 5)].mean(),
        early=hit[step < 20].mean(),
        drift=hit[drift].mean(),
        ui1=(rows[:, 415] == 0).mean(),
        fast=rows[:, 417].mean(),
        share_min=rows[:, 416].min(),
        share_max=rows[:, 416].max(),
    )
    n = SPLITS[split][1]
    return {
        k: round(float(v), 7) if isinstance(v, np.floating) else v for k, v in metrics.items()
    }, np.stack([hit, losses]).reshape(2, n, -1).mean(-1)


if __name__ == "__main__":
    cohorts = [set(range(s, s + n)) for s, n, _ in SPLITS.values()]
    assert sum(map(len, cohorts)) == len(set.union(*cohorts))
    path = ROOT / "assets/data/amie_research.json"
    report = json.loads(path.read_text())
    for split in ["val", "locked", "fresh"]:
        old, old_u = summarize("base", split)
        new, new_u = summarize("current", split)
        rng = np.random.default_rng(318)
        boot = rng.integers(0, len(new_u[0]), size=(2000, len(new_u[0])))
        report[split] = [old, new]
        report[split + "_delta_ci95"] = np.quantile(
            (new_u - old_u)[:, boot].mean(-1), [0.025, 0.975], axis=1
        ).T.tolist()
        if split == "val":
            report["fixed"] = summarize("fixed", split)[0]
    report.pop("test", None)
    report["milestones"] = [
        "01   Transformer V3 · LoRA 对照，历史记录 E1",
        "02   ANP + JEPA · 2,400 人预训练，导出时移除预测器",
        "03   重新回放 Dart · 修正 Fixed-Share 的损失截断",
        "04   共享残差头 · 小样本预热与软标签蒸馏",
        "05   Phase · 常态与 2 至 7 日周期按历史证据竞争",
    ]
    path.write_text(json.dumps(report, indent=2, ensure_ascii=False))
