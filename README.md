# 申通工具箱 · SH Metro Toolbox

<p align="center">
  <strong>上海轨道交通离线通勤、次卡精算、全国轨交档案与端侧 AMIE 自适应移动智能引擎（Flutter 双端）</strong>
</p>

<p align="center">
  <img alt="Platform" src="https://img.shields.io/badge/Platform-Android%20%7C%20iOS-0284C7?style=flat-square" />
  <img alt="Engine" src="https://img.shields.io/badge/AI%20Engine-AMIE%20(0--Grad%20ANP%2BJEPA)-059669?style=flat-square" />
  <img alt="Weight Size" src="https://img.shields.io/badge/Weights-124.6%20KiB%20FP16-10B981?style=flat-square" />
  <img alt="Privacy" src="https://img.shields.io/badge/Privacy-100%25%20Offline%20Local-334155?style=flat-square" />
  <img alt="License" src="https://img.shields.io/badge/License-GPL--3.0-64748B?style=flat-square" />
</p>

---

## 目录

- [核心特性全景](#核心特性全景)
- [应用界面预览](#应用界面预览)
- [AMIE 自适应移动智能引擎深度解析](#amie-自适应移动智能引擎深度解析)
  - [一、为什么从端侧反传 Transformer 升级为 AMIE](#一为什么从端侧反传-transformer-升级为-amie)
  - [二、端侧 6 阶段推理与动态路由架构图](#二端侧-6-阶段推理与动态路由架构图)
  - [三、离线元训练与权重裁剪导出管线](#三离线元训练与权重裁剪导出管线)
  - [四、端侧 0 梯度实时适应与漂移恢复时序](#四端侧-0-梯度实时适应与漂移恢复时序)
  - [五、核心算法模块与数学公式](#五核心算法模块与数学公式)
  - [六、期望效用主动弃权与安全边界状态机](#六期望效用主动弃权与安全边界状态机)
- [Benchmark：AMIE vs 传统规则 vs 贝叶斯 vs V2](#benchmarkamie-vs-传统规则-vs-贝叶斯-vs-v2)
- [出行智能观测台](#出行智能观测台设置--出行智能)
- [仓库结构与复现指南](#仓库结构与复现指南)
- [构建与开源许可](#构建与开源许可)

---

## 核心特性全景

| 模块 | 核心能力 |
| :--- | :--- |
| **2026 新票价与次卡精算** | 2026.12.01 分段里程票价（0–4 km ¥3 … 50 km 以上每 15 km +¥1）与旧规对比；35/45/60/90 次卡、自然月满 ¥90 九折、120 分钟公交↔地铁换乘立减 ¥1；超出次数「常规补差 / 动态规划最优续购」与调价对冲测算。 |
| **次卡与无卡里程碑** | 未购卡用户直接登记乘车自动切换「乘车里程碑」首页，支持随时一键补录次卡并自动同步历史记录；已购次卡追踪剩余次数、回本进度与每日节奏，支持一键「再记一次 / 记返程」、登记后自动返回与到期留存卡。 |
| **24 线离线底图路网打卡** | 覆盖上海 24 线、435 站、530 个区间；内嵌离线上海市矢量地理底图（黄浦江、苏州河、长江口、崇明岛等），支持视口直绘流畅缩放、共线双轨、三档标签密度、仅看已点亮、站点详情直达查票与全屏浏览。 |
| **全国 26 城与车辆图鉴** | 上海 57 款在役车型、1,315 列车号，并拓展至贵阳、北京、广州、深圳、杭州等全国 26 城轨交网络与车型档案；点击车型展开参数细节卡片，支持车号检索、乘车次数、备注与分城隔离打卡。 |
| **全自动/半自动记账与复合定位** | 可选实验性全自动记账：结合系统 NFC/焦点通知解析、微信/支付宝乘车码兼容与低功耗隧道定位（IP + GPS 复合定位自动匹配最近车站），支持全自动入账或半自动待确认队列，零后台常驻保活。 |
| **AMIE 端侧智能引擎** | **124.6 KiB FP16** 冻结图谱基座 + 层次共轭贝叶斯 + Flashback 情景记忆 + 无梯度 `z_user` 潜状态 + 动态路由早退 + 期望效用主动弃权；**100% 离线、0 反向传播、0 数据上传**。 |
| **Liquid Glass 精密交互** | 基于 `prism_ui` 液态玻璃材质、同心圆角层级、渐进式披露设置、滑动二次确认高危操作（删除/清空/重置）、触觉物理反馈与深浅色双套独立高对比度色板。 |

---

## 应用界面预览

| 首次使用 | 次卡进度 | 票价与路线 | 线路足迹 | 车型总览 |
| :---: | :---: | :---: | :---: | :---: |
| ![首次使用](docs/screens/welcome_light.png) | ![次卡进度](docs/screens/home_light.png) | ![票价与路线](docs/screens/fare_light.png) | ![线路足迹](docs/screens/map_light.png) | ![车型总览](docs/screens/fleet_light.png) |
| ![深色首次使用](docs/screens/welcome_dark.png) | ![深色次卡进度](docs/screens/home_dark.png) | ![深色票价与路线](docs/screens/fare_dark.png) | ![深色线路足迹](docs/screens/map_dark.png) | ![深色车型总览](docs/screens/fleet_dark.png) |

---

## AMIE 自适应移动智能引擎深度解析

> 完整技术报告请参阅：[模型卡 (Model Card)](docs/amie-model-card.md) · [数据卡 (Data Card)](docs/amie-data-card.md) · [实验注册表 (Experiments)](docs/amie-experiments.md)

### 一、为什么从端侧反传 Transformer 升级为 AMIE

早期 `v2` 端侧双头 Transformer 依赖在本地对个人历史运行在线 SGD 反向传播，存在四个本质瓶颈：
1. **冷启动盲区**：历史不足 8 笔时模型无法启动，0 历史时完全无法推荐，且无法召回从未去过的车站。
2. **概率失真与过拟合**：在 7 模型消融实验中，在预训练基座上叠加端侧 LoRA 反向传播仅带来 `+0.07%` Top-1 收益，却使校准误差 `ECE-5` 恶化 `2.3×`（`0.015 → 0.035`）。
3. **删除与漂移脆弱**：用户删除或修改某条历史记录后，梯度权重无法干净回滚，且突发搬家/换工作后恢复缓慢。
4. **算力与干扰浪费**：简单高频通勤无需每次都跑完整神经网络，而低置信度场景强行推荐反而增加用户误触成本。

**AMIE（Adaptive Mobility Intelligence Engine）** 从第一性原理重构为 **「离线元训练冻结基座 + 端侧 0 梯度即时适应 + 动态计算路由 + 期望效用主动弃权」** 混合智能系统：

| 维度 | 传统规则 (`historyPolicy`) | 旧 V2 (`Online SGD`) | **AMIE (`ANP + JEPA + Bayes + Routing`)** |
| :--- | :---: | :---: | :---: |
| **冷启动（0 历史）** | 无法推荐 | 无法启动（需 ≥ 8 笔） | **415 站图谱探索头直接推理** |
| **第 1 笔行程适应** | 仅浅层计数 | 未启动 | **共轭贝叶斯 + `z_user` 瞬时更新** |
| **未见车站召回（Top-5）** | `4.39%` | `0%`（仅限已访问站） | **`13.38%`（3.0× 规则）** |
| **端侧反向传播步数** | `0` | 数百步 SGD | **`0` 步（纯前向 + 闭式贝叶斯更新）** |
| **概率校准（ECE-5 ↓）** | `0.3040` | 未校准 | **`0.0120`（降低 25×）** |
| **高确定性早退加速** | 无 | 无 | **Fast Path `27 µs` 提前退出** |
| **不确定时主动弃权** | 无 | 无 | **期望效用 `E[U] ≤ 0` 主动静默** |
| **部署权重体积** | `0 B` | 无预训练基座 | **`124.6 KiB`（FP16 + SHA-256 校验）** |

---

### 二、端侧 6 阶段推理与动态路由架构图

```mermaid
flowchart TD
    IN["时空查询上下文<br/>(起点站 · 星期/时段/节假日 · 最近行程 · 个人历史 0..96 笔)"] --> S1

    subgraph FAST["Stage 1–2 · 0 梯度快速通道 (~25 µs)"]
        S1["层次共轭贝叶斯推断<br/>Tier-0 先验 → Tier-1 起点→终点 → Tier-2 时段条件 → 1阶 Markov"]
        S2["Flashback 时空情景记忆检索<br/>24h/7d 周期核 × 同起点/衔接相关性加权"]
        S1 --> FUSE0["快速后验分布 P_fast<br/>计算峰值 p_max 与后验熵 H"]
        S2 --> FUSE0
    end

    FUSE0 --> ROUTER{"Stage 3 · 动态计算路由门控<br/>N ≥ 6 且 p_max ≥ 0.86 且 H ≤ 0.55<br/>且无漂移冷却?"}

    ROUTER -- "是 · FAST_EXIT (跳过神经计算)" --> UTIL
    ROUTER -- "否 · NEURAL_DEEP (~380 µs)" --> ANP

    subgraph NEURAL["Stage 4–5 · 冻结 AMIE-ANP 神经深度通道 (124.6 KiB FP16 · 0 反传)"]
        ANP["415 站图谱谱嵌入查表<br/>(Dijkstra 最短路 + Laplacian 特征向量 + PageRank)"]
        ZUSER["无梯度 DeepSets 聚合<br/>生成 48 维个人潜状态原型 z_user"]
        XATTN["单查询权重共享循环 Cross-Attention<br/>(d=48 · 4 Heads · Loop×2 · 6维相对时空偏置)"]
        ANP --> ZUSER
        ANP --> XATTN
        ZUSER --> XATTN
        XATTN --> REP["Repeat 指针头<br/>(双线性历史重访分布 P_repeat)"]
        XATTN --> EXP["Explore 探索头<br/>(全路网 415 站未见站分布 P_explore)"]
        ZUSER --> EXP
        REP --> GATE["上下文 Repeat–Explore 门控 g<br/>P_neural = g·P_repeat + (1-g)·P_explore"]
        EXP --> GATE
        GATE --> FS["Fixed-Share 在线专家融合<br/>P_final = w_bayes·P_fast + w_neural·P_neural"]
    end

    FS --> UTIL

    subgraph DECIDE["Stage 6 · 期望效用裁决与安全护栏"]
        UTIL{"期望效用检验<br/>E[U] = p·1.0 - (1-p)·1.5 > 0 ?"}
        GUARD{"近 8 笔回放守卫<br/>(Start & End Regression Guard)"}
        UTIL -- "E[U] ≤ 0 且 N ≥ 4" --> ABSTAIN["主动弃权 ABSTAIN<br/>保留默认原始界面 · 零打扰"]
        UTIL -- "E[U] > 0 或冷启动探索" --> GUARD
        GUARD -- "回放净收益为负" --> FALLBACK["安全回退 RULE_ONLY"]
        GUARD -- "通过" --> OUT["输出只读 Top-K 选站排序建议<br/>(绝不自动记账或修改票价)"]
    end
```

---

### 三、离线元训练与权重裁剪导出管线

```mermaid
flowchart LR
    G["上海轨交 415 站真实路网<br/>(19 线 · 505 边 · 实际站间距)"] --> GF["图谱特征工程<br/>Dijkstra 415×415 · Top-8 Laplacian<br/>PageRank · 公开 2024–25 客流先验"]
    GF --> SIM["10 类多原型轨迹生成器<br/>Strictly Disjoint Seeds:<br/>Train 2,400 · Val 300 · Dev 80 · Held-Out 120"]

    SIM --> TRAIN["离线 Episodic Meta-Training (PyTorch)<br/>主损失: NLL + 2.5× 冷启动加权<br/>辅助损失: 离线 JEPA 潜空间预测 + SIGReg 方差/协方差正则"]
    TRAIN --> CKPT["Checkpoint & 断点续训<br/>Stage 1 (ep 1–8) → Stage 2 (ep 9–14)<br/>Early Stop: best_val_loss = 1.0005"]
    CKPT --> PRUNE["部署裁剪与烘焙 (export_amie.py)<br/>1. 完全移除离线 JEPA Predictor 头 (0 部署开销)<br/>2. 静态烘焙 416×48 站嵌入表<br/>3. FP16 量化 + FIPS 180-4 SHA-256 摘要"]
    PRUNE --> BIN["assets/models/amie_foundation.bin<br/>127,636 Bytes (124.6 KiB · 62,353 条目)"]
    BIN --> PARITY["PyTorch ↔ Dart AOT 数值一致性验证<br/>(probs / gate / z_user / attentions < 3e-4)"]
```

---

### 四、端侧 0 梯度实时适应与漂移恢复时序

```mermaid
sequenceDiagram
    participant U as 乘客操作 (真实乘车记录)
    participant C as ToolboxController (严格隔离查询/金额/GPS)
    participant B as 层次共轭贝叶斯 & Flashback 引擎
    participant N as AMIE-ANP 冻结基座 (Isolate)
    participant O as 实时观测台 TelemetryBus

    U->>C: 登记新乘车 (起讫站 + 时间戳)
    C->>N: 后台 Isolate 增量推进 (不阻塞 UI，跳过冗余 V2)
    N->>B: 严格因果 Prequential 预测 (仅使用 t < now 历史)
    B-->>N: 返回 P_fast 与后验熵 H
    N->>N: 计算本笔真实 NLL 损失 & 更新 Fixed-Share 权重
    alt NLL > max(2.4, 2.2 × EMA_NLL) (检测到搬家/换工作漂移)
        N->>B: 触发漂移忘记因子 γ = 0.72 + 暂停早退 8 笔
        N->>O: 记录 DRIFT 事件与学习曲线漂移红标
    else 正常平稳演化
        N->>B: 常规衰减 γ = 0.965 + O(1) 共轭计数 +1 (~82 µs)
    end
    N->>N: 刷新无梯度 48 维个人潜状态 z_user
    N-->>C: 原子提交新状态 (若期间重置/删除则通过 revision 丢弃陈旧结果)
    C-->>O: 推送真实遥测、后验对比、Attention 与事件流
```

---

### 五、核心算法模块与数学公式

1. **严格区分 5 种端侧状态机制（绝不将无梯度适应混称为反向传播）**
   - **冻结神经基座**：`124.6 KiB` FP16 权重永久只读，端侧反传参数 = **`0`**。
   - **层次共轭贝叶斯后验（0 梯度，`O(1)`）**：
     $$P_{\text{bayes}}(d \mid o, \tau) = \frac{\kappa_2 P_{\text{tier1}}(d \mid o) + c(o, \tau, d)}{\kappa_2 + \sum_{d'} c(o, \tau, d')}$$
     配合 1 阶 Markov 转移与漂移自适应衰减 $\gamma \in \{0.965, 0.72\}$。
   - **Flashback 时空情景检索（0 梯度）**：按 24 小时 / 7 天周期余弦相位、时间衰减、同起点匹配与前序精准衔接计算相关性 $\text{sim}(q, m_i)$。
   - **无梯度个人潜状态 `z_user`（0 梯度）**：指数衰减 DeepSets 池化聚合最近 32 笔历史，单次前向即刻刻画用户通勤/学生/轮班/游客画像。
   - **Fixed-Share 在线专家融合（0 梯度）**：按预贯对数损失动态调整 `[w_bayes, w_neural]` 权重，在非平稳环境中快速切换专家主导权。

2. **Repeat–Explore 正交双预测头**
   $$P_{\text{neural}}(d \mid q, \mathcal{H}) = g(h, z_{\text{user}}, s) \cdot P_{\text{repeat}}(d \mid q, \mathcal{H}) + \bigl(1 - g(h, z_{\text{user}}, s)\bigr) \cdot P_{\text{explore}}(d \mid h, z_{\text{user}}, G_{415})$$
   将**历史高频重访**与**全路网 415 站未见站探索**解耦，避免指针网络锁死在已访问站点。

---

### 六、期望效用主动弃权与安全边界状态机

AMIE 将每次选站推荐建模为带成本的期望效用决策（命中收益 $B_{\text{save}} = 1.0$，错误打扰成本 $C_{\text{disrupt}} = 1.5$，临界置信度 $\tau^* = 60\%$）：

$$\mathbb{E}[U] = \hat{p}_{\max} \cdot B_{\text{save}} - (1 - \hat{p}_{\max}) \cdot C_{\text{disrupt}}$$

```mermaid
stateDiagram-v2
    [*] --> READY: 离线加载 amie_foundation.bin (SHA-256 校验通过)
    READY --> RULE_ONLY: 用户关闭神经引擎 / 权重损坏 / 未知非计费站
    READY --> COLD_EXPLORE: N < 4 (冷启动探索期 · 保留基座 Top-K)
    READY --> FAST_EXIT: N ≥ 6 且 p_max ≥ 0.86 且 H ≤ 0.55 且无漂移
    READY --> NEURAL_DEEP: 不确定 / 漂移 / 少样本消歧

    NEURAL_DEEP --> ABSTAIN: N ≥ 4 且 E[U] ≤ 0 (主动弃权 · 保持原界面)
    NEURAL_DEEP --> RULE_ONLY: 近 8 笔 Start/End 回放净收益为负
    NEURAL_DEEP --> RECOMMEND: E[U] > 0 且守卫通过
    FAST_EXIT --> RECOMMEND: E[U] > 0 (跳过神经计算)
    COLD_EXPLORE --> RECOMMEND: 探索头推荐 (415 站召回)
```

---

## Benchmark：AMIE vs 传统规则 vs 贝叶斯 vs V2

> 所有图表均由 [ml/generate_charts.py](ml/generate_charts.py) 直接基于真实实验产物 [amie_final_report.json](docs/experiments/amie_final_report.json) 与 [amie-linux-aot.txt](docs/experiments/amie-linux-aot.txt) 自动生成，支持 GitHub 深浅色纯白/纯黑背景自动切换。

### 1. 锁定 Held-Out 综合对比（120 名隔离用户 · 12,000 次预测）

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/01_benchmark_overview_dark.png">
  <img alt="AMIE vs Rule vs Bayes Overview Benchmark" src="docs/charts/01_benchmark_overview_light.png" width="100%">
</picture>

| 系统 | Top-1 | Top-3 | Top-5 | MRR | ECE-5 ↓ | AURC ↓ | 期望效用 (弃权后) ↑ | 前20次累计错 ↓ | 未见站 Top-5 | 早退率 |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: | :---: |
| `Rule`（传统规则） | 64.54% | 77.96% | 79.53% | 0.7465 | 0.3040 | 0.1986 | +0.178 | 7.81 | 4.39% | 0.0% |
| `Bayes-Episodic` | 70.01% | 81.26% | 83.43% | 0.7677 | 0.0442 | 0.0914 | +0.443 | 6.95 | 5.87% | 100.0% |
| **`AMIE-ANP+JEPA`** | **76.72%** | **82.84%** | **84.55%** | **0.8082** | **0.0120** | **0.0398** | **+0.655** | **5.76** | **13.38%** | 0.0% |
| `AMIE-Hybrid` | 76.53% | 82.67% | 84.50% | 0.8068 | 0.0341 | 0.0431 | +0.654 | 5.83 | 11.46% | **21.7%** |

### 2. 冷启动与少样本学习曲线（`N = 0 .. 96`）& 前 20 次累计错误

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/02_few_shot_curve_dark.png">
  <img alt="Cold-Start and Few-Shot Learning Curve" src="docs/charts/02_few_shot_curve_light.png" width="100%">
</picture>

### 3. 10 类乘客行为原型泛化对比（漂移 / 多跳 / 轮班 / 节假日 / 游客）

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/03_archetype_comparison_dark.png">
  <img alt="10-Archetype Generalization Comparison" src="docs/charts/03_archetype_comparison_light.png" width="100%">
</picture>

### 4. 选择性预测 Risk–Coverage 曲线与主动弃权效用收益

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/04_risk_coverage_utility_dark.png">
  <img alt="Risk Coverage and Expected Utility" src="docs/charts/04_risk_coverage_utility_light.png" width="100%">
</picture>

### 5. 多范式竞争与参数规模 Pareto 前沿（为什么选择 66K / 124.6 KiB）

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/05_pareto_scale_ablation_dark.png">
  <img alt="Multi-Paradigm and Scale Pareto Frontier" src="docs/charts/05_pareto_scale_ablation_light.png" width="100%">
</picture>

### 6. Dart AOT 端侧推理延迟与原仓库 Held-Out 对比

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/06_aot_latency_budget_dark.png">
  <img alt="Dart AOT Latency and Legacy Held-Out Comparison" src="docs/charts/06_aot_latency_budget_light.png" width="100%">
</picture>

> **诚实边界披露**：
> 1. **合成 vs 真实数据**：上述 120 人锁定测试集与 10 类原型均来自基于上海轨交真实拓扑与公开客流先验构建的合成生成器，并非真实乘客 AFC 刷卡日志；真实环境下的突发绕行与长尾站点可能带来性能落差。
> 2. **硬件平台声明**：Dart AOT 延迟（Fast Path P95 `27 µs`、Neural N=32 P95 `408 µs`、Full Routed P95 `443 µs`、进程峰值 RSS `19.4 MiB`）为 Linux x86-64 CI 实测数据，尚未在 Android ARM64 / iOS 真机上做硬件级基准测试。
> 3. **与旧 V2 对比**：在原仓库 5 用户长周期稳态基准（`96..123`）上，AMIE 冷启动（`0..19`）领先规则与 V2（`77.0%` vs `76.4%`），稳态领先规则 `+4.3%` 且触发 `42.4%` 早退，但低于针对固定 96 笔记忆做在线 SGD 的旧 V2（`84.4%`）。详见 [amie-model-card.md](docs/amie-model-card.md)。

---

## 出行智能观测台（设置 → 出行智能）

AMIE 不是 Transformer，因此入口更名为 **「出行智能」**。整页按一次真实前向推理的数据流组织，浅色（实验室瓷白）与深色（深空石墨）是两套独立色板，所有读数来自本机运行状态。

**推理剧场**：自动逐步播放 6 个阶段，点击轨道节点定格，点击 ▶ 重新推理。全部数值与入场由可改道的物理弹簧驱动；舞台带 HUD 刻度框、一次性扫描线与实时遥测跑马灯。

其后依次为：**候选分解**（每个候选站的先验 / 贝叶斯 / 情景 / Repeat / Explore 贡献，点按展开）、**情景记忆带**（记忆令牌按距今天数排开，柱高 = 注意力）、**个人模型**、**运行遥测**、**学习曲线 + 回放评估**、**权重显微镜**（冻结基座中 W_Q/W_K/W_V/W_O、FFN、站点嵌入表等真实矩阵的发散色纹理与分布直方图）、**网络结构与配置**（层级参数账本、结构超参、早退 / 弃权门槛、配置旗标）、路网投影、控制与事件。

| 01 图谱嵌入 | 02 后验与记忆 | 03 动态路由 | 04 循环注意 | 05 双头门控 | 06 效用裁决 |
| :---: | :---: | :---: | :---: | :---: | :---: |
| ![](docs/screens/amie/stage_1_dark.png) | ![](docs/screens/amie/stage_2_dark.png) | ![](docs/screens/amie/stage_3_dark.png) | ![](docs/screens/amie/stage_4_dark.png) | ![](docs/screens/amie/stage_5_dark.png) | ![](docs/screens/amie/stage_6_dark.png) |
| ![](docs/screens/amie/stage_1_light.png) | ![](docs/screens/amie/stage_2_light.png) | ![](docs/screens/amie/stage_3_light.png) | ![](docs/screens/amie/stage_4_light.png) | ![](docs/screens/amie/stage_5_light.png) | ![](docs/screens/amie/stage_6_light.png) |

| 阶段 | 画面 | 真实数据 |
| --- | --- | --- |
| 01 图谱嵌入 | 路网中点亮起点，记忆令牌弧线错峰射出；底部条码为起点站 d 维嵌入 | `stationTable[origin]`、`memoryLabels`、`memoryAgesDays` |
| 02 后验与记忆 | 情景记忆相似度环 + 先验 → 后验哑铃 | `topEpisodes`、`pPrior → pBayes` |
| 03 动态路由 | 三通道分流，选中通道有彗星粒子，底部熵计 | `computePath`、`fast/neuralPathMicros`、`posteriorEntropy` |
| 04 循环注意 | 多头光束从 T1 演化到 T2，右侧逐头热力格 | `attentions[loop][head][token]` |
| 05 双头门控 | Repeat / Explore 天平 + 蝴蝶图 + 专家权重 | `copyGate`、`pPtr`、`pGlobal`、`bayes/neuralWeight` |
| 06 效用裁决 | 校准概率表盘（弃权阈值刻度）+ 最终排名 | `utilityDecision`、`pFinal` |

| 候选分解 · 记忆带 · 个人模型 | 遥测 · 学习曲线 · 权重显微镜 · 结构配置 |
| :---: | :---: |
| ![](docs/screens/amie/panels_1_dark.png) | ![](docs/screens/amie/panels_2_dark.png) |
| ![](docs/screens/amie/panels_1_light.png) | ![](docs/screens/amie/panels_2_light.png) |

---

## 仓库结构与复现指南

```text
.
├── lib/
│   ├── data/engine/          AMIE 引擎（amie_fast_path / amie_engine / amie_hybrid_ranker / neural_telemetry）、票价与路径引擎
│   ├── features/settings/
│   │   └── intelligence/             出行智能观测台（色板 · 推理剧场 · 洞察面板 · 页面）
│   ├── features/             首页、票价、24 线地理底图路网、全国 26 城车型档案、自动记账、次卡精算
│   └── state/                状态中枢（原子落盘、Isolate 增量适应、严格隐私与证据隔离）
├── ml/                       PyTorch 离线研发与可复现实验管线
│   ├── graph_features.py     上海轨交 415 站图谱 Dijkstra + Laplacian 谱嵌入与公开客流先验
│   ├── data_gen.py           10 类高多样性乘客轨迹生成器（严格隔离种子分片）
│   ├── amie_models.py        AMIE-ANP + 离线 JEPA/SIGReg + Repeat–Explore 模型定义
│   ├── amie_arena.py         7 范式公平竞赛与 50K–450K 规模 Pareto 消融
│   ├── train_amie_final.py   2,400 用户预训练、断点续训、锁定 Held-Out 与删除压力测试
│   ├── export_amie.py        裁剪 JEPA 头 + FP16 量化 + SHA-256 导出 + PyTorch↔Dart 一致性样本
│   └── generate_charts.py    极简白底/黑底高清 Benchmark 图表自动生成脚本
├── assets/
│   ├── models/amie_foundation.bin    实训导出的 AMIE FP16 权重（124.6 KiB）
│   ├── data/                         上海 19 线计费网 + 24 线全路网 + 全国 26 城轨交与底图数据
│   └── train_heads/ & scenes/        车型立绘与深浅色陆家嘴场景插画
├── docs/
│   ├── amie-model-card.md            AMIE 模型卡、架构决策、红队审计与失败案例
│   ├── amie-data-card.md             数据卡与隔离种子注册表
│   ├── amie-experiments.md           全量实验注册表与 Dart AOT 基准
│   ├── charts/                       白底/黑底高清 Benchmark 图表
│   └── screens/amie/                 AMIE 观测台深浅色真实渲染截图
└── test/ & tool/                     35 项单元/数值一致/红队安全回归测试、Dart AOT 基准与视觉截图自检
```

### 一键复现实验、基准与图表

```bash
# 1. 静态检查与全量单元 / PyTorch↔Dart 数值一致 / 红队安全回归测试
flutter pub get
flutter analyze --no-fatal-infos
flutter test --concurrency=1

# 2. 原生 Dart AOT 延迟、内存与传统算法对比 Benchmark
TZ=Asia/Shanghai dart compile exe tool/benchmark_v3.dart -o build/benchmark_v3 && build/benchmark_v3

# 3. 重新生成全套白底/黑底高清 Benchmark 图表
python3 ml/generate_charts.py

# 4. 离线 PyTorch 预训练、断点续训与 FP16 导出
python3 ml/train_amie_final.py --epochs 8 --out_dir build/amie_final
python3 ml/train_amie_final.py --epochs 14 --resume --out_dir build/amie_final \
  --export_bin assets/models/amie_foundation.bin \
  --export_parity test/fixtures/amie_parity.json \
  --export_report docs/experiments/amie_final_report.json

# 5. 渲染出行智能观测台深浅色截图（6 阶段 + 整页）
SCREENSHOTS=1 flutter test test/visual/console_screenshot_test.dart --update-goldens
```

---

## 构建与开源许可

```bash
flutter build apk --release                  # Android（要求 Flutter ≥ 3.47）
flutter build ios --release --no-codesign    # iOS（需 macOS + Xcode）
```

推送 `v*` 标签由 GitHub Actions 自动构建签名 Android APK、未签名 iOS IPA 与 `SHA256SUMS.txt` 并发布至 [Releases](https://github.com/zy839971925-zyy/SH-Metro-Toolbox/releases)。

本应用依赖 GPL-3.0 许可的 [prism_ui](https://github.com/chen08209/prism_ui)，分发的安装包遵循 GPL-3.0 协议；D-DIN 字体采用 SIL OFL 1.1 许可。
