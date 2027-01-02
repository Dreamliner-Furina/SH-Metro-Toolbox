# 申通工具箱 · SH Metro Toolbox (`v2.7.0`)

[![Latest Release](https://img.shields.io/github/v/release/zy839971925-zyy/SH-Metro-Toolbox?label=Release&color=111111)](https://github.com/zy839971925-zyy/SH-Metro-Toolbox/releases/tag/v2.7.0)
[![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20iOS-0A84FF)]()
[![Offline](https://img.shields.io/badge/Inference-100%25%20Offline%20Dart%20AOT-16A34A)]()
[![Model](https://img.shields.io/badge/Engine-AMIE--Apex%20v4%20(1.19%20MB)-7C3AED)](docs/amie-apex.md)

**申通工具箱（SH Metro Toolbox）** 是一款面向上海轨道交通日常通勤者与轨交爱好者的 **100% 离线双端工具箱（Flutter Android / iOS）**。选定起终点即可离线查询精确票价、里程、最短路径与少换乘方案；支持单程/往返记账、电子次卡余量与月度省钱方案比价、全路网足迹点亮、在役车型库打卡与图鉴收藏、无打扰自动记账，并内置新一代完全离线、零端侧反向传播的端侧出行智能预测引擎 **AMIE-Apex v4** 与全链路可视化 **出行智能观测台**。

[下载 v2.7.0 正式版](https://github.com/zy839971925-zyy/SH-Metro-Toolbox/releases/tag/v2.7.0) · [AMIE-Apex v4 技术说明](docs/amie-apex.md) · [锁死集与消融实验汇总](docs/experiments/apex/summary.md) · [模型卡](docs/amie-model-card.md) · [历史设计文档](docs/amie-transit.md) · [设计系统](docs/design-system.md) · [v2.7.0 更新日志](docs/releases/v2.7.0.md)

---

## 界面预览

| 首页 · 通勤入口 | 路线与票价计算 | 全路网线路与足迹 | 在役车型与打卡 |
|---|---|---|---|
| ![浅色首页](docs/screens/transit/home_light.png) | ![深色票价](docs/screens/transit/fare_dark.png) | ![浅色线路](docs/screens/transit/map_light.png) | ![深色车辆](docs/screens/transit/fleet_dark.png) |

| 真实推理路径图 | 注意力与后验细节 | 权重显微镜（真实张量） | 消融对照与训练曲线 |
|---|---|---|---|
| ![推理路径](docs/screens/transit/console_graph_dark.png) | ![注意力与概率](docs/screens/transit/console_detail_light.png) | ![权重显微镜](docs/screens/transit/console_tensor_dark.png) | ![对照与训练曲线](docs/screens/transit/console_lab_light.png) |

---

## 核心功能一览

### 1. 离线票价、里程与多方案路径规划
- **全量上海轨道交通离线图谱**：内置 415 座计费车站（完整地图含 435 站点节点）、完整换乘拓扑、精确站间里程与 2026 年上海轨交阶梯票价规则。
- **双方案同屏对比**：同时计算**最短里程**与**最少换乘**路线，展开完整停靠站序，支持同里程直达优先、反向查询与首末/公交换乘优惠联算（出站/进站公交换乘减免自动计入）。
- **智能选站抽屉**：支持汉字、拼音全拼、拼音首字母、线路号模糊搜索与按线路快速筛选；结合附近车站、历史习惯与 **AMIE-Apex v4** 端侧预测实时给出高命中率候选目的地。

### 2. 通勤账本、次卡跟踪与月度方案比价
- **一键记账**：查询路线后可直接登记单程或往返记录，支持微调票价与公交换乘标记；也支持固定常用路线与最近查询快捷复用。
- **次卡与月度方案精算**：自动追踪电子计次卡剩余次数与到期进度，按真实历史乘车分布对比「单程累进折扣 / 计次卡 / 联票」等月度方案成本，量化每月最优购票策略。
- **本地备份与迁移**：设置页支持将全部行程、足迹、车辆打卡与配置导出为 JSON 备份并跨设备恢复；所有数据仅保留在用户本机，零云端同步。

### 3. 全路网足迹点亮与轨交迷车型库
- **2D 全路网地图与足迹**：每次登记乘车自动沿实际经过停靠站点亮路网足迹，支持缩放、定位车站与查看线路完成度；平板端自动适配左侧导航轨布局。
- **在役车型档案与列车再遇计数**：覆盖各线路主力车型图鉴与车厢编号规则识别，支持输入车号打卡记录、查看车型技术档案与统计「同一列车再遇次数」。
- **多城市实验开关（默认关闭）**：内置 26 城离线 WGS-84 车站图谱，开启后可切换其他城市车型目录并识别跨城通知；关闭时隐藏外地记录但完整保留原始数据（上海计价与 AMIE 模型始终严格限定上海 415 站，避免跨城污染）。

### 4. 无打扰自动记账（可选）
- **通知监听 + 被动定位融合**：在用户明确授权后，通过独立 `:capture` 进程监听进出站/乘车码通知，结合地下隧道黑屏期间的被动定位推理生成「待确认行程横幅」，支持公交换乘双向去重与缺失站名按票价反推候选路线，确认前绝不污染正式账本。

### 5. 出行智能观测台（AMIE Observatory）
- **设置 → 出行智能** 可实时打开完整推理剧场，展示全部真实前向数据（绝无模拟假数据）：
  - **推理剧场与路由监控**：实时显示快速通道 / 深度神经 / 弃权保护路由决策、后验熵 `H`、延迟（μs）、11 假设周期后验分布与四路空间专家权重。
  - **候选分解与情景记忆带**：逐站展开先验、贝叶斯、Flashback 情景记忆、Repeat 与 Explore 贡献值，并按对数时间轴绘制记忆注意力分布。
  - **权重显微镜**：将冻结二进制模型中的真实 FP16 权重矩阵（`W_MEM`、`W_SET`、`W_GEO`、`W_ROLE`、`W_GATE`、`NODES` 及遗留 ANP 权重）渲染为发散色热力纹理，附分布直方图、均值、标准差、L2 范数与近零占比。
  - **实时控制与红队安全**：支持一键「暂停学习（保留现有后验）」「原子重置个人后验」「测试推理」与「导出 JSON 诊断报告」。

---

## AMIE-Apex v4：端侧概率出行智能架构

从 `v2.7.0` 起，目的地预测核心全面升级为 **AMIE-Apex v4**（纯 Dart AOT 推理，严格因果 `u < t`，零端侧反向传播）。模型将经典人类移动物理学（Song et al. **EPR 探索-优先返回定律**、Simini et al. **辐射模型 Radiation Law**、Noulas et al. **排位距离 Rank-Distance**）、非参数在线贝叶斯推断（**11 假设在线周期 BMA** + Adams & MacKay **层次在线变点检测 H-BOCPD**）与现代深度学习（**Pre-Norm RMSNorm 竞争 Set-Transformer**、**异方差上下文自适应温度缩放**、**Gemma-2 软截断**、**Drift-Resilient PFN 通用先验** 与 **五教师 Born-Again 蒸馏**）融为一体。

### 端侧实时前向推理链路

```mermaid
flowchart TD
    IN["输入: 严格因果历史 (u < t, ≤96 笔) + 当前起点 o + 上海时间 t"] --> BAYES["Module 0: 零梯度非参数贝叶斯时序核"]
    IN --> GRAPH["415×415 紧凑 uint8 路网查找表 (688.9 KB)<br/>km_u8 · hop_xfer_u8 · rank_u8 · rad_u8"]

    subgraph M0["非参数在线统计 (严格因果)"]
        BAYES --> BMA["11 假设在线周期 BMA (全量 + γ=0.86 折扣)<br/>静止 / 法定工作日 / 周一至五 / day%7 / day%2..6 / 做二休二<br/>+ 在线因果惊奇度 ema_nll"]
        BAYES --> BOCPD["精确 H-BOCPD 变点检测<br/>全量直达 + 同工作日直达"]
        BAYES --> KERN["圆形时钟 KDE · 一阶马尔可夫 · 停留时长核<br/>长间隔(>14天)前后一致性 · 16h 跨午夜未闭合返程锚"]
    end

    GRAPH --> MODB["Module B: 四路自适应空间元解码器 (单次 415 站缓存局部循环)"]
    M0 --> MODB
    subgraph MB["4-Expert Spatial Meta-Decoder + 上下文自适应温度 τ_sp(q)"]
        MODB --> E0["Expert 0: 角色+重力+辐射 (31 维)"]
        MODB --> E1["Expert 1: 辐射+走廊 · 无功能角色 (26 维)"]
        MODB --> E2["Expert 2: 纯拓扑邻域 · 无先验/无角色 (21 维)"]
        MODB --> E3["Expert 3: 均匀 OOD 安全底限 (≥ 0.004)"]
        E0 & E1 & E2 & E3 --> PSP["空间先验 P_sp(s) & 严格未见分布 P_nov(s)"]
    end

    M0 --> MODA["Module A: 两层 Pre-Norm RMSNorm 竞争 Set-Transformer"]
    PSP --> MODA
    subgraph MA["跨候选集合竞争建模 (4 头注意力 · d=96)"]
        MODA --> ATT["Multi-Head Set Attention + Max/Mean 池化<br/>相对对比 (h_i − h_max) + 残差精炼 ×2"]
        ATT --> TMEM["异方差自适应记忆温度 τ_mem(q) ∈ (0.40, 1.80)<br/>+ Gemma-2 Softcap(±10) + Dirichlet 熟站平滑 0.06/(n_dir+6)"]
        TMEM --> PMEM["已访候选分布 P_mem(s)"]
    end

    PMEM & PSP & M0 --> GATE["Module C: 三路 EPR 互斥门控 + Good-Turing 探索底限 0.25/(n_dir+10)<br/>P_final = π_0·P_mem + π_1·P_sp + π_2·P_nov"]
    GATE --> UTIL["期望效用选择性决策 (高确定性 Fast Exit / 低置信度保留规则首位并按后验补齐备选)"]
    UTIL --> UI["首页/选站建议 & 出行智能观测台遥测"]
```

### 训练先验与五教师 Born-Again 蒸馏流程

```mermaid
flowchart LR
    D1["标准基准语料<br/>train_base + train_extra<br/>(186,333 查询)"] --> MIX["合并先验语料<br/>282,333 查询<br/>(严格种子隔离)"]
    D2["Drift-Resilient PFN<br/>通用结构化出行先验<br/>train_pfn (96,000 查询)"] --> MIX
    MIX --> T1["T1: V4_pfn_d96 (176.6K)<br/>val_comb = 1.2641"]
    MIX --> T2["T2: V4_pfn_d80 (133.1K)<br/>val_comb = 1.2637"]
    MIX --> T3["T3: V4_pfn_d64 (92.2K)<br/>val_comb = 1.2696"]
    D1 --> T4["T4: V4_d64 base_extra<br/>val_comb = 1.2809"]
    D1 --> T5["T5: E1_full_d64 (v2)<br/>val_comb = 1.2790"]
    T1 & T2 & T3 & T4 & T5 --> ENS["5 教师加权软目标集成<br/>val_comb = 1.2531"]
    ENS --> KD["Born-Again 知识蒸馏<br/>α=0.65 + 无偏新站条件监督 λ_nov"]
    KD --> STU["冠军单模型 S_apex_v4_d96_kd<br/>val_comb = 1.2595 (收回 96.2% 集成增益)<br/>FP16 + u8 表打包 → 1.19 MB"]
```

### 核心设计亮点详解

1. **零额外存储开销的精确图谱核（O(1) 查找）**：
   - 将 415×415 全对最短路径压缩为 4 张紧凑 `uint8` 表（`km_u8`、`hop_xfer_u8 = (xfer << 6) | hop`、`rank_u8`、`rad_u8`，总计仅 `688,900` 字节），配合 256 项与 64 项预计算 LUT，在单次缓存局部 415 站循环中直接计算零换乘/单换乘、Simini 辐射律、Noulas 排位距离、公里重力核以及精确跳数衰减核 $\exp(-\text{hop}/10)$。
2. **唯一 OD 对经验贝叶斯对齐因子（消除通勤高频污染）**：
   - 传统统计按行程总次数加权，导致 90% 的重复通勤行程淹没了用户真实的空间探索规律。AMIE-Apex v4 严格在**去重唯一 OD 对**上计算先验、同线、近邻、重力与辐射贝叶斯对齐因子，让空间路由门控精准区分「本地走廊型」「中心辐射型」「角色导向型」与「高熵随机探索型」乘客。
3. **异方差上下文自适应温度缩放（$\tau_{\text{mem}}(q)$ 与 $\tau_{\text{sp}}(q)$）**：
   - 针对传统 MoE / Set-Transformer 在分布外容易过度自信的痛点，模型根据用户的在线因果惊奇度（`ema_nll`）、后验熵、变点短程质量与历史样本量动态输出记忆温度 $\tau_{\text{mem}}(q) \in (0.40, 1.80)$ 和三路空间专家温度 $\tau_{\text{sp}}(q) \in (0.50, 1.75)$：对规律通勤者适度锐化、对不规则或迁移期乘客自动平滑，显著压低 NLL 与 ECE。
4. **联动行为 Dropout 与无偏新站条件监督**：
   - 训练期同步在查询特征与候选特征上执行联动 `work_drop`（同时屏蔽 `workingDay` 标志与候选侧 `p_work_rec`/`p_work_clk`/`p_bocpd_work`）、`clk_drop`、`gap_drop` 与 `DropPath`，彻底打破对合成工作日模板与长间隔即搬家假设的过拟合；同时仅对 Module B 施加无偏条件新站辅助梯度 $\lambda_{\text{nov}}$，不扭曲门控探索率估计。
5. **二进制封装、向后兼容与完整性校验**：
   - [amie_foundation.bin](assets/models/amie_foundation.bin) 体积为 **`1,193,577` 字节（1.19 MB）**，保留 `a90c7d9` 遗留 ANP 与 Phase24 张量（约 140 KB），确保出发站预测、历史 Parity 测试夹具（`amie_parity.json` / `amie_context.json`）及全部观测台组件 100% 兼容；加载时对全部权重与查找表执行 **SHA-256 哈希强制校验**，任意单字节篡改立即拒绝加载并安全回退规则引擎。

---

## 全量锁死基准评测（纯 Dart AOT · ARM64）

所有指标均由**编译后的纯 Dart AOT 二进制**在严格因果（`u < t`）条件下逐笔回放测得，不包含任何乘客类型、随机种子或序列长度泄漏；所有增量置信区间均为 **4,000 次用户级配对 Bootstrap 95% CI**。完整 JSON 原始结果见 [docs/experiments/apex/locked_eval.json](docs/experiments/apex/locked_eval.json)，分阶段消融见 [docs/experiments/apex/summary.md](docs/experiments/apex/summary.md)。

### 1. 七大锁死测试集全面对比

| 锁死基准切分 | 用户 / 查询 / 新站 | `Phase24` (`a90c7d9`)<br/>Top-1 / U5 / NLL | `v00c79ce` (前代)<br/>Top-1 / U5 / NLL / ECE | **AMIE-Apex v4 (`v2.7.0`)**<br/>Top-1 / U5 / NLL / ECE | 相对 `v00c79ce` 净提升（95% 用户 Bootstrap CI） |
|---|---:|---|---|---|---|
| **`audit`**（标准锁死集） | 120 / 11,520 / 1,407 | 78.16% / 11.51% / 1.0378 | 79.55% / 14.64% / 0.9740 / 0.0113 | **79.73% / 14.93% / 0.9561 / 0.0146** | Top-1 `+0.18%` `[-0.03,+0.40]` · NLL **`-0.0178`** `[-0.0231,-0.0125]` |
| **`final`**（标准盲测集） | 120 / 12,000 / 1,514 | 77.97% / 11.82% / 1.0593 | 78.72% / 14.27% / 1.0307 / 0.0095 | **79.23% / 14.86% / 0.9796 / 0.0146** | Top-1 **`+0.51%`** `[+0.22,+0.80]` · NLL **`-0.0510`** `[-0.0600,-0.0422]` |
| **`decision`**（决策评估集） | 120 / 11,520 / 1,439 | — | 79.28% / 14.38% / 0.9807 / 0.0046 | **79.55% / 14.11% / 0.9636 / 0.0113** | Top-1 `+0.27%` `[-0.03,+0.59]` · NLL **`-0.0171`** `[-0.0244,-0.0096]` |
| **`shift3`**（地理与作息迁移） | 120 / 5,112 / 963 | 54.23% / 0.93% / 2.5615 | 63.95% / 1.14% / 1.8202 / 0.0345 | **66.37% / 3.22% / 1.5902 / 0.0321** | Top-1 **`+2.43%`** `[+1.53,+3.33]` · U5 **`2.8×`** · NLL **`-0.2300`** `[-0.2474,-0.2132]` |
| **`perturb2`**（时钟/假期/长假扰动） | 120 / 6,581 / 805 | 73.12% / 0.37% / 1.5806 | 73.71% / 0.25% / 1.3762 / 0.0478 | **78.95% / 0.37% / 1.1900 / 0.0214** | Top-1 **`+5.24%`** `[+4.29,+6.27]` · NLL **`-0.1862`** `[-0.2119,-0.1618]` · ECE `2.2×` 优化 |
| **`realworld_locked`**（6 类真实分布外） | 156 / 13,728 / 1,499 | 71.80% / 2.07% / 1.6485 | 70.35% / 1.93% / 1.5356 / 0.0693 | **74.55% / 17.81% / 1.2392 / 0.0248** | Top-1 **`+4.20%`** `[+3.37,+5.03]` · U5 **`9.2×`** · NLL **`-0.2964`** `[-0.3453,-0.2480]` |
| **`zeroshot_ood`**（6 类训练全程未见模式） | 120 / 9,600 / 1,305 | 67.19% / 2.99% / 1.9092 | 66.56% / 3.22% / 1.8728 / 0.0922 | **70.89% / 2.76% / 1.5406 / 0.0160** | Top-1 **`+4.32%`** `[+2.70,+6.01]` · NLL **`-0.3322`** `[-0.4358,-0.2338]` · ECE **`5.8×`** 优化 |

> **关键观察**：在 `realworld_locked` 与完全未见的 `zeroshot_ood`（含三阶段季节切换、14 天双周周期、周末枢纽跨城、夜间三跳酒吧链、零换乘环线探索、高缺失率高频闪送等 6 类训练中从未出现的行为）上，旧版 `v00c79ce` 相对 `Phase24` 均出现 Top-1 退步与严重校准恶化（ECE 高达 `0.069–0.092`）；**AMIE-Apex v4** 不仅彻底消除退步，还将 Top-1 大幅拉升 **`+4.20% / +4.32%`**，NLL 暴降 **`-0.296 / -0.332 nats`**，校准误差 ECE 压至 **`0.016–0.025`**。

### 2. 验证集演进与关键消融（严格仅在验证集选型）

综合验证指标：`0.35·val + 0.20·shift_val + 0.20·perturb_val + 0.25·realworld_val`（均未接触任何锁死集）。

| 阶段 / 模型 | 综合验证 NLL ↓ | `val` NLL | `shift_val` NLL | `perturb_val` NLL | `realworld_val` NLL / U5 |
|---|---:|---:|---:|---:|---|
| 冻结前代 `v00c79ce` | `1.4216` | 1.0610 | 1.8951 | 1.4185 | 1.5498 / 2.60% |
| `E0_same_data`（v2 架构，与 `00c79ce` 完全同数据） | `1.4036` | 1.0690 | 1.7068 | 1.5567 | 1.5070 / 3.85% |
| `A1_no_set_attn`（消融：移除 Set-Transformer） | `1.3031` | 1.0763 | 1.6936 | 1.2961 | 1.3138 / 14.97% |
| `E1_full_d64`（v2 完整架构 + 1 层 Set-Transformer） | `1.2790` | 1.0420 | 1.6555 | 1.2577 | 1.3267 / 15.38% |
| `V4_d64_s101`（v4 架构，同 `base_extra` 数据） | `1.2809` | 1.0419 | 1.6456 | 1.2558 | 1.3437 / 15.70% |
| `V4_pfn_d64_s101`（v4 + 通用 PFN 先验） | `1.2696` | 1.0450 | 1.6509 | 1.2652 | 1.2823 / 17.80% |
| `V4_pfn_d96_s202`（v4 `d=96` 教师） | `1.2641` | 1.0467 | 1.6513 | 1.2614 | 1.2610 / 17.60% |
| `V4_pfn_d80_s303`（v4 `d=80` 教师） | `1.2637` | 1.0422 | 1.6484 | 1.2636 | 1.2662 / 18.30% |
| 五教师加权集成上限（Ensemble Ceiling） | `1.2531` | 1.0382 | 1.6430 | 1.2426 | 1.2504 / 17.05% |
| **`S_apex_v4_d96_kd`（最终发布单模型）** | **`1.2595`** | **1.0433** | **1.6476** | **1.2481** | **1.2595 / 17.26%** |

### 3. ARM64 端侧延迟、内存与数值一致性（同机单核实测）

| 模型 | 文件体积 | 总 FP16 参数 | 单次变化查询 p50 / p95 | 完整观测快照 p50 | 96 笔全量重建 p50 | 峰值 RSS | Python ↔ Dart 最大误差 |
|---|---:|---:|---:|---:|---:|---:|---:|
| 前代 `v00c79ce` | 155 KB | 76,829 | 966 μs / 1,089 μs | 980 μs | 83.3 ms | 76.1 MB | — |
| 候选 `S_apex_v4_d80_kd` | 1.11 MB | 205,574 | 871 μs / 1,163 μs | 876 μs | 80.9 ms | 75.8 MB | `< 2e-5` |
| **发布 `S_apex_v4_d96_kd`** | **1.19 MB** | **249,014** | **1,115 μs / 1,518 μs** | **1,121 μs** | **95.4 ms** | **78.1 MB** | **`5.36e-7`（均值 `3.58e-10`）** |

> 即使在 120Hz 高刷屏下（单帧预算 8.33 ms），AMIE-Apex v4 的单次完整预测也仅占 **~13% 单帧预算**，峰值内存与前代基本持平，模型体积不足 20 MB 红线的 6%。

---

## 隐私、安全与局限说明

- **100% 离线、零数据上传**：推理、路由计算、账本、足迹与自适应状态全部在本地设备完成，无任何联网遥测或云端推理请求。
- **严格零端侧反向传播**：模型权重在构建期冻结，端侧仅执行无梯度共轭贝叶斯更新、在线周期 BMA、H-BOCPD 与 Fixed-Share 专家权重演化。
- **红队安全不变量**：
  - 权重文件经 SHA-256 校验，防文件损坏或篡改；
  - 未知/非计费起点站严格安全回退传统规则，绝不误判为起点预测；
  - 暂停学习完整保留现有个人后验；原子重置与清空数据彻底清除内存遥测。
- **评测边界与诚实披露**：所有基准均基于真实上海地铁 415 站拓扑构造的合成与半合成人类移动仿真（含 6 类真实分布外与 6 类完全零样本分布外机制），无法直接等同于真实人群的长期线上表现；应用绝不采集真实用户数据用于回传训练。

---

## 项目目录结构

```text
SH-Metro-Toolbox/
├── assets/
│   ├── data/                   # 上海 415/435 站路网图谱、26 城离线图谱、车型库、研究曲线
│   └── models/
│       └── amie_foundation.bin # AMIE-Apex v4 冻结权重 + 415×415 uint8 路网表 (1.19 MB)
├── lib/
│   ├── data/engine/
│   │   ├── apex.dart           # AMIE-Apex v4 纯 Dart AOT 推理引擎
│   │   ├── amie_engine.dart    # 二进制加载、SHA-256 校验、遗留 ANP 兼容与张量账本
│   │   ├── amie_hybrid_ranker.dart # 动态路由、Fast Exit、Fixed-Share 与期望效用决策
│   │   ├── amie_fast_path.dart # 层次贝叶斯与 Flashback 情景记忆快速通道
│   │   ├── local_destination_ranker.dart # 传统规则基线与上海法定工作日历
│   │   └── commute_mental_model.dart # 首页/选站端到端候选建议集成
│   ├── data/network/           # 上海轨交最短路/少换乘路由、2026 计价与 26 城图谱
│   ├── features/               # 首页、票价、路网图、车型库、自动记账、出行智能观测台 UI
│   └── state/                  # ToolboxController 离线状态管理与备份恢复
├── ml/
│   ├── apex_features.py        # AMIE-Apex 非参数贝叶斯时序与空间特征（与 Dart 比特级对齐）
│   ├── apex_v4.py              # AMIE-Apex v4 纯 NumPy 精确解析反向传播与训练框架
│   ├── apex_distill.py         # 五教师集成与 Born-Again FP16 知识蒸馏管线
│   ├── export_apex.py          # FP16 权重 + u8 查找表二进制导出与 SHA-256 封装
│   ├── realworld_gen.py        # 6 类真实分布外基准（realworld_val / realworld_locked）
│   ├── pfn_prior.py            # Drift-Resilient PFN 通用结构化人类移动先验生成器
│   ├── zeroshot_ood_gen.py     # 6 类完全未见零样本 OOD 测试基准（严格仅评测）
│   ├── amie_replay.py          # 纯 Dart AOT 隔离编译与跨代回放框架
│   └── apex_eval_locked.py     # 全量锁死集评估与 4,000 次用户级配对 Bootstrap 检验
├── test/                       # 端侧引擎、Parity、红队安全、自动记账、观测台与交互测试
└── docs/                       # 技术文档、模型卡、实验记录、设计系统与版本发布日志
```

---

## 本地构建与复现

### 1. 构建应用（Flutter ≥ 3.47 / Dart ≥ 3.10）

```bash
flutter pub get
flutter analyze --no-fatal-infos
flutter test

# 正式版 Android APK（应用 ID: com.shmetro.toolbox）
flutter build apk --release

# 或隔离沙盒预览版（应用 ID: com.shmetro.toolbox.transit，独立本地数据）
SH_METRO_PREVIEW=1 flutter build apk --release --target-platform android-arm64
```

iOS 发布包由 GitHub Actions 在 `macos-latest` 自动构建（`flutter build ios --release --no-codesign`），推送 `v*` 标签会自动触发 [`.github/workflows/release.yml`](.github/workflows/release.yml) 同步发布 Android APK、iOS 未签名 IPA 与 `SHA256SUMS.txt`。

### 2. 复现 AMIE-Apex v4 训练、蒸馏与 Dart AOT 锁死评测（Python 3.11+ / NumPy）

```bash
# 1. 构建并缓存严格种子隔离的训练/验证/锁死特征集
PYTHONPATH=ml python3 ml/apex_cache.py
PYTHONPATH=ml python3 ml/zeroshot_ood_gen.py
PYTHONPATH=ml python3 ml/pfn_prior.py

# 2. 训练多样化 AMIE-Apex v4 教师模型（示例）
PYTHONPATH=ml python3 ml/apex_v4.py gradcheck
PYTHONPATH=ml python3 ml/apex_v4.py train V4_pfn_d96_s202 96 202 20 pfn
PYTHONPATH=ml python3 ml/apex_v4.py train V4_pfn_d80_s303 80 303 20 pfn
PYTHONPATH=ml python3 ml/apex_v4.py train V4_pfn_d64_s101 64 101 20 pfn
PYTHONPATH=ml python3 ml/apex_v4.py train V4_d64_s101 64 101 24 base_extra

# 3. 五教师软目标生成与 Born-Again 单学生蒸馏
PYTHONPATH=ml python3 ml/apex_distill.py soft
PYTHONPATH=ml python3 ml/apex_distill.py student S_apex_v4_d96_kd 96 6 0.65 0.0013 702 V4_pfn_d96_s202

# 4. 导出冻结二进制模型并运行纯 Dart AOT 锁死集回放与 Bootstrap 检验
PYTHONPATH=ml python3 ml/export_apex.py build/apex_exp_v4/S_apex_v4_d96_kd assets/models/amie_foundation.bin
PYTHONPATH=ml python3 ml/amie_replay.py current audit final shift3 perturb2 decision
PYTHONPATH=ml python3 ml/apex_eval_locked.py current docs/experiments/apex/locked_eval.json
```

---

## 版本演进与致谢

- **v2.7.0**（当前）：推出 **AMIE-Apex v4**（11 假设周期 BMA + H-BOCPD + 4 路空间元解码器 + 2 层竞争 Set-Transformer + 异方差自适应温度 + 五教师蒸馏），锁死集全线突破。
- **v2.6.0 / v2.6.1**：重构「出行智能观测台」6 阶段实时推理剧场、物理弹簧动效、权重显微镜与候选分解面板。
- **v2.5.x 及更早**：引入 AMIE 无梯度 ANP / Phase24 基座、26 城离线图谱、无打扰自动记账与在役车型打卡系统。完整历史文档与图表参见 [`docs/releases/`](docs/releases/) 与 [历史基座 README](https://github.com/zy839971925-zyy/SH-Metro-Toolbox/blob/a90c7d9c8d89983f4c4176c984260e9270f5727c/README.md)。

项目界面组件基于 [prism_ui](https://github.com/chen08209/prism_ui)，数字指标采用 D-DIN 字体，相关许可说明见上游项目与仓库声明。
