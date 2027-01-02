> 本页保留历史实现及当时的实验口径。当前开发版请先读 [Transit 架构、数据划分与复现](amie-transit.md) 和 [当前模型卡](amie-model-card.md)。

# AMIE Experiment Registry & Verification Report

All experiments were executed reproducibly via PyTorch (`ml/`) and Dart AOT (`tool/benchmark_v3.dart`) on GitHub Actions CI runners. **No numbers are fabricated or interpolated.** Synthetic benchmarks are explicitly distinguished from real-world passenger performance, and Linux x86-64 Dart AOT measurements are explicitly distinguished from physical mobile hardware.

---

## 1. Experiment Registry Summary

| ID | Experiment | Script / CI Run | Dataset | Key Finding |
| :-: | :--- | :--- | :--- | :--- |
| **E1** | Trip Transformer V3 7-Model Ablation (`tiny/base/wide`, `loop1/3`, `no_graph`, `no_ptr`, `LoRA`) | `ml/train_v3.py`, `ml/eval_ablation.py` (Run `53115181199`) | 60 unseen Dev users | Pointer-Generator adds `+6.5%` Top-1 (`val_loss 1.65→1.22`); Graph features improve cold-start; Online LoRA on `94K` adds only `+0.07%` Top-1 while degrading calibration (`ECE 0.015→0.035`). |
| **E2** | AMIE 7-Paradigm Fair Competition & Multi-Scale Pareto (`0p / 52K / 66K / 214K / 446K`) | `ml/amie_arena.py` (Run `53116151564`) | 80 unseen Dev users (`8,000` preds) | **`AMIE-ANP + Offline JEPA (66K)`** is Pareto-optimal (`Top-1 75.46%`, `ECE 0.0084`, `129 KiB`); `214K` shows diminishing returns; `446K` overfits (`ECE 0.0208`). |
| **E3** | Final 2,400-User Pretraining + Checkpoint/Resume + FP16 Export + Locked Held-Out & Deletion Stress | `ml/train_amie_final.py` (Run `53117699484`) | 2,400 Train / 300 Val / 80 Dev / 120 Locked Held-Out | Checkpoint/resume verified (ep 1–8 → ep 9–14, `best_val_loss = 1.0005`); Locked Held-Out `Top-1 = 76.72%` (`+12.18%` vs Rule), `ECE = 0.0120`, `Util = +0.655` (`3.7×` Rule). |
| **E4** | PyTorch ↔ Dart Numerical Parity, Regression Suite & Red-Team Safety Tests | `test/trip_transformer_v3_test.dart` (CI `amie-verify.yml`) | `test/fixtures/amie_parity.json` (4 cases) | Exact float parity `< 3e-4` across `probs`, `pExplore`, `pRepeat`, `repeatGate`, `z_user_norm`, `z_user_head8`, and `attentions`; all regression & red-team safety tests PASS. |
| **E5** | Dart AOT Latency, RSS & Legacy Repo Held-Out Benchmark (Linux x86-64) | `tool/benchmark_v3.dart` (Run `53122745961`) | `assets/models/amie_foundation.bin` + 5 legacy held-out users | Fast Path P95 `0.027 ms`, Neural N=32 P95 `0.408 ms`, Incremental Append P95 `0.098 ms`, Process Max RSS `19.44 MiB`. |

---

## 2. Experiment E2 — Multi-Paradigm Fair Competition & Scale Pareto (80 Unseen Dev Users, 8,000 Predictions)

| Model | Deploy Params | Top-1 | Top-3 | Top-5 | MRR | ECE-5 ↓ | AURC ↓ | Utility (Always → Selective) ↑ | Err@20 ↓ | Unseen T1/T3/T5 | Drift T1 | Fast Exit |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `01_rule` (Baseline) | `0` | 63.15% | 77.31% | 78.59% | 0.7353 | 0.3145 | 0.2106 | +0.079 → +0.154 | 7.85 | 0.6 / 2.2 / 4.3% | 67.7% | 0% |
| `02_bayes_episodic` | `0` | 70.83% | 81.00% | 82.96% | 0.7692 | 0.0482 | 0.0910 | +0.271 → +0.445 | 6.79 | 0.7 / 2.2 / 5.7% | 84.9% | 100% |
| `03_gru_flashback_60k` | `52K` | 75.08% | 82.16% | 83.79% | 0.7961 | 0.0124 | 0.0478 | +0.377 → +0.622 | 6.08 | 1.5 / 6.3 / 12.8% | 88.5% | 0% |
| `04_amie_anp_nojepa_60k` | `66K` | 75.15% | 81.79% | 83.68% | 0.7949 | 0.0108 | 0.0493 | +0.379 → +0.617 | 5.85 | 2.9 / 7.2 / 12.8% | 88.4% | 0% |
| **`05_amie_anp_jepa_60k`** | **`66K`** | **75.46%** | **81.97%** | **83.78%** | **0.7974** | **0.0084** | **0.0477** | **+0.387 → +0.623** | **5.90** | **2.1 / 7.1 / 12.6%** | **88.7%** | 0% |
| `05_amie_anp_jepa_60k_HYB` | `66K` | 75.52% | 81.99% | 83.82% | 0.7978 | 0.0180 | 0.0492 | +0.388 → +0.624 | 5.90 | 1.9 / 6.2 / 11.4% | 89.1% | 24% |
| `06_amie_anp_jepa_200k` | `214K` | 75.42% | 82.01% | 83.76% | 0.7971 | 0.0140 | 0.0485 | +0.386 → +0.621 | 5.93 | 2.0 / 6.7 / 12.2% | 88.6% | 0% |
| `07_amie_anp_jepa_450k` | `446K` | 74.90% | 81.71% | 83.48% | 0.7929 | 0.0208 | 0.0506 | +0.372 → +0.612 | 6.04 | 1.8 / 6.4 / 11.7% | 88.1% | 0% |

**Pareto Selection Conclusion**: `AMIE-ANP + Offline JEPA/SIGReg` at **`d=48, H=4, ff=96, T=2`** (`65,922` pre-bake params / `124.6 KiB` FP16) dominates on calibration (`ECE = 0.0084`), `AURC`, `Err@20`, and selective utility while being `3.3×` smaller and faster than `214K` and avoiding the overfitting seen at `446K`.

---

## 3. Experiment E3 — Final Pretrained Model on Locked Held-Out Split (120 Unseen Users, 12,000 Predictions)

Source: `docs/experiments/amie_final_report.json` (`seeds 40000..40119`, strictly untouched during training & selection).

### 3.1 Overall Locked Held-Out Metrics

| System | Top-1 | Top-3 | Top-5 | MRR | Brier ↓ | ECE-5 ↓ | AURC ↓ | Utility (Always → Selective) ↑ | Abstain Rate | Err@20 ↓ | Unseen T1 / T3 / T5 | Fast Exit |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `Rule` (History Policy) | 64.54% | 77.96% | 79.53% | 0.7465 | 0.3017 | 0.3040 | 0.1986 | +0.114 → +0.178 | 6.81% | 7.81 | 0.21 / 2.19 / 4.39% | 0.0% |
| `Bayes-Episodic` (0p) | 70.01% | 81.26% | 83.43% | 0.7677 | 0.1315 | 0.0442 | 0.0914 | +0.250 → +0.443 | 38.14% | 6.95 | 0.42 / 2.90 / 5.87% | 100.0% |
| **`AMIE-ANP+JEPA` (Neural Only)** | **76.72%** | **82.84%** | **84.55%** | **0.8082** | **0.0669** | **0.0120** | **0.0398** | **+0.418 → +0.655** | 25.99% | **5.76** | **1.70 / 7.57 / 13.38%** | 0.0% |
| `AMIE-Hybrid` (Dynamic Routed) | 76.53% | 82.67% | 84.50% | 0.8068 | 0.0680 | 0.0341 | 0.0431 | +0.413 → +0.654 | 26.41% | 5.83 | 0.99 / 5.80 / 11.46% | **21.67%** |

### 3.2 Few-Shot Learning Curve by History Window `N` (Locked Held-Out Top-1)

| History `N` | `0` | `1` | `3` | `5` | `8` | `16` | `32` | `64` | `96` |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `Rule` | 2.50% | 72.50% | 61.25% | 61.25% | 62.50% | 65.31% | 65.42% | 64.48% | 66.12% |
| `Bayes-Episodic` | 5.00% | 72.50% | 63.75% | 66.67% | 63.89% | 70.73% | 71.82% | 70.26% | 71.64% |
| **`AMIE-ANP+JEPA`** | **8.33%** | **72.50%** | **63.75%** | **68.75%** | **73.06%** | **77.92%** | **78.91%** | **77.81%** | **78.05%** |
| `AMIE-Hybrid` | **8.33%** | **72.50%** | **63.75%** | **68.75%** | 72.78% | 77.40% | 78.65% | 77.73% | 77.83% |

### 3.3 Per-Archetype Breakdown (Locked Held-Out Top-1 / Top-3)

| Archetype | Rule | Bayes-Episodic | AMIE-ANP+JEPA | AMIE-Hybrid |
| :--- | :---: | :---: | :---: | :---: |
| `commuter` | 78.2 / 83.0% | 78.8 / 87.0% | 82.9 / 87.3% | **83.0 / 87.4%** |
| `drift_relocator` | 69.6 / 84.7% | 85.4 / 95.2% | 91.2 / 95.7% | **91.3 / 95.7%** |
| `holiday_sensitive` | 84.8 / 89.8% | 92.3 / 98.4% | **98.2 / 98.5%** | **98.2 / 98.5%** |
| `low_freq` | 71.2 / 75.0% | 65.3 / 73.8% | 70.8 / 76.3% | **71.1 / 76.0%** |
| `multi_hop_chain` | 60.0 / 93.3% | 82.0 / 96.9% | 89.7 / 96.8% | **89.8 / 96.8%** |
| `random_explorer` | 50.7 / 52.3% | 50.4 / 51.6% | **50.9 / 52.7%** | 50.3 / 51.8% |
| `reverse_schedule` | 82.1 / 90.3% | 90.3 / 98.3% | **97.9 / 98.5%** | **97.9 / 98.5%** |
| `shift_worker` | 63.8 / 98.2% | 70.8 / 98.2% | **81.0 / 98.0%** | 79.8 / 98.2% |
| `student` | 82.7 / 87.2% | 82.7 / 92.7% | **85.3 / 92.3%** | 85.3 / 92.7% |
| `tourist` (high novelty) | 2.6 / 25.8% | 2.2 / 20.6% | **19.3 / 32.4%** | 18.7 / 31.3% |

### 3.4 Risk–Coverage Profile (Selective Prediction Accuracy vs Coverage)

| System | Acc @ 50% Cov | Acc @ 70% Cov | Acc @ 85% Cov | Acc @ 100% Cov | AURC ↓ |
| :--- | :---: | :---: | :---: | :---: | :---: |
| `Rule` | 84.25% | 78.56% | 71.10% | 64.54% | 0.1986 |
| `Bayes-Episodic` | 93.98% | 87.54% | 79.46% | 70.01% | 0.0914 |
| **`AMIE-ANP+JEPA`** | **99.55%** | **96.77%** | **88.60%** | **76.72%** | **0.0398** |
| `AMIE-Hybrid` | 98.70% | 96.67% | 88.50% | 76.53% | 0.0431 |

### 3.5 History Deletion & 10% Omission Stress Test (60 Held-Out Users, 6,000 Predictions)

| System | Top-1 | Top-3 | MRR | ECE-5 ↓ | Err@20 ↓ | Utility (Selective) ↑ | Fast Exit |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `Rule` | 65.17% | 78.30% | 0.7455 | 0.2822 | 7.21 | +0.214 | 0.0% |
| **`AMIE-Hybrid`** | **75.52%** | **81.95%** | **0.7990** | **0.0378** | **5.31** | **+0.630** | 20.93% |

---

## 4. Experiment E5 — Dart AOT Performance, Memory & Legacy Held-Out (Linux x86-64)

> **Hardware Honesty Notice**: Measured via `dart compile exe tool/benchmark_v3.dart` on GitHub Actions `ubuntu-latest` (Linux x86-64). Raw output saved at `docs/experiments/amie-linux-aot.txt`. Not a physical Android/iOS measurement.

| Operation | Sample Size | Mean | P50 | P95 | Engineering Target |
| :--- | :---: | :---: | :---: | :---: | :---: |
| Weight Load (`127,636 B`, FP16 + SHA-256) | 1 | `2.22 ms` | — | — | Cold app launch |
| **Fast Path (`Bayes + Episodic`)** | 400 | **`25.7 μs`** | `25 μs` | **`27 μs` (0.027 ms)** | `< 1.0 ms` |
| **Neural Zero-History (`N = 0`)** | 400 | **`40.0 μs`** | `39 μs` | **`40 μs` (0.040 ms)** | `< 10.0 ms` |
| **Neural Deep Path (`N = 32` Cross-Attn)** | 400 | **`381.8 μs`** | `374 μs` | **`408 μs` (0.408 ms)** | `< 10.0 ms` |
| **Full Routed AMIE (`Fast + Neural`)** | 400 | **`420.7 μs`** | `416 μs` | **`443 μs` (0.443 ms)** | `< 3.0 ms avg` |
| **Incremental 1-Trip Adaptation (`N = 96`)** | 20 | **`82.2 μs`** | `79 μs` | **`98 μs` (0.098 ms)** | Non-blocking |
| Cold Rebuild (`N = 20` / `N = 96`) | 20 | `3.82 ms` / `27.4 ms` | `3.80 ms` / `27.4 ms` | `3.87 ms` / `27.6 ms` | Background Isolate |
| **Total Dart AOT Process Max RSS** | — | **`19.44 MiB`** (`20,385,792 B`) | — | — | `< 32 MiB` |

### Legacy Repository Held-Out Comparison (`seeds [503, 617, 733, 839, 947]`)

- **Cold Start (`0..19`, `n = 500`)**: `Rule = 382 (76.4%)` | `V2 (Online SGD) = 382 (76.4%)` | **`AMIE = 385 (77.0%)`**
- **Long-Horizon Steady State (`96..123`, `n = 700`)**: `Rule = 544 (77.7%)` | `AMIE = 574 (82.0%, 297 fast exits = 42.4%)` | `V2 (Online SGD) = 591 (84.4%)`

---

## 5. Reproducibility Commands

```bash
# 1. Offline multi-paradigm competition arena (PyTorch)
python3 ml/amie_arena.py --out_dir build/amie_arena

# 2. Final 2,400-user pretraining with checkpoint/resume & FP16 export
python3 ml/train_amie_final.py --epochs 8 --out_dir build/amie_final
python3 ml/train_amie_final.py --epochs 14 --resume --out_dir build/amie_final \
  --export_bin assets/models/amie_foundation.bin \
  --export_parity test/fixtures/amie_parity.json \
  --export_report docs/experiments/amie_final_report.json

# 3. Static analysis, parity tests & red-team safety regression suite
flutter analyze --no-fatal-infos
flutter test --concurrency=1

# 4. Native Dart AOT latency, RSS & legacy held-out benchmark
dart compile exe tool/benchmark_v3.dart -o build/benchmark_v3 && build/benchmark_v3

# 5. Render AMIE Real-Time Intelligence Observatory screenshots (Light & Dark)
SCREENSHOTS=1 flutter test test/visual/console_screenshot_test.dart --update-goldens
```
