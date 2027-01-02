> 本页保留历史实现及当时的实验口径。当前开发版请先读 [Transit 架构、数据划分与复现](amie-transit.md) 和 [当前模型卡](amie-model-card.md)。

# AMIE Data Card — Shanghai Metro Graph & Synthetic Trajectory Corpus

## 1. Real Topological & Public Prior Grounding

AMIE is anchored on the real Shanghai Metro billing network bundled in this repository:

- **Primary Billing Graph**: `assets/data/shmetro_compact.json`
  - **Stations**: `415` canonical Shanghai Metro billing stations (plus index `415` as `<NONE>` sentinel → `416` rows).
  - **Lines**: `19` lines, `505` undirected track edges with real inter-station track distances.
- **Visual Map Overlay (UI Only)**: `assets/data/shmetro_full_map.json` (`435` display nodes / `24` lines, used solely for rendering the Shanghai Metro Neural Radar background in the Observatory; AMIE scores the `415` billing stations).
- **Offline Graph Feature Extraction (`ml/graph_features.py`)**:
  - Exact all-pairs Dijkstra shortest paths (`415×415` track distance in km and hop count).
  - Top-8 normalized Graph Laplacian spectral eigenvectors (captures geographic & corridor clustering).
  - Personalized PageRank centrality, degree, transfer line count, normalized `(lat, lon)`, radial distance from People's Square CBD, and corridor indicators.
  - **Public Ridership & Functional-Zone Priors**: Coarse station role weights (CBD hubs, rail/airport gateways, tech parks, university towns, suburban residential hubs, tourist landmarks) derived from publicly reported 2024–2025 Shanghai Metro network statistics (`~10.3M` daily ridership profile). These are coarse priors, **not** private AFC smartcard logs.
  - Baked offline into `station_table` (`416 × 48` FP16) and `station_prior` (`415` FP16) inside `assets/models/amie_foundation.bin`.

---

## 2. High-Diversity Synthetic Passenger Corpus (`ml/data_gen.py`)

Because individual Shanghai Metro passenger AFC logs are not publicly redistributable, offline pretraining and controlled evaluation use a deterministic, multi-archetype spatiotemporal trajectory generator (`ml/data_gen.py`) covering **10 behavioral archetypes**:

| # | Archetype | Behavioral Pattern | Cold-Start / Adaptation Challenge |
| :-: | :--- | :--- | :--- |
| 0 | `commuter` | Home ↔ Work weekday peaks + occasional weekend leisure | Fast 1–5 trip lock-in, weekday/weekend split |
| 1 | `student` | Campus ↔ Dorm / Downtown, class-schedule & weekend bursts | Irregular daytime slots, evening return |
| 2 | `shift_worker` | Rotating day/night/off-peak shifts between home & workplace | Time-of-day non-stationarity |
| 3 | `tourist` | Landmark-to-landmark novel sightseeing hops (high novelty) | Unseen-station exploration & active abstention |
| 4 | `low_freq` | Sparse trips separated by multi-day gaps + ad-hoc errands | Long recency decay, sparse memory |
| 5 | `holiday_sensitive` | Sharp divergence between workdays and weekends/holidays | Calendar & workday-flag conditioning |
| 6 | `multi_hop_chain` | Chained `A → B → C → A` errand/business loops | 1st-order Markov & sequential context |
| 7 | `drift_relocator` | Abrupt home/work relocation mid-trajectory | Drift detection & rapid forgetting recovery |
| 8 | `random_explorer` | High-entropy exploratory trips mixed with weak anchors | Calibration & selective abstention |
| 9 | `reverse_schedule` | Night-owl / reverse-peak commute patterns | Anti-correlated hour-of-day priors |

---

## 3. Strict Partition Isolation & Leakage Prevention

All splits use **strictly disjoint user seeds** and **strictly causal prequential (`t < now`) feature extraction**:

| Split | Seed Range | Users | Sequence Length | Purpose |
| :--- | :---: | :---: | :---: | :--- |
| **Train (Pretraining)** | `10000 .. 12399` | `2,400` | `100` trips/user (`240,000` transitions) | Offline AMIE-ANP + JEPA pretraining (`ml/train_amie_final.py`) |
| **Validation (Early Stopping)** | `20000 .. 20299` | `300` | `100` trips/user (`30,000` transitions) | Epoch checkpoint selection (`best_val_loss = 1.0005` at epoch 10) |
| **Dev (Arena / Ablation)** | `30000 .. 30079` | `80` | `100` trips/user (`8,000` prequential steps) | Multi-paradigm competition & hyperparameter tuning (`ml/amie_arena.py`) |
| **Locked Held-Out Test** | `40000 .. 40119` | `120` | `100` trips/user (`12,000` prequential steps) | Final locked evaluation (never used for training or architecture tuning) |
| **Deletion/Omission Stress** | `40000 .. 40059` | `60` | `100` trips w/ step-50 truncation & 10% drops (`6,000` steps) | Mid-stream deletion rebuild & omission resilience |
| **Legacy Repo Held-Out** | `[503, 617, 733, 839, 947]` | `5` | `124` trips/user (`tool/benchmark_v3.dart`) | Backward-compatible comparison against original repo's Rule & V2 baselines |

### Anti-Leakage Guarantees (Audit Verified)
- Every feature extractor (`ml/features_v3.py`, `lib/data/engine/amie_engine.dart`, `lib/data/engine/amie_fast_path.dart`) filters strictly to history events with `event.time < queryTime`.
- Every evaluation loop follows strict **test-then-update** (prequential) ordering: predict destination at `t`, score against ground truth, then append to history / update Bayesian posteriors.
- `train` (`10000+`), `val` (`20000+`), `dev` (`30000+`), and `heldout` (`40000+`) user populations share zero synthetic passenger identities or trajectories.

---

## 4. Known Data Limitations & Red-Team Findings

1. **Synthetic vs Real-World Gap**: All metrics in `docs/experiments/amie_final_report.json` reflect synthetic trajectories generated by `ml/data_gen.py`, **not** real Shanghai Metro passengers. Real passenger behavior includes multi-app trips, unplanned cancellations, weather disruptions, and long-tail stations that will widen the generalization gap.
2. **Gravity-Prior Functional Similarity**: Both `ml/data_gen.py:_gravity_sample` (`exp(-|d-9|/14) * prior^1.6 * same_line(2.4)`) and Python's Tier-0 Bayesian prior (`ml/amie_bayes_episodic.py:48-50`, `exp(-|km-9|/14) * prior^1.6 * same_line(2.3)`) share similar functional forms. Real-world deployment should calibrate Tier-0 priors against empirical aggregate OD matrices if/when legally available.
3. **Short-Tourist Parity Bug (`ml/data_gen.py:342`)**: The condition `arch == "tourist" and i % 2 == 0` never evaluated to true because `"tourist"` is at odd index `3` of the 10-element `ARCHETYPES` list; consequently, all tourist sequences were 100 trips long rather than mixing 24-trip short visitors and 100-trip sequences.
4. **10 Unmatched Station Aliases (`ml/graph_features.py:34-121`)**: Ten manual hub alias strings (`'新天地'`, `'东昌路'`, `'黄陂南路'`, `'前滩'`, `'金山卫'`, `'松江南站'`, `'华东师范大学'`, `'嘉定州桥'`, `'动物园'`, `'外滩'`) did not match canonical names in `shmetro_compact.json` (e.g., `'一大会址·新天地'`) and fell back to their pure graph-topology centrality features.
