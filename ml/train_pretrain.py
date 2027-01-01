#!/usr/bin/env python3
"""
Reproducible PyTorch Pretraining Pipeline for Trip Transformer V3.

Features:
  - Strictly isolated seed partitions (Train 10000+, Val 20000+, Dev/Held-Out untouched!)
  - Multi-scale & architectural ablation support (tiny/base/wide, loops 1/2/3, graph/ptr flags)
  - Deep supervision across recurrent loop steps + auxiliary global/pointer balance
  - Checkpoint saving, best-val tracking, and full --resume support
  - JSON experiment log for reproducible reporting
"""

from __future__ import annotations

import argparse
import json
import math
import time
from pathlib import Path
from typing import Dict, List, Tuple

import numpy as np
import torch
import torch.nn as nn

from data_gen import build_split_sequences
from features_v3 import MAX_MEM_WINDOW, MEM_FEAT_DIM, NONE_STATION, QUERY_FEAT_DIM, REL_BIAS_DIM, extract_example_features
from graph_features import load_metro_graph
from model_v3 import TripTransformerV3, V3Config


def build_pretrain_examples(
    sequences: List[Tuple[str, int, List[Tuple[int, int, int]]]],
    line_masks: np.ndarray,
    max_per_user: int = 48,
    seed: int = 42,
) -> List[Dict[str, object]]:
    """
    Sample causal (prefix -> next origin / next destination) training examples across
    ALL history lengths (including N=0, 1, 2, 3, 5, 8, ... 95) so the foundation model
    explicitly masters zero-history, cold-start, few-shot, and mature regimes!
    """
    rng = np.random.RandomState(seed)
    examples: List[Dict[str, object]] = []
    for arch, uid, seq in sequences:
        L = len(seq)
        if L < 2:
            continue
        # Always include early cold-start steps (0..11) + stratified later steps!
        early = list(range(min(L, 12)))
        later_pool = list(range(12, L))
        if len(later_pool) > max(0, max_per_user - len(early)):
            later = sorted(rng.choice(later_pool, size=max_per_user - len(early), replace=False).tolist())
        else:
            later = later_pool
        chosen_steps = early + later

        for step in chosen_steps:
            # Strict causal prefix newest-first
            past = list(reversed(seq[max(0, step - 96) : step]))
            frm, to, t_ms = seq[step]
            # Destination prediction (always valid, including step == 0!)
            ex_to = extract_example_features(past, frm, t_ms, line_masks)
            ex_to["target"] = int(to)
            ex_to["is_origin"] = 0
            ex_to["hist_len"] = len(past)
            examples.append(ex_to)

            # Origin prediction (include ~50% of steps, always including cold-start)
            if step < 8 or (step % 2 == 0):
                ex_from = extract_example_features(past, None, t_ms, line_masks)
                ex_from["target"] = int(frm)
                ex_from["is_origin"] = 1
                ex_from["hist_len"] = len(past)
                examples.append(ex_from)
    return examples


def collate_batch(batch: List[Dict[str, object]], device: torch.device) -> Dict[str, torch.Tensor]:
    B = len(batch)
    max_m = max((len(ex["mem_label_ids"]) for ex in batch), default=0)

    q_feat = np.stack([ex["q_feat"] for ex in batch], axis=0)
    q_origin_id = np.array([ex["q_origin_id"] for ex in batch], dtype=np.int64)
    q_last_to_id = np.array([ex["q_last_to_id"] for ex in batch], dtype=np.int64)
    same_line_all = np.stack([ex["same_line_all"] for ex in batch], axis=0)
    origin_mask_id = np.array([ex["origin_mask_id"] for ex in batch], dtype=np.int64)
    targets = np.array([ex["target"] for ex in batch], dtype=np.int64)
    hist_len = np.array([ex["hist_len"] for ex in batch], dtype=np.int64)

    mem_feat = np.zeros((B, max_m, MEM_FEAT_DIM), dtype=np.float32)
    mem_label_ids = np.full((B, max_m), NONE_STATION, dtype=np.int64)
    mem_other_ids = np.full((B, max_m), NONE_STATION, dtype=np.int64)
    rel_feat = np.zeros((B, max_m, REL_BIAS_DIM), dtype=np.float32)
    mem_mask = np.zeros((B, max_m), dtype=bool)

    for i, ex in enumerate(batch):
        m = len(ex["mem_label_ids"])
        if m > 0:
            mem_feat[i, :m] = ex["mem_feat"]
            mem_label_ids[i, :m] = ex["mem_label_ids"]
            mem_other_ids[i, :m] = ex["mem_other_ids"]
            rel_feat[i, :m] = ex["rel_feat"]
            mem_mask[i, :m] = True

    return {
        "q_feat": torch.from_numpy(q_feat).to(device),
        "q_origin_id": torch.from_numpy(q_origin_id).to(device),
        "q_last_to_id": torch.from_numpy(q_last_to_id).to(device),
        "mem_feat": torch.from_numpy(mem_feat).to(device),
        "mem_label_ids": torch.from_numpy(mem_label_ids).to(device),
        "mem_other_ids": torch.from_numpy(mem_other_ids).to(device),
        "rel_feat": torch.from_numpy(rel_feat).to(device),
        "mem_mask": torch.from_numpy(mem_mask).to(device),
        "same_line_all": torch.from_numpy(same_line_all).to(device),
        "origin_mask_id": torch.from_numpy(origin_mask_id).to(device),
        "targets": torch.from_numpy(targets).to(device),
        "hist_len": torch.from_numpy(hist_len).to(device),
    }


def compute_loss(out: Dict[str, torch.Tensor], targets: torch.Tensor, hist_len: torch.Tensor, deep_sup: bool) -> torch.Tensor:
    b_idx = torch.arange(targets.size(0), device=targets.device)
    # Upweight zero-history & early cold-start samples so global 415-station foundation sharpens!
    sample_w = torch.where(hist_len == 0, 2.5, torch.where(hist_len <= 5, 1.35, 1.0))
    w_norm = sample_w / sample_w.mean().clamp_min(1e-6)

    step_probs = out["step_probs"]
    if deep_sup and len(step_probs) > 1:
        raw_w = [2.0 ** t for t in range(len(step_probs))]
        sw = sum(raw_w)
        loss = torch.zeros((), device=targets.device)
        for w, sp in zip(raw_w, step_probs):
            p_y = sp[b_idx, targets].clamp_min(1e-7)
            loss = loss + (w / sw) * ((-torch.log(p_y)) * w_norm).mean()
    else:
        p_y = out["probs"][b_idx, targets].clamp_min(1e-7)
        loss = ((-torch.log(p_y)) * w_norm).mean()

    # Auxiliary supervision on Global Head (stronger for cold-start) for unseen-station recall
    p_g = out["p_global"][b_idx, targets].clamp_min(1e-7)
    g_w = torch.where(hist_len <= 3, 0.25, 0.10)
    loss = loss + ((-torch.log(p_g)) * g_w).mean()
    return loss


@torch.no_grad()
def evaluate_split(model: TripTransformerV3, examples: List[Dict[str, object]], batch_size: int, device: torch.device) -> Dict[str, float]:
    model.eval()
    total = 0
    loss_sum = 0.0
    top1 = top3 = top5 = 0
    mrr_sum = 0.0
    cold_n = cold_top1 = cold_top3 = 0
    zero_n = zero_top1 = zero_top3 = 0
    gate_sum = 0.0

    for start in range(0, len(examples), batch_size):
        batch = collate_batch(examples[start : start + batch_size], device)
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
        probs = out["probs"]
        targets = batch["targets"]
        B = targets.size(0)
        b_idx = torch.arange(B, device=device)
        p_y = probs[b_idx, targets].clamp_min(1e-7)
        loss_sum += float((-torch.log(p_y)).sum().item())
        gate_sum += float(out["copy_gate"].sum().item())

        # Ranks (descending)
        top5_idx = torch.topk(probs, k=5, dim=-1).indices
        hit1 = (top5_idx[:, 0] == targets)
        hit3 = (top5_idx[:, :3] == targets.unsqueeze(1)).any(dim=1)
        hit5 = (top5_idx == targets.unsqueeze(1)).any(dim=1)

        # Exact MRR
        higher = (probs > p_y.unsqueeze(1)).sum(dim=-1) + 1
        mrr_sum += float((1.0 / higher.float()).sum().item())

        top1 += int(hit1.sum().item())
        top3 += int(hit3.sum().item())
        top5 += int(hit5.sum().item())
        total += B

        hl = batch["hist_len"]
        z_mask = hl == 0
        if z_mask.any():
            zero_n += int(z_mask.sum().item())
            zero_top1 += int(hit1[z_mask].sum().item())
            zero_top3 += int(hit3[z_mask].sum().item())
        c_mask = hl <= 8
        if c_mask.any():
            cold_n += int(c_mask.sum().item())
            cold_top1 += int(hit1[c_mask].sum().item())
            cold_top3 += int(hit3[c_mask].sum().item())

    return {
        "n": total,
        "loss": loss_sum / max(1, total),
        "top1": top1 / max(1, total),
        "top3": top3 / max(1, total),
        "top5": top5 / max(1, total),
        "mrr": mrr_sum / max(1, total),
        "zero_top1": zero_top1 / max(1, zero_n),
        "zero_top3": zero_top3 / max(1, zero_n),
        "cold8_top1": cold_top1 / max(1, cold_n),
        "cold8_top3": cold_top3 / max(1, cold_n),
        "avg_gate": gate_sum / max(1, total),
    }


def main():
    ap = argparse.ArgumentParser(description="Pretrain Trip Transformer V3 Foundation Model")
    ap.add_argument("--name", default="v3_base")
    ap.add_argument("--d-model", type=int, default=48)
    ap.add_argument("--n-heads", type=int, default=4)
    ap.add_argument("--ff-dim", type=int, default=96)
    ap.add_argument("--n-loops", type=int, default=2)
    ap.add_argument("--no-graph", action="store_true")
    ap.add_argument("--no-pointer-gen", action="store_true")
    ap.add_argument("--no-deep-sup", action="store_true")
    ap.add_argument("--train-users", type=int, default=900)
    ap.add_argument("--val-users", type=int, default=150)
    ap.add_argument("--seq-len", type=int, default=80)
    ap.add_argument("--max-per-user", type=int, default=40)
    ap.add_argument("--epochs", type=int, default=16)
    ap.add_argument("--batch-size", type=int, default=128)
    ap.add_argument("--lr", type=float, default=2.5e-3)
    ap.add_argument("--weight-decay", type=float, default=4e-2)
    ap.add_argument("--dropout", type=float, default=0.15)
    ap.add_argument("--seed", type=int, default=2027)
    ap.add_argument("--out-dir", default="ml/checkpoints")
    ap.add_argument("--resume", default="", help="Path to checkpoint .pt to resume training")
    args = ap.parse_args()

    torch.manual_seed(args.seed)
    np.random.seed(args.seed)
    device = torch.device("cuda" if torch.cuda.is_available() else "cpu")

    repo_root = Path(__file__).resolve().parents[1]
    out_dir = Path(args.out_dir) / args.name
    out_dir.mkdir(parents=True, exist_ok=True)

    t0 = time.time()
    graph = load_metro_graph(repo_root)
    print(f"[{args.name}] Loaded SH Metro graph ({graph['n_stations']} stations) on {device}", flush=True)

    train_seqs = build_split_sequences(graph, seed_start=10000, n_users=args.train_users, seq_len=args.seq_len)
    val_seqs = build_split_sequences(graph, seed_start=20000, n_users=args.val_users, seq_len=args.seq_len)
    train_ex = build_pretrain_examples(train_seqs, graph["line_masks"], max_per_user=args.max_per_user, seed=args.seed)
    val_ex = build_pretrain_examples(val_seqs, graph["line_masks"], max_per_user=32, seed=args.seed + 1)
    print(
        f"[{args.name}] Examples built in {time.time()-t0:.1f}s: train={len(train_ex)} ({args.train_users} users), "
        f"val={len(val_ex)} ({args.val_users} users)",
        flush=True,
    )

    cfg = V3Config(
        n_stations=graph["n_stations"],
        graph_feat_dim=32,
        d_model=args.d_model,
        n_heads=args.n_heads,
        ff_dim=args.ff_dim,
        n_loops=args.n_loops,
        dropout=args.dropout,
        use_graph_features=not args.no_graph,
        use_pointer_gen=not args.no_pointer_gen,
        deep_supervision=not args.no_deep_sup,
    )
    model = TripTransformerV3(cfg, graph["graph_features"]).to(device)
    n_params = model.count_parameters()
    print(f"[{args.name}] Model params={n_params:,} (~{n_params*2/1024:.1f} KB FP16)", flush=True)

    optimizer = torch.optim.AdamW(model.parameters(), lr=args.lr, weight_decay=args.weight_decay)
    scheduler = torch.optim.lr_scheduler.CosineAnnealingLR(optimizer, T_max=args.epochs, eta_min=args.lr * 0.05)

    start_epoch = 0
    best_val_loss = float("inf")
    history = []

    if args.resume and Path(args.resume).exists():
        ckpt = torch.load(args.resume, map_location=device, weights_only=False)
        model.load_state_dict(ckpt["model_state"])
        optimizer.load_state_dict(ckpt["optimizer_state"])
        scheduler.load_state_dict(ckpt["scheduler_state"])
        start_epoch = ckpt["epoch"] + 1
        best_val_loss = ckpt.get("best_val_loss", float("inf"))
        history = ckpt.get("history", [])
        print(f"[{args.name}] Resumed from {args.resume} at epoch {start_epoch}", flush=True)

    rng = np.random.RandomState(args.seed + 99)
    for epoch in range(start_epoch, args.epochs):
        ep_t0 = time.time()
        model.train()
        perm = rng.permutation(len(train_ex))
        tr_loss_sum = 0.0
        tr_n = 0

        for start in range(0, len(train_ex), args.batch_size):
            idx = perm[start : start + args.batch_size]
            batch = collate_batch([train_ex[i] for i in idx], device)
            optimizer.zero_grad(set_to_none=True)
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
            loss = compute_loss(out, batch["targets"], batch["hist_len"], cfg.deep_supervision)
            loss.backward()
            nn.utils.clip_grad_norm_(model.parameters(), 1.0)
            optimizer.step()
            bs = batch["targets"].size(0)
            tr_loss_sum += float(loss.item()) * bs
            tr_n += bs

        scheduler.step()
        val_m = evaluate_split(model, val_ex, args.batch_size * 2, device)
        tr_loss = tr_loss_sum / max(1, tr_n)
        lr_now = scheduler.get_last_lr()[0]
        rec = {
            "epoch": epoch + 1,
            "train_loss": round(tr_loss, 5),
            "val_loss": round(val_m["loss"], 5),
            "val_top1": round(val_m["top1"], 5),
            "val_top3": round(val_m["top3"], 5),
            "val_top5": round(val_m["top5"], 5),
            "val_mrr": round(val_m["mrr"], 5),
            "val_zero_top1": round(val_m["zero_top1"], 5),
            "val_zero_top3": round(val_m["zero_top3"], 5),
            "val_cold8_top1": round(val_m["cold8_top1"], 5),
            "avg_gate": round(val_m["avg_gate"], 4),
            "lr": round(lr_now, 6),
            "sec": round(time.time() - ep_t0, 2),
        }
        history.append(rec)
        print(
            f"[{args.name}] ep={epoch+1:02d}/{args.epochs} tr={tr_loss:.4f} val={val_m['loss']:.4f} "
            f"top1={val_m['top1']:.3f} top3={val_m['top3']:.3f} mrr={val_m['mrr']:.3f} "
            f"z0={val_m['zero_top1']:.3f}/{val_m['zero_top3']:.3f} c8={val_m['cold8_top1']:.3f} "
            f"g={val_m['avg_gate']:.2f} ({rec['sec']:.1f}s)",
            flush=True,
        )

        ckpt_payload = {
            "name": args.name,
            "config": cfg.__dict__,
            "epoch": epoch,
            "best_val_loss": min(best_val_loss, val_m["loss"]),
            "model_state": model.state_dict(),
            "optimizer_state": optimizer.state_dict(),
            "scheduler_state": scheduler.state_dict(),
            "history": history,
            "n_params": n_params,
        }
        torch.save(ckpt_payload, out_dir / "last.pt")
        if val_m["loss"] < best_val_loss:
            best_val_loss = val_m["loss"]
            torch.save(ckpt_payload, out_dir / "best.pt")

    (out_dir / "train_log.json").write_text(json.dumps({"config": cfg.__dict__, "n_params": n_params, "history": history}, indent=2))
    print(f"[{args.name}] Done! Best val_loss={best_val_loss:.5f} saved to {out_dir / 'best.pt'}", flush=True)


if __name__ == "__main__":
    main()
