"""Stress split: no role lists, alternative trip lengths, omissions and long absences."""
import random


def shift_users(g, start=93000, n=120):
    users = []
    for seed in range(start, start+n):
        rng = random.Random(seed)
        anchors = rng.sample(range(g['n_stations']), 5)
        t = 1767225600000 + rng.randrange(90)*86400000
        seq = []
        for day in range(6 if seed % 5 == 0 else 44):
            t += 86400000
            if day == 20:
                t += 60*86400000
            if rng.random() < .23:
                continue
            home = anchors[int(day >= 20)]
            dest = rng.choice(anchors[2:]) if rng.random() < .42 else anchors[2 + day % 2]
            if rng.random() < .28:
                dest = int(rng.choice(g['hop_dist'][home].argsort()[1:41]))
            out = t + rng.randrange(480)*60000
            for a, b, u in [(home, dest, out), (dest, home, out+rng.randrange(120,660)*60000)]:
                if rng.random() > .24:
                    seq.append((a,b,u))
        if seq:
            users.append(('shift', seed, seq))
    return users
