#!/usr/bin/env python3
"""
AMIE Multi-Paradigm Competition, Ablation, Pareto Scale & Selective-Utility Arena.

Fairly trains & evaluates competing paradigms on identical strictly isolated splits:
  1. Rule Baseline (historyPolicy + cold-start hubs)
  2. Bayes-Episodic Fast Path (Hierarchical Dirichlet-Multinomial + Markov + Flashback)
  3. GRU-Flashback (Recurrent mobility baseline)
  4. AMIE-ANP (Gradient-Free Meta-Trained Attentive Neural Process + Repeat-Explore)
  5. AMIE-ANP+JEPA (Same AMIE-ANP with offline-only JEPA + SIGReg auxiliary loss)
  6. Scale Pareto Sweep: ~60K (d=48), ~190K (d=96), ~420K (d=144)
  7. Full AMIE Hybrid Engine:
       Bayes-Episodic Fast Path -> Uncertainty Dynamic Router ->
       Best AMIE Neural Deep Path -> Fixed-Share Calibrated Expert Fusion ->
       Expected-Utility Selective Decision (Risk-Coverage AURC + Abstention!)
"""

from __future__ import annotations

import argparse
import copy
import json
import math
import time
from collections import defaultdict
from pathlib import Path
from typing import Dict, List, Optional, Tuple

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

from amie_bayes_episodic import HierarchicalBayesEpisodicEngine, build_global_prior_matrix
from amie_models import AMIEAttentiveNP, AMIEConfig, GRUFlashbackNet, sigreg_isotropic_loss
from data_gen import build_split_sequences
from eval_ablation import CHECKPOINT_NS, MetricsTracker, history_rule_scores
from features_v3 import extract_example_features
from graph_features import load_metro_graph
from train_pretrain import build_pretrain_examples, collate_batch


def compute_risk_coverage(conf_hits: List[Tuple[float, int]]) -> Dict[str, float]:
    """
    Compute Selective Prediction Risk-Coverage metrics:
      - AURC (Area Under Risk-Coverage Curve, lower is better)
      - Selective accuracy at 50%, 70%, 85%, 100% coverage
      - Expected User Utility Net Gain under B_save=1.0, C_disrupt=1.5
        (optimal threshold tau* = 1.5 / 2.5 = 0.60; abstain when conf < 0.60!)
    """
    if not conf_hits:
        return {"aurc": 1.0, "acc_cov70": 0.0, "acc_cov85": 0.0, "utility_always": 0.0, "utility_selective": 0.0, "abstain_rate": 0.0}
    ordered = sorted(conf_hits, key=lambda x: -x[0])
    n = len(ordered)
    cum_err = 0
    aurc_sum = 0.0
    acc_at = {}
    for i, (conf, hit) in enumerate(ordered, start=1):
        cum_err += (1 - hit)
        risk = cum_err / i
        aurc_sum += risk
        cov = i / n
        for target_c in (0.50, 0.70, 0.85, 1.00):
            if target_c not in acc_at and cov >= target_c:
                acc_at[target_c] = 1.0 - risk
    aurc = aurc_sum / n

    # Expected utility: B_save = 1.0 click saved on Top-1 hit, C_disrupt = 1.5 on wrong top-1 reorder
    b_save, c_dis = 1.0, 1.5
    tau_star = c_dis / (b_save + c_dis)  # 0.60
    util_always = sum(b_save if h else -c_dis for _, h in conf_hits) / n
    acted = [(p, h) for p, h in conf_hits if p >= tau_star]
    util_sel = sum(b_save if h else -c_dis for _, h in acted) / n
    abstain_rate = 1.0 - len(acted) / n

    return {
        "aurc": round(aurc, 4),
        "acc_cov50": round(acc_at.get(0.50, 0.0), 4),
        "acc_cov70": round(acc_at.get(0.70, 0.0), 4),
        "acc_cov85": round(acc_at.get(0.85, 0.0), 4),
        "acc_cov100": round(acc_at.get(1.00, 0.0), 4),
        "utility_always": round(util_always, 4),
        "utility_selective": round(util_sel, 4),
        "abstain_rate": round(abstain_rate, 4),
    }


def train_amie_candidate(
    name: str,
    cfg: AMIEConfig,
    graph: Dict[str, object],
    train_ex: List[Dict[str, object]],
    val_ex: List[Dict[str, object]],
    epochs: int,
    batch_size: int,
    lr: float,
    wd: float,
    out_dir: Path,
    device: torch.device,
    seed: int = 2027,
) -> Tuple[nn.Module, Dict[str, object]]:
    torch.manual_seed(seed)
    np.random.seed(seed)

    if cfg.arch == "gru_flashback":
        model = GRUFlashbackNet(cfg, graph["graph_features"]).to(device)
    else:
        model = AMIEAttentiveNP(cfg, graph["graph_features"]).to(device)

    # EMA target station table for offline-only JEPA latent prediction!
    ema_sta = None
    if cfg.arch == "amie_anp" and cfg.use_jepa:
        with torch.no_grad():
            ema_sta = model.station_table().detach().clone()

    opt = torch.optim.AdamW(model.parameters(), lr=lr, weight_decay=wd)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, T_max=epochs, eta_min=lr * 0.05)

    n_params = model.deploy_parameter_count()
    print(f"[{name}] arch={cfg.arch} d={cfg.d_model} loops={cfg.n_loops} jepa={cfg.use_jepa} deploy_params={n_params:,} (~{n_params*2/1024:.1f} KiB FP16)", flush=True)

    best_val = float("inf")
    best_state = None
    history = []
    rng = np.random.RandomState(seed + 13)

    for ep in range(epochs):
        t0 = time.time()
        model.train()
        perm = rng.permutation(len(train_ex))
        tr_loss = 0.0
        tr_n = 0

        for s in range(0, len(train_ex), batch_size):
            idx = perm[s : s + batch_size]
            batch = collate_batch([train_ex[i] for i in idx], device)
            opt.zero_grad(set_to_none=True)
            out = model.forward_batch(
                batch["q_feat"],
                batch["q_origin_id"],
                batch["q_last_to_id"],
                batch["mem_feat"],
                batch["mem_label_ids"],
                batch["mem_other_ids"],
                batch["rel_feat"],
                batch["mem_mask"],
                batch["same_line_all"],
                batch["origin_mask_id"],
            )
            targets = batch["targets"]
            hl = batch["hist_len"]
            b_idx = torch.arange(targets.size(0), device=device)

            # Cold-start upweighted NLL + deep supervision
            sw = torch.where(hl == 0, 2.5, torch.where(hl <= 5, 1.35, 1.0))
            sw = sw / sw.mean().clamp_min(1e-6)
            step_probs = out["step_probs"]
            if len(step_probs) > 1:
                rw = [2.0 ** t for t in range(len(step_probs))]
                rsum = sum(rw)
                loss = torch.zeros((), device=device)
                for w, sp in zip(rw, step_probs):
                    loss = loss + (w / rsum) * ((-torch.log(sp[b_idx, targets].clamp_min(1e-7))) * sw).mean()
            else:
                loss = ((-torch.log(out["probs"][b_idx, targets].clamp_min(1e-7))) * sw).mean()

            # Auxiliary global explore calibration
            p_g = out["p_global"][b_idx, targets].clamp_min(1e-7)
            gw = torch.where(hl <= 3, 0.25, 0.08)
            loss = loss + ((-torch.log(p_g)) * gw).mean()

            # OFFLINE-ONLY JEPA + LeJEPA-inspired SIGReg auxiliary objective!
            if "jepa_pred" in out and ema_sta is not None:
                pred_lat = F.normalize(out["jepa_pred"], dim=-1)
                tgt_lat = F.normalize(ema_sta[targets].detach(), dim=-1)
                jepa_loss = (1.0 - (pred_lat * tgt_lat).sum(dim=-1)).mean()
                reg_loss = sigreg_isotropic_loss(out["h_norm"])
                loss = loss + 0.15 * jepa_loss + 0.04 * reg_loss

            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            opt.step()

            if ema_sta is not None:
                with torch.no_grad():
                    cur_sta = model.station_table().detach()
                    ema_sta.mul_(0.985).add_(cur_sta, alpha=0.015)

            bs = targets.size(0)
            tr_loss += float(loss.item()) * bs
            tr_n += bs

        sched.step()
        # Validate
        model.eval()
        v_loss = 0.0
        v_t1 = v_t3 = v_n = 0
        with torch.no_grad():
            for s in range(0, len(val_ex), batch_size * 2):
                batch = collate_batch(val_ex[s : s + batch_size * 2], device)
                out = model.forward_batch(
                    batch["q_feat"], batch["q_origin_id"], batch["q_last_to_id"],
                    batch["mem_feat"], batch["mem_label_ids"], batch["mem_other_ids"],
                    batch["rel_feat"], batch["mem_mask"], batch["same_line_all"], batch["origin_mask_id"],
                )
                probs = out["probs"]
                targets = batch["targets"]
                B = targets.size(0)
                b_idx = torch.arange(B, device=device)
                v_loss += float((-torch.log(probs[b_idx, targets].clamp_min(1e-7))).sum().item())
                top3 = torch.topk(probs, k=3, dim=-1).indices
                v_t1 += int((top3[:, 0] == targets).sum().item())
                v_t3 += int((top3 == targets.unsqueeze(1)).any(dim=1).sum().item())
                v_n += B
        vl = v_loss / max(1, v_n)
        rec = {
            "epoch": ep + 1,
            "train_loss": round(tr_loss / max(1, tr_n), 4),
            "val_loss": round(vl, 4),
            "val_top1": round(v_t1 / max(1, v_n), 4),
            "val_top3": round(v_t3 / max(1, v_n), 4),
            "sec": round(time.time() - t0, 1),
        }
        history.append(rec)
        print(f"  [{name}] ep={ep+1:02d}/{epochs} tr={rec['train_loss']:.4f} val={vl:.4f} t1={rec['val_top1']:.3f} t3={rec['val_top3']:.3f} ({rec['sec']}s)", flush=True)
        if vl < best_val:
            best_val = vl
            best_state = copy.deepcopy(model.state_dict())

    model.load_state_dict(best_state)
    out_dir.mkdir(parents=True, exist_ok=True)
    torch.save({"name": name, "config": cfg.__dict__, "model_state": best_state, "best_val": best_val, "history": history, "deploy_params": n_params}, out_dir / f"{name}.pt")
    return model, {"name": name, "deploy_params": n_params, "best_val_loss": round(best_val, 4), "history": history}


@torch.no_grad()
def evaluate_paradigm(
    name: str,
    mode: str,
    model: Optional[nn.Module],
    seqs: List[Tuple[str, int, List[Tuple[int, int, int]]]],
    graph: Dict[str, object],
    p_cond: np.ndarray,
    p_margin: np.ndarray,
    device: torch.device,
) -> Dict[str, object]:
    """
    Evaluate any paradigm fairly with exact online prequential protocol:
      - 'rule': historyPolicy + cold-start hubs
      - 'bayes_episodic': Hierarchical Dirichlet-Multinomial + Flashback Fast Path
      - 'neural_only': Pure gradient-free neural forward (GRU-Flashback or AMIE-ANP)
      - 'amie_hybrid': Dynamic Compute Routed (Bayes-Episodic Fast Path -> Uncertainty Gate ->
                       Neural Deep Path -> Fixed-Share Calibrated Expert Fusion)
    """
    n_sta = graph["n_stations"]
    line_masks = graph["line_masks"]
    station_prior = graph["station_prior"]
    tracker = MetricsTracker()
    fast_exits = 0
    total_steps = 0
    lat_fast_us = []
    lat_neural_us = []

    if model is not None:
        model.eval()

    for arch, uid, seq in seqs:
        past: List[Tuple[int, int, int]] = []
        visited = set()
        bayes = HierarchicalBayesEpisodicEngine(p_cond, p_margin, line_masks)
        # Fixed-Share online expert weights over [bayes_episodic, neural_amie]
        w_exp = np.array([0.45, 0.55], dtype=np.float64)

        for step, (frm, to, t_ms) in enumerate(seq):
            n_hist = len(past)
            unseen = to not in visited
            total_steps += 1

            if mode == "rule":
                sc = history_rule_scores(past, frm, t_ms, n_sta, line_masks, station_prior)
                mx = np.max(sc)
                ex = np.exp(np.clip((sc - mx) * 0.5, -30, 0))
                probs = (ex / np.sum(ex)).astype(np.float32)
            else:
                t0 = time.perf_counter()
                b_out = bayes.predict(past, frm, t_ms)
                b_us = (time.perf_counter() - t0) * 1e6
                p_b = b_out["probs"]

                if mode == "bayes_episodic":
                    probs = p_b
                    fast_exits += 1
                    lat_fast_us.append(b_us)
                elif mode == "amie_hybrid" and b_out["fast_exit"]:
                    # Dynamic Compute Routing EARLY EXIT on confident Fast Path!
                    probs = p_b
                    fast_exits += 1
                    lat_fast_us.append(b_us)
                else:
                    # Neural Deep Path (Gradient-Free Meta-ANP / GRU!)
                    assert model is not None
                    t1 = time.perf_counter()
                    ex = extract_example_features(past, frm, t_ms, line_masks)
                    m = len(ex["mem_label_ids"])
                    out = model.forward_batch(
                        torch.from_numpy(ex["q_feat"]).unsqueeze(0).to(device),
                        torch.tensor([ex["q_origin_id"]], dtype=torch.long, device=device),
                        torch.tensor([ex["q_last_to_id"]], dtype=torch.long, device=device),
                        torch.from_numpy(ex["mem_feat"]).unsqueeze(0).to(device),
                        torch.from_numpy(ex["mem_label_ids"]).unsqueeze(0).to(device),
                        torch.from_numpy(ex["mem_other_ids"]).unsqueeze(0).to(device),
                        torch.from_numpy(ex["rel_feat"]).unsqueeze(0).to(device),
                        torch.ones((1, m), dtype=torch.bool, device=device),
                        torch.from_numpy(ex["same_line_all"]).unsqueeze(0).to(device),
                        torch.tensor([ex["origin_mask_id"]], dtype=torch.long, device=device),
                    )
                    p_n = out["probs"][0].cpu().numpy()
                    lat_neural_us.append((time.perf_counter() - t1) * 1e6)

                    if mode == "neural_only":
                        probs = p_n
                    else:
                        # Fixed-Share calibrated probability-level fusion of Bayes-Episodic + Neural AMIE
                        probs = (w_exp[0] * p_b + w_exp[1] * p_n).astype(np.float32)
                        # Online Fixed-Share update using true log-loss (strictly after prediction!)
                        lb = -math.log(max(1e-5, float(p_b[to])))
                        ln = -math.log(max(1e-5, float(p_n[to])))
                        w_new = w_exp * np.exp(-0.35 * np.array([min(lb, 6.0), min(ln, 6.0)]))
                        w_new /= np.sum(w_new)
                        w_exp = 0.94 * w_new + 0.06 * 0.5

                prev = past[0] if past else None
                bayes.update(frm, to, t_ms, prev, pred_probs=probs)

            tracker.record(probs, to, n_hist, unseen, arch)
            visited.add(frm)
            visited.add(to)
            past.insert(0, (frm, to, t_ms))
            if len(past) > 96:
                past.pop()

    summary = tracker.summary()
    summary["risk_coverage"] = compute_risk_coverage(tracker.conf_hits)
    summary["fast_exit_rate"] = round(fast_exits / max(1, total_steps), 4)
    summary["py_fast_p50_us"] = round(float(np.median(lat_fast_us)), 1) if lat_fast_us else 0.0
    summary["py_neural_p50_us"] = round(float(np.median(lat_neural_us)), 1) if lat_neural_us else 0.0
    return summary


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--train-users", type=int, default=1200)
    ap.add_argument("--val-users", type=int, default=180)
    ap.add_argument("--eval-users", type=int, default=80)
    ap.add_argument("--epochs", type=int, default=8)
    ap.add_argument("--out-dir", default="ml/reports/amie_arena")
    args = ap.parse_args()

    device = torch.device("cpu")
    repo_root = Path(__file__).resolve().parents[1]
    out_dir = Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    ckpt_dir = Path("ml/checkpoints/amie_arena")

    graph = load_metro_graph(repo_root)
    p_cond, p_margin = build_global_prior_matrix(graph)

    train_seqs = build_split_sequences(graph, 10000, args.train_users, seq_len=80)
    val_seqs = build_split_sequences(graph, 20000, args.val_users, seq_len=80)
    dev_seqs = build_split_sequences(graph, 30000, args.eval_users, seq_len=100)

    train_ex = build_pretrain_examples(train_seqs, graph["line_masks"], max_per_user=40, seed=2027)
    val_ex = build_pretrain_examples(val_seqs, graph["line_masks"], max_per_user=32, seed=2028)
    print(f"AMIE Arena: train_ex={len(train_ex)} val_ex={len(val_ex)} dev_users={len(dev_seqs)}", flush=True)

    results = {}

    # 1. Non-neural baselines
    for name, mode in [("01_rule", "rule"), ("02_bayes_episodic", "bayes_episodic")]:
        r = evaluate_paradigm(name, mode, None, dev_seqs, graph, p_cond, p_margin, device)
        results[name] = {"deploy_params": 0, "eval": r}
        print_row(name, 0, r)

    # 2. Competing Neural Architectures + JEPA Ablation + Scale Pareto
    candidates = [
        ("03_gru_flashback_60k", AMIEConfig(arch="gru_flashback", d_model=48, n_heads=4, ff_dim=96, n_loops=1, use_jepa=False), 2.5e-3, 4e-2),
        ("04_amie_anp_nojepa_60k", AMIEConfig(arch="amie_anp", d_model=48, n_heads=4, ff_dim=96, n_loops=2, use_jepa=False), 2.5e-3, 4e-2),
        ("05_amie_anp_jepa_60k", AMIEConfig(arch="amie_anp", d_model=48, n_heads=4, ff_dim=96, n_loops=2, use_jepa=True), 2.5e-3, 4e-2),
        ("06_amie_anp_jepa_200k", AMIEConfig(arch="amie_anp", d_model=96, n_heads=4, ff_dim=192, n_loops=2, use_jepa=True, dropout=0.18), 2.0e-3, 5e-2),
        ("07_amie_anp_jepa_450k", AMIEConfig(arch="amie_anp", d_model=144, n_heads=6, ff_dim=288, n_loops=2, use_jepa=True, dropout=0.20), 1.6e-3, 6e-2),
    ]

    trained_models = {}
    for name, cfg, lr, wd in candidates:
        model, train_info = train_amie_candidate(name, cfg, graph, train_ex, val_ex, args.epochs, 128, lr, wd, ckpt_dir, device)
        trained_models[name] = (model, train_info)
        r_pure = evaluate_paradigm(name, "neural_only", model, dev_seqs, graph, p_cond, p_margin, device)
        results[name] = {"deploy_params": train_info["deploy_params"], "train": train_info, "eval": r_pure}
        print_row(name, train_info["deploy_params"], r_pure)

        # Also evaluate Dynamic-Routed AMIE Hybrid for every AMIE-ANP scale!
        if cfg.arch == "amie_anp":
            h_name = name + "_HYBRID"
            r_hyb = evaluate_paradigm(h_name, "amie_hybrid", model, dev_seqs, graph, p_cond, p_margin, device)
            results[h_name] = {"deploy_params": train_info["deploy_params"], "eval": r_hyb}
            print_row(h_name, train_info["deploy_params"], r_hyb)

    (out_dir / "arena_dev_results.json").write_text(json.dumps(results, indent=2, ensure_ascii=False))
    print(f"Saved complete AMIE Arena report -> {out_dir / 'arena_dev_results.json'}", flush=True)


def print_row(name: str, params: int, r: Dict[str, object]):
    rc = r["risk_coverage"]
    h = " ".join(f"N{k}:{v['top1']:.2f}" for k, v in r["by_history"].items())
    drift_t1 = r["by_archetype"].get("drift_relocator", {}).get("top1", 0.0)
    print(
        f"RESULT [{name:28s}] p={params:7,d} | T1={r['top1']:.4f} T3={r['top3']:.4f} T5={r['top5']:.4f} MRR={r['mrr']:.4f} "
        f"| Brier={r['brier']:.4f} ECE={r['ece5']:.4f} AURC={rc['aurc']:.4f} Util(All/Sel)={rc['utility_always']:+.3f}/{rc['utility_selective']:+.3f} (abs={rc['abstain_rate']:.0%}) "
        f"| Err@20={r['first20_avg_errs_per_user']:.2f} UnseenT1/T3/T5={r['unseen_top1']:.3f}/{r['unseen_top3']:.3f}/{r['unseen_top5']:.3f} Drift={drift_t1:.3f} FastExit={r['fast_exit_rate']:.0%}\n"
        f"   Hist: {h}",
        flush=True,
    )


if __name__ == "__main__":
    main()
