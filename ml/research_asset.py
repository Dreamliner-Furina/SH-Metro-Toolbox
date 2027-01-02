"""Embed actual training curves and archived probability metrics for the lab."""

import json
from amie_replay import ROOT, OUT

asset = ROOT / "assets/data/amie_research.json"
r = json.loads(asset.read_text())
r["curves"] = {
    k: [a["nll"] for a in v]
    for path in ["collective", "regime"]
    for k, v in json.loads((OUT / (path + ".json")).read_text()).items()
}
keys = ["top1", "unseen5", "nll", "ece", "n", "unseenN"]
r["context"] = {
    split: {model: {k: res[model][k] for k in keys} for model in ["transit", "current"]}
    for split, res in json.loads((OUT / "heldout.json").read_text()).items()
    if split != "val"
}
asset.write_text(json.dumps(r, indent=2, ensure_ascii=False) + "\n")
