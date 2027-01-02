# AMIE-Apex v4 — On-Device Probabilistic Mobility Engine

AMIE-Apex v4 replaces heuristic destination fusion with a unified, strictly causal (`u < t`), zero-backprop, pure-Dart AOT probabilistic inference engine bundled inside `assets/models/amie_foundation.bin` (`1,193,577` bytes ≈ **1.19 MB**, `< 6%` of the 20 MB cap, SHA-256 verified).

## Architecture

1. **Exact Non-Parametric Bayesian Temporal Core (Zero Gradient)**:
   - **11-Hypothesis Online Periodic-BMA** (undiscounted + discounted `γ = 0.86`): stationary, Chinese legal `workingDay`, `weekday ≤ 5`, `day % 7`, cyclic periods `day % 2..6`, and 2-on-2-off rotating shifts, outputting explicit winning-family posteriors and a causal prequential surprise meter (`ema_nll`).
   - **Exact Hierarchical BOCPD** (Adams & MacKay 2007) over all direct trips and same-workday direct trips for rapid post-relocation adaptation without hardcoded reset thresholds.
   - **Joint Circular-Clock KDE, 1st-Order Markov, Dwell-Time Kernel & Post-Long-Gap Agreement**: distinguishes vacation returns (`gap_agree ≈ 1`) from genuine relocations (`gap_agree ≈ 0`) and captures cross-midnight overnight returns (`unclosed_orig_16h`).
2. **4-Expert Adaptive Spatial Meta-Decoder + O(1) Compact Exact Graph Tables**:
   - Compact `uint8` 415×415 lookup tables (`km_u8`, `hop_xfer_u8`, `rank_u8`, `rad_u8`, `688.9 KB`) plus 256-entry and 64-entry LUTs compute exact transfer counts, Simini Radiation probabilities, Noulas Rank-Distance, km gravity, and exact hop-decay kernels (`exp(-hop / 10)`) in a single cache-local 415-station pass.
   - **4 specialized experts** (`Role+Grav+Rad`, `Rad+Corridor` without functional roles, `Pure-Topo` without prior or roles, and a `0.004` uniform OOD safety floor) weighted via unique-OD-pair Empirical-Bayes alignment factors and modulated by context-adaptive inverse temperatures `τ_sp(q)`.
3. **2-Round Pre-Norm RMSNorm Competitive Set-Transformer**:
   - Jointly scores all `M` visited candidate stations with 4-head set attention, max/mean competitive pooling, relative `(h_i - h_max)` contrasts, and heteroscedastic context-adaptive memory temperature `τ_mem(q)`.
4. **Unified 3-Way EPR-Disjoint Mixture with Bayesian Uncertainty Floors**:
   - Combines seen-station memory (`P_mem`), unrestricted spatial prior (`P_sp`), and strictly unseen exploration (`P_nov`) with Gemma-2 logit soft-capping (`±10` / `±8`), Good-Turing exploration floor `0.25 / (n_dir + 10)`, and Dirichlet visited smoothing `0.06 / (n_dir + 6)`.
5. **5-Teacher Born-Again Ensemble Knowledge Distillation**:
   - Trained with coupled behavioral dropout (`work_drop`, `clk_drop`, `gap_drop`), DropPath, unbiased conditional novel spatial supervision (`λ_nov`), and a Drift-Resilient PFN universal structural mobility prior, then distilled from 5 diverse teachers (`d=96/80/64` PFN + `base_extra` v4 & v2) into a single fast `d=96` student (`249,014` total FP16 params including retained legacy compatibility tensors).

## Verification Summary (Pure Dart AOT on ARM64)

- **Python ↔ Dart AOT numerical parity**: `max_abs_error = 5.36e-7`, `mean_abs_error = 3.58e-10` (threshold `< 2e-5`).
- **On-device ARM64 latency**: `variable_query` p50 `1.115 ms` (mean `1.21 ms`, p95 `1.52 ms`), `rebuild96` p50 `95.4 ms`, `maxRSS = 78.1 MB`.
- **Locked benchmarks** (see [summary.md](experiments/apex/summary.md) & [locked_eval.json](experiments/apex/locked_eval.json)): statistically significant gains across all 7 locked test splits (`audit`, `final`, `decision`, `shift3`, `perturb2`, `realworld_locked`, and completely unseen `zeroshot_ood`), including **+4.20% Top-1 / 9.2× unseen Top-5 / -0.296 nats** on `realworld_locked` and **+4.32% Top-1 / -0.332 nats / 5.8× better ECE** on `zeroshot_ood`.
