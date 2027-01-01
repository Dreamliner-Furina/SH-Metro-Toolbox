#!/usr/bin/env python3
"""
Shanghai Metro Graph & Public-Prior Feature Extractor for Trip Transformer V3.

Inputs (100% repo-local + public official Shanghai Metro topology/ridership priors):
  - assets/data/shmetro_compact.json (415 billing stations, 19 lines, 505 edges)
  - assets/data/shmetro_full_map.json (435 stations with schematic (x, y) coordinates)

Outputs deterministic float32 station feature matrix G of shape (416, 32)
(415 Shanghai stations + 1 [NONE] sentinel token at index 415), plus:
  - station_names: List[str] (exact canonical index matching MetroCompactNetwork)
  - line_masks: np.ndarray[int64] (415,)
  - hop_dist: np.ndarray[float32] (415, 415) shortest-path hop distances
  - km_dist: np.ndarray[float32] (415, 415) shortest-path km distances
  - station_prior: np.ndarray[float32] (415,) public ridership/attractiveness tier
  - functional_roles: dict of canonical station sets (CBD, tech, hub, gateway, residential, university, leisure)

NO user data or private AFC records are used anywhere.
"""

from __future__ import annotations

import heapq
import json
import math
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np

# Public functional-zone & ridership priors grounded in Shanghai Municipal Transport
# Commission / Shanghai Shentong Metro 2024-2025 public ridership disclosures.
# These are coarse domain priors used ONLY to build realistic public-topology
# pretraining trajectories and graph structural features, never ground truth for any individual.

SUPER_HUBS = {
    "人民广场": 1.00,
    "虹桥火车站": 0.98,
    "世纪大道": 0.96,
    "徐家汇": 0.94,
    "静安寺": 0.92,
    "陆家嘴": 0.90,
    "南京东路": 0.88,
    "龙阳路": 0.86,
    "上海火车站": 0.85,
    "南京西路": 0.84,
    "中山公园": 0.82,
    "莘庄": 0.82,
    "陕西南路": 0.80,
    "汉中路": 0.78,
    "上海南站": 0.78,
    "浦东1号2号航站楼": 0.76,
    "虹桥2号航站楼": 0.76,
    "宜山路": 0.75,
    "曹杨路": 0.74,
    "东方体育中心": 0.74,
    "张江高科": 0.74,
    "五角场": 0.73,
    "打浦桥": 0.72,
    "新天地": 0.72,
    "豫园": 0.72,
    "迪士尼": 0.72,
    "漕河泾开发区": 0.70,
    "蓝村路": 0.70,
    "镇坪路": 0.69,
    "江苏路": 0.69,
    "常熟路": 0.69,
    "龙华": 0.68,
    "金科路": 0.68,
    "广兰路": 0.67,
    "嘉定北": 0.62,
    "松江新城": 0.62,
    "泗泾": 0.65,
    "九亭": 0.65,
    "滴水湖": 0.60,
    "顾村公园": 0.62,
}

CBD_JOB_STATIONS = {
    "陆家嘴", "静安寺", "南京西路", "徐家汇", "人民广场", "世纪大道",
    "张江高科", "金科路", "广兰路", "漕河泾开发区", "宜山路", "陕西南路",
    "新天地", "黄陂南路", "一大会址·黄陂南路", "一大会址·新天地", "淮海中路",
    "东昌路", "浦东南路", "商城路", "蓝村路", "塘桥", "打浦桥", "嘉善路",
    "娄山关路", "淞虹路", "北新泾", "中山公园", "江苏路", "长寿路",
    "大柏树", "江湾体育场", "五角场", "合川路", "桂林路", "中春路",
    "高科西路", "龙阳路", "花木路", "前滩", "东方体育中心", "汉中路",
    "自然博物馆", "马当路", "陆家浜路", "小南门", "大木桥路", "肇嘉浜路",
}

GATEWAY_STATIONS = {
    "虹桥火车站", "虹桥2号航站楼", "虹桥1号航站楼",
    "上海火车站", "上海南站", "上海西站",
    "浦东1号2号航站楼", "松江南站", "金山卫",
}

UNIVERSITY_STATIONS = {
    "五角场", "同济大学", "国权路", "江湾体育场", "复旦大学",
    "徐家汇", "交通大学", "东川路", "剑川路", "松江大学城",
    "上海大学", "金沙江路", "华东师范大学", "上大路", "大场镇",
    "康新公路", "临港大道", "滴水湖",
}

LEISURE_TOURIST_STATIONS = {
    "迪士尼", "人民广场", "南京东路", "陆家嘴", "豫园", "静安寺",
    "徐家汇", "新天地", "一大会址·新天地", "陕西南路", "中山公园",
    "五角场", "龙华", "世博大道", "中华艺术宫", "自然博物馆",
    "上海科技馆", "世纪公园", "动物园", "上海动物园", "七宝",
    "朱家角", "佘山", "顾村公园", "滴水湖", "外滩", "打浦桥",
    "常熟路", "衡山路", "交通大学", "嘉定州桥",
}

# Trunk line intensity weights (public Shanghai Metro 2024-2025 line ridership ranking)
LINE_INTENSITY = {
    "2号线": 1.00,
    "1号线": 0.92,
    "9号线": 0.88,
    "11号线": 0.82,
    "8号线": 0.80,
    "7号线": 0.78,
    "4号线": 0.76,
    "10号线": 0.76,
    "6号线": 0.72,
    "12号线": 0.70,
    "3号线": 0.68,
    "13号线": 0.68,
    "14号线": 0.65,
    "15号线": 0.62,
    "18号线": 0.60,
    "16号线": 0.52,
    "5号线": 0.48,
    "17号线": 0.48,
    "浦江线": 0.35,
}


def load_metro_graph(repo_root: Path) -> Dict[str, object]:
    compact_path = repo_root / "assets/data/shmetro_compact.json"
    full_path = repo_root / "assets/data/shmetro_full_map.json"
    compact = json.loads(compact_path.read_text(encoding="utf-8"))
    full = json.loads(full_path.read_text(encoding="utf-8"))

    line_names: List[str] = [x[0] if isinstance(x, list) else str(x) for x in compact["lines"]]
    stations_raw = compact["stations"]
    edges_raw = compact["edges"]
    n_sta = len(stations_raw)

    station_names = [s[0] for s in stations_raw]
    name_to_id = {name: i for i, name in enumerate(station_names)}
    station_lines = [s[3] for s in stations_raw]
    line_masks = np.zeros(n_sta, dtype=np.int64)
    for i, lids in enumerate(station_lines):
        m = 0
        for lid in lids:
            m |= 1 << lid
        line_masks[i] = m

    # Map coordinates from full_map
    full_coords: Dict[str, Tuple[float, float]] = {}
    fw = float(full.get("width", 2000.0))
    fh = float(full.get("height", 2000.0))
    for s in full["stations"]:
        full_coords[s[0]] = (float(s[4]) / fw, float(s[5]) / fh)

    coords = np.full((n_sta, 2), 0.5, dtype=np.float32)
    for i, name in enumerate(station_names):
        if name in full_coords:
            coords[i] = full_coords[name]

    # Build weighted adjacency graph
    adj: List[List[Tuple[int, float]]] = [[] for _ in range(n_sta)]
    adj_mat = np.zeros((n_sta, n_sta), dtype=np.float64)
    for edge in edges_raw:
        u, v, dist_km = int(edge[0]), int(edge[1]), float(edge[2])
        d = max(dist_km, 0.2)
        adj[u].append((v, d))
        adj[v].append((u, d))
        adj_mat[u, v] = 1.0
        adj_mat[v, u] = 1.0

    # All-pairs shortest path (km & hops)
    km_dist = np.full((n_sta, n_sta), 60.0, dtype=np.float32)
    hop_dist = np.full((n_sta, n_sta), 40.0, dtype=np.float32)
    for src in range(n_sta):
        dist = [1e9] * n_sta
        hops = [999] * n_sta
        dist[src] = 0.0
        hops[src] = 0
        pq = [(0.0, 0, src)]
        while pq:
            d, h, u = heapq.heappop(pq)
            if d > dist[u]:
                continue
            for v, w in adj[u]:
                nd = d + w
                if nd < dist[v]:
                    dist[v] = nd
                    hops[v] = h + 1
                    heapq.heappush(pq, (nd, h + 1, v))
        km_dist[src] = np.minimum(np.array(dist, dtype=np.float32), 80.0)
        hop_dist[src] = np.minimum(np.array(hops, dtype=np.float32), 50.0)

    # Normalized Graph Laplacian top-8 non-trivial spectral eigenvectors
    deg = np.sum(adj_mat, axis=1)
    inv_sqrt_deg = np.where(deg > 0, 1.0 / np.sqrt(np.maximum(deg, 1e-8)), 0.0)
    norm_adj = (inv_sqrt_deg[:, None] * adj_mat) * inv_sqrt_deg[None, :]
    lap = np.eye(n_sta, dtype=np.float64) - norm_adj
    eigvals, eigvecs = np.linalg.eigh(lap)
    # Take eigenvectors 1..8 (skip constant 0-th mode), deterministic sign convention
    spec = eigvecs[:, 1:9].copy()
    for col in range(spec.shape[1]):
        if spec[0, col] < 0:
            spec[:, col] *= -1.0
    # Scale to ~O(1)
    spec = (spec * math.sqrt(n_sta)).astype(np.float32)

    # Core anchor distances
    anchors = ["人民广场", "世纪大道", "虹桥火车站", "陆家嘴"]
    anchor_ids = [name_to_id[a] for a in anchors if a in name_to_id]
    ps_xy = coords[name_to_id.get("人民广场", 0)]

    # PageRank-like structural centrality
    pr = np.full(n_sta, 1.0 / n_sta, dtype=np.float64)
    row_sum = np.maximum(deg, 1.0)
    trans = adj_mat / row_sum[:, None]
    for _ in range(30):
        pr = 0.15 / n_sta + 0.85 * (trans.T @ pr)
    pr_norm = ((pr - pr.mean()) / (pr.std() + 1e-8)).astype(np.float32)

    # Public station attractiveness & functional role vectors
    station_prior = np.zeros(n_sta, dtype=np.float32)
    feats = np.zeros((n_sta + 1, 32), dtype=np.float32)  # index 415 is [NONE]

    for i, name in enumerate(station_names):
        lids = station_lines[i]
        n_lines = len(lids)
        max_line_int = max((LINE_INTENSITY.get(line_names[lid], 0.5) for lid in lids), default=0.5)
        hub_score = SUPER_HUBS.get(name, 0.0)
        is_cbd = 1.0 if name in CBD_JOB_STATIONS else 0.0
        is_gw = 1.0 if name in GATEWAY_STATIONS else 0.0
        is_uni = 1.0 if name in UNIVERSITY_STATIONS else 0.0
        is_lei = 1.0 if name in LEISURE_TOURIST_STATIONS else 0.0
        dx = float(coords[i, 0] - ps_xy[0])
        dy = float(coords[i, 1] - ps_xy[1])
        rad = math.sqrt(dx * dx + dy * dy)
        ang = math.atan2(dy, dx)
        # Residential stations tend to be outer/suburban non-CBD stations on commuter lines
        is_res = 1.0 if (rad > 0.18 and is_cbd == 0.0 and is_gw == 0.0) else (0.4 if rad > 0.10 else 0.0)

        # Public ridership attractiveness tier in [0.15, 1.0]
        prior = (
            0.18
            + 0.38 * hub_score
            + 0.14 * min(1.0, (n_lines - 1) / 3.0)
            + 0.14 * max_line_int
            + 0.08 * is_cbd
            + 0.08 * is_gw
            + 0.06 * is_lei
        )
        station_prior[i] = min(1.0, prior)

        a_dists = [float(km_dist[i, aid]) / 35.0 for aid in anchor_ids]
        while len(a_dists) < 4:
            a_dists.append(0.5)

        row = [
            # Spatial coordinates (5)
            coords[i, 0] * 2.0 - 1.0,
            coords[i, 1] * 2.0 - 1.0,
            rad * 3.0,
            math.sin(ang),
            math.cos(ang),
            # Spectral graph topology (8)
            *spec[i].tolist(),
            # Anchor shortest-path distances (4)
            *a_dists,
            # Graph degree / transfer / centrality (4)
            min(1.0, deg[i] / 6.0),
            min(1.0, n_lines / 4.0),
            1.0 if n_lines >= 2 else 0.0,
            float(np.clip(pr_norm[i], -3.0, 3.0)) / 3.0,
            # Line trunk intensity + public functional zones (8)
            max_line_int,
            hub_score,
            is_cbd,
            is_gw,
            is_uni,
            is_lei,
            is_res,
            station_prior[i],
            # AM/PM directional prior & core-ring indicators (3)
            1.0 if rad < 0.14 else 0.0,
            1.0 if (0.14 <= rad < 0.30) else 0.0,
            1.0 if rad >= 0.30 else 0.0,
        ]
        assert len(row) == 32, len(row)
        feats[i] = np.array(row, dtype=np.float32)

    # [NONE] sentinel token at index n_sta (415)
    feats[n_sta] = 0.0

    # Group station IDs by functional role for realistic pretraining trajectory generation
    roles = {
        "cbd": [i for i, n in enumerate(station_names) if n in CBD_JOB_STATIONS],
        "gateway": [i for i, n in enumerate(station_names) if n in GATEWAY_STATIONS],
        "university": [i for i, n in enumerate(station_names) if n in UNIVERSITY_STATIONS],
        "leisure": [i for i, n in enumerate(station_names) if n in LEISURE_TOURIST_STATIONS],
        "super_hub": [i for i, n in enumerate(station_names) if n in SUPER_HUBS],
        "residential": [i for i in range(n_sta) if feats[i, 27] >= 0.5],
        "all": list(range(n_sta)),
    }

    return {
        "n_stations": n_sta,
        "station_names": station_names,
        "name_to_id": name_to_id,
        "line_names": line_names,
        "station_lines": station_lines,
        "line_masks": line_masks,
        "coords": coords,
        "km_dist": km_dist,
        "hop_dist": hop_dist,
        "station_prior": station_prior,
        "graph_features": feats,
        "roles": roles,
    }


if __name__ == "__main__":
    repo = Path(__file__).resolve().parents[1]
    g = load_metro_graph(repo)
    print(
        f"Loaded SH Metro Graph: {g['n_stations']} stations, "
        f"features={g['graph_features'].shape}, "
        f"roles={{k: len(v) for k, v in g['roles'].items()}} -> "
        + str({k: len(v) for k, v in g["roles"].items()})
    )
    ps = g["name_to_id"]["人民广场"]
    hq = g["name_to_id"]["虹桥火车站"]
    print(f"Sample dist 人民广场 <-> 虹桥火车站: {g['km_dist'][ps, hq]:.2f} km, {int(g['hop_dist'][ps, hq])} hops")
