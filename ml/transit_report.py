"""Validation-only selection, then paired frozen Dart replay."""
import struct
import hashlib
import sys
import json
import numpy as np
from transit import OUT, ROOT, dataset, topology, predict, load_metro_graph


def metrics(p, y, unseen, steps, drift):
    assert np.isfinite(p).all() and np.allclose(p.sum(1), 1, atol=1e-5)
    i = np.arange(len(p))
    hits = p.argmax(1) == y
    loss = -np.log(p[i,y].clip(1e-10))
    top5 = (np.argsort(-p, kind='stable')[:, :5] == y[:,None]).any(1)
    peak = p.max(1)
    bins = np.minimum(4, (peak * 5).astype(int))
    return dict(top1=float(hits.mean()), nll=float(loss.mean()), unseen5=float(top5[unseen].mean()),
                unseenN=int(unseen.sum()), n=len(p), top5=float(top5.mean()),
                ece=float(abs(np.bincount(bins, weights=peak-hits)).sum()/len(i)),
                drift=float(hits[drift].mean()) if drift.any() else None,
                few={str(k):float(hits[steps==k].mean()) for k in (0,1,3,5,10)})


def loaded_weights():
    raw = (OUT / "current" / "model.bin").read_bytes()
    end = 16 + struct.unpack_from("<I", raw, 12)[0]
    header = json.loads(raw[16:end])
    blob = raw[end:]
    assert len(raw) < 20_000_000
    assert hashlib.sha256(blob).hexdigest() == header["blob_sha256"]
    return {t["name"].split(".")[1]:
            np.frombuffer(blob, "<f2", t["numel"], t["offset"]).reshape(t["shape"]).astype("f")
            for t in header["tensors"] if t["name"].startswith("transit.")}


def report(split):
    users = json.loads((OUT/(split+'.json')).read_text())['users']
    steps = np.array([i for _,_,seq in users for i in range(len(seq))])
    drift = np.array([a=='drift_relocator' for a,_,seq in users for _ in seq])
    data = dataset(users, topology(load_metro_graph(ROOT)))
    y = data[5]
    seen_flags = []
    for _, _, seq in users:
        visited = set()
        for o,d,_ in seq:
            seen_flags.append(d not in visited)
            visited.update((o,d))
    unseen = np.array(seen_flags)
    out = {}
    def record(name, p):
        out[name] = metrics(p,y,unseen,steps,drift)
    def dart(name):
        x = np.fromfile(OUT/name/(split+'.f32'), '<f4').reshape(-1,418)
        record(name,x[:,:415])
        out[name]['guardTop1'] = float((x[:,415]==0).mean())
        return x[:,:415]
    if split=='final' and (OUT/'base'/'final.f32').exists():
        dart('base')
    base = dart('phase')
    frozen = loaded_weights() if 'frozen' in sys.argv else None
    if frozen:
        assert np.array_equal(frozen['nodes'],data[-1][0,:,:6])
    def read(name):
        if frozen and name != 'small':
            names = ['query','key'] if name == 'geo' else ['memory','score']
            return [frozen[k] for k in names]
        return [a.astype('e').astype('f') for a in np.load(OUT/(name+'.npz')).values()]
    geo = predict(data, read('geo'), True)
    small = split=='val' and (OUT/'small.npz').exists()
    for name in (['small','memory'] if small else ['memory']):
        ret = predict(data, read(name), False)
        p = ret[:,:415] + geo * ret[:,415:]
        record(name,p)
    if split == 'val':
        for n in [.25,.5,.75,.9]:
            record(str(n), p*n+base*(1-n))
    if 'frozen' in sys.argv:
        new = dart('current')
        out['max_error'] = float(abs(new - (.75*p+.25*base)).max())
        assert out["max_error"] < 2e-5, out["max_error"]
        group = np.cumsum(steps==0)-1
        boot = np.random.default_rng(31).integers(len(users),size=(2000,len(users)))
        delta = (new.argmax(1)==y).astype(float)-(base.argmax(1)==y)
        means = np.bincount(group,weights=delta)[boot].sum(1)/np.bincount(group)[boot].sum(1)
        out['top1_delta_ci95'] = np.quantile(means,[.025,.975]).tolist()
    return out


if __name__ == '__main__':
    splits = ['val']
    if 'frozen' in sys.argv:
        splits += ['shift','blind'] if '--original' in sys.argv else ['shift2','final','perturb']
    results = {k: report(k) for k in splits}
    (OUT/'comparison.json').write_text(json.dumps(results, indent=2))
    for k,v in results.items():
        for name,r in v.items():
            print(k,name,[round(x,5) for x in list(r.values())[:7]] if isinstance(r,dict) else r)
