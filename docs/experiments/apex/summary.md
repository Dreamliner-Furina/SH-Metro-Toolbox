# AMIE-Apex v4 Locked Benchmark & Ablation Summary

All metrics below are measured from **pure compiled Dart AOT binaries** replaying strictly causal (`u < t`) histories on ARM64 with zero archetype/seed/length leakage. Confidence intervals are 4,000-draw paired user-level bootstrap 95% CIs against frozen Codex `00c79ce` (`v00c79ce`).

## 1. Locked Test Benchmarks (Pure Dart AOT)

| Locked Split | Users / Queries | `Phase24` (`a90c7d9`) Top-1 / U5 / NLL | `v00c79ce` (Codex) Top-1 / U5 / NLL / ECE | **AMIE-Apex v4 (`v2.7.0`)** Top-1 / U5 / NLL / ECE | Δ vs `v00c79ce` (95% User Bootstrap CI) |
|---|---:|---|---|---|---|
| **`audit`** | 120 / 11,520 | 78.16% / 11.51% / 1.0378 | 79.55% / 14.64% / 0.9740 / 0.0113 | **79.73% / 14.93% / 0.9561 / 0.0146** | Top-1 `+0.18%` `[-0.03,+0.40]`, NLL **`-0.0178`** `[-0.0231,-0.0125]` |
| **`final`** | 120 / 12,000 | 77.97% / 11.82% / 1.0593 | 78.72% / 14.27% / 1.0307 / 0.0095 | **79.23% / 14.86% / 0.9796 / 0.0146** | Top-1 **`+0.51%`** `[+0.22,+0.80]`, NLL **`-0.0510`** `[-0.0600,-0.0422]` |
| **`decision`** | 120 / 11,520 | — | 79.28% / 14.38% / 0.9807 / 0.0046 | **79.55% / 14.11% / 0.9636 / 0.0113** | Top-1 `+0.27%` `[-0.03,+0.59]`, NLL **`-0.0171`** `[-0.0244,-0.0096]` |
| **`shift3`** (geographic & routine shift) | 120 / 5,112 | 54.23% / 0.93% / 2.5615 | 63.95% / 1.14% / 1.8202 / 0.0345 | **66.37% / 3.22% / 1.5902 / 0.0321** | Top-1 **`+2.43%`** `[+1.53,+3.33]`, U5 **`+2.08%` (2.8×)**, NLL **`-0.2300`** `[-0.2474,-0.2132]` |
| **`perturb2`** (clock/holiday/pause stress) | 120 / 6,581 | 73.12% / 0.37% / 1.5806 | 73.71% / 0.25% / 1.3762 / 0.0478 | **78.95% / 0.37% / 1.1900 / 0.0214** | Top-1 **`+5.24%`** `[+4.29,+6.27]`, NLL **`-0.1862`** `[-0.2119,-0.1618]`, ECE `2.2×` better |
| **`realworld_locked`** (6 realistic OOD regimes) | 156 / 13,728 | 71.80% / 2.07% / 1.6485 | 70.35% / 1.93% / 1.5356 / 0.0693 | **74.55% / 17.81% / 1.2392 / 0.0248** | Top-1 **`+4.20%`** `[+3.37,+5.03]`, U5 **`+15.88%` (9.2×)**, NLL **`-0.2964`** `[-0.3453,-0.2480]`, ECE `2.8×` better |
| **`zeroshot_ood`** (6 completely unseen regimes) | 120 / 9,600 | 67.19% / 2.99% / 1.9092 | 66.56% / 3.22% / 1.8728 / 0.0922 | **70.89% / 2.76% / 1.5406 / 0.0160** | Top-1 **`+4.32%`** `[+2.70,+6.01]`, NLL **`-0.3322`** `[-0.4358,-0.2338]`, ECE **`5.8×` better** |

## 2. Controlled Validation Progression (`0.35·val + 0.20·shift_val + 0.20·perturb_val + 0.25·realworld_val`)

| Stage / Model | Combined Val NLL | `val` NLL | `shift_val` NLL | `perturb_val` NLL | `realworld_val` NLL / U5 |
|---|---:|---:|---:|---:|---|
| Frozen `v00c79ce` (Codex) | `1.4216` | 1.0610 | 1.8951 | 1.4185 | 1.5498 / 2.60% |
| `E0_same_data` (v2, exact `00c79ce` data) | `1.4036` | 1.0690 | 1.7068 | 1.5567 | 1.5070 / 3.85% |
| `A1_no_set_attn` (ablation: no Set-Transformer) | `1.3031` | 1.0763 | 1.6936 | 1.2961 | 1.3138 / 14.97% |
| `E1_full_d64` (v2 + Set-Transformer) | `1.2790` | 1.0420 | 1.6555 | 1.2577 | 1.3267 / 15.38% |
| `V4_d64_s101` (v4 on same `base_extra`) | `1.2809` | 1.0419 | 1.6456 | 1.2558 | 1.3437 / 15.70% |
| `V4_pfn_d64_s101` (v4 + PFN universal prior) | `1.2696` | 1.0450 | 1.6509 | 1.2652 | 1.2823 / 17.80% |
| `V4_pfn_d96_s202` (v4 `d=96` teacher) | `1.2641` | 1.0467 | 1.6513 | 1.2614 | 1.2610 / 17.60% |
| `V4_pfn_d80_s303` (v4 `d=80` teacher) | `1.2637` | 1.0422 | 1.6484 | 1.2636 | 1.2662 / 18.30% |
| 5-Teacher Ensemble Ceiling | `1.2531` | 1.0382 | 1.6430 | 1.2426 | 1.2504 / 17.05% |
| **`S_apex_v4_d96_kd` (Shipped Champion)** | **`1.2595`** | **1.0433** | **1.6476** | **1.2481** | **1.2595 / 17.26%** |

## 3. On-Device Parity, Footprint & ARM64 Latency

- **Artifact**: `assets/models/amie_foundation.bin` (`1,193,577` bytes = `1.19 MB`, `249,014` FP16 params + `688,900` u8 table bytes, SHA-256 verified).
- **Python ↔ Dart AOT parity** (`audit`, 960q × 415s): `max_abs_error = 5.36e-7`, `mean_abs_error = 3.58e-10`.
- **ARM64 Dart AOT latency** (Cortex-X4, `audit.json`): `variable_query` p50 `1.115 ms` (p95 `1.52 ms`), `full_trace` p50 `1.121 ms`, `rebuild96` p50 `95.4 ms`, `maxRSS = 78.1 MB`.
- **Limitations**: All benchmarks remain synthetic/semi-synthetic simulations over the real 415-station Shanghai Metro graph; real user telemetry is never collected or uploaded.
