# 申通工具箱 · SH Metro Toolbox (`v2.9.0`)

[![Release v2.9.0](https://img.shields.io/github/v/release/zy839971925-zyy/SH-Metro-Toolbox?label=Release&color=4F46E5)](https://github.com/zy839971925-zyy/SH-Metro-Toolbox/releases/tag/v2.9.0)
[![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20iOS-0F172A)]()
[![Offline](https://img.shields.io/badge/Runtime-100%25%20Offline%20Dart%20AOT-059669)]()
[![Engine](https://img.shields.io/badge/Model-AMIE--Apex%20v4%20%2B%20Online%20RSI%20v2-7C3AED)](docs/paper/AMIE-Apex-v4-Technical-Report.md)

**申通工具箱（SH Metro Toolbox）** 是一款专为上海轨道交通通勤者与轨交爱好者打造的 **100% 离线双端工具箱（Flutter Android / iOS）**。它把精确离线票价与路径规划、通勤记账与月度省钱精算、**全路网区间 + 单站独立打卡**、**57 款上海在役地铁深度车辆百科**、**统一权限管理中心**、零打扰自动记账、**脱敏行程训练数据集导出**，以及端侧无梯度概率出行智能引擎 **AMIE-Apex v4 + 城市语义先验 + 端侧自防护在线自进化（Online RSI v2）** 融为一体——不依赖任何云端服务器，不上传任何个人乘车数据。

[下载 v2.9.0 正式版](https://github.com/zy839971925-zyy/SH-Metro-Toolbox/releases/tag/v2.9.0) · [arXiv 风格技术白皮书 / 论文](docs/paper/AMIE-Apex-v4-Technical-Report.md) · [AMIE-Apex v4 架构速览](docs/amie-apex.md) · [完整评测数据](docs/experiments/apex/summary.md) · [设计系统](docs/design-system.md) · [v2.9.0 更新日志](docs/releases/v2.9.0.md)

---

## 应用界面预览

| 首页 · 通勤入口 | 路线与票价精算 | 全路网地图与足迹 | 在役车型与打卡 |
|---|---|---|---|
| ![浅色首页](docs/screens/v290/home_light.png) | ![深色票价](docs/screens/transit/fare_dark.png) | ![浅色线路](docs/screens/v290/network_light.png) | ![深色车辆](docs/screens/transit/fleet_dark.png) |

| 出行智能 · 推理路径 | 注意力与周期后验 | 权重显微镜（真实张量） | 对照实验与学习曲线 |
|---|---|---|---|
| ![推理路径](docs/screens/transit/console_graph_dark.png) | ![细节](docs/screens/transit/console_detail_light.png) | ![权重显微镜](docs/screens/transit/console_tensor_dark.png) | ![实验](docs/screens/transit/console_lab_light.png) |

---

## v2.9.0 使用提示

- 首页保留查路线与记账入口，家、公司、学校在「设置 → 常去地点」管理。选好出发站后，还可以直接按赶车、逛街、游玩、就医、去高校和看展筛选车站。
- 「线路 → 路网图」可点击站名或一键放大市中心。底图是离线示意图。
- AMIE-Apex 沿用原有权重，根据个人历史调整新站概率和近期通勤偏好。详见[新版对照回放与局限](docs/intent-290.md)。下方 v4 基准保留原评测口径。

| 路网细节 | 设置 | 删除确认 |
|---|---|---|
| ![市中心](docs/screens/v290/center_dark.png) | ![设置](docs/screens/v290/settings_light.png) | ![滑动删除](docs/screens/v290/confirm_dark.png) |

## 核心功能深度介绍

### 1. 离线票价、里程与双路径规划引擎
- **完整上海轨交图谱**：内置上海 415 座计费站（全地图 435 节点）的精确站间里程、换乘关系与 2026 年阶梯票价体系，断网或地铁隧道内毫秒级响应。
- **最短里程 vs. 最少换乘同屏比选**：基于优先队列多目标最短路自动生成双方案，支持展开完整停靠站序、同里程直达优先、一键反向查询，以及**进站前/出站后公交换乘优惠联算**。
- **极速智能选站**：支持站名、拼音全拼、首字母与线路号模糊检索；选定出发站后，由 **AMIE-Apex v4** 结合附近车站与当前时间即时排序高命中率目的地，一键直达票价页。

### 2. 通勤账本、电子次卡与月度方案精算
- **一滑登记行程**：在票价页可直接登记单程或往返记录，支持微调实际票价与公交换乘折扣，自动沉淀常用固定路线与最近查询。
- **次卡跟踪与省钱方案比较**：实时记录电子计次卡余量、有效倒计时与单次折算成本，并依据用户真实历史出行分布横向对比「普通累进折扣 / 计次卡 / 联票」月度支出，避免盲目购卡。
- **全本地 JSON 备份与迁移**：设置页可随时导出完整账本、足迹与车辆打卡数据并跨设备恢复，全程无账号、无云同步。

### 3. 全路网足迹点亮（区间 + 单独选站打卡）与 57 款地铁深度百科
- **区间打卡 + 单站独立打卡三入口融合（`v2.8.0` 新增）**：
  - **线路打卡页双模式**：一键切换「区间打卡 / 单站打卡」，或在区间模式下点选任意车站于底部浮栏直接「只打卡此站」，并支持按整线批量单站打卡；
  - **435 站独立选站快选窗 & 搜索直打**：顶部「选站打卡」弹窗支持按 24 条线筛选与拼音快搜连续点亮单个车站，搜索结果行也可 1 次点击直接打卡；
  - **2D 全路网交互地图直打**：点击 2D 矢量拓扑图上任意车站，底部浮卡直接提供「打卡本站 / 取消单站打卡」，实时点亮节点并与完整 JSON 备份无缝同步。
- **57 款上海地铁深度车辆百科（`v2.8.0` 全面扩充）**：完整收录上海 24 条线全部 57 款在役车型与 1,315 列车号库，每款车型均提供**车迷标签、供电受流、牵引逆变系统（西门子/阿尔斯通/庞巴迪/日立/中车时代电气）、车体尺寸与定员、车门与内饰设施、牵引启动电音与声学辨识、发展扩编历程与实拍看点**；支持直接搜索 `鼓型`、`第三轨`、`塞拉门`、`木纹`、`无线充电`、`胶轮`、`复兴号` 等技术关键词直达对应车型。
- **脱敏行程数据集导出（`v2.8.0` 新增）**：在「设置 → 数据与实验功能 → 本机备份与跨设备同步」与「出行智能 → 控制」中支持自愿导出纯脱敏行程序列（`amie_trip_dataset_v1`，剥离金额/备注/次卡/GPS/设备标识，可选按整周匿名化日期），方便提交给开发者用于真实分布评测与下一代 AMIE 模型持续优化。
- **26 城离线图谱（多城市实验模式，默认关闭）**：内置 26 座城市 WGS-84 离线车站坐标图谱，开启后可切换跨城车型目录与跨城记账；关闭后自动隐藏外地记录但无损保留原始数据，且上海计价与 AMIE 模型始终严格隔离，杜绝跨城污染。

### 4. 统一权限管理中心与零打扰自动记账（可选授权）
- **统一权限管理（`v2.8.1` 新增）**：在 **设置 → 权限管理** 一站式查看与授权前台/后台定位、Android 通知使用权、电池优化与 iOS 快捷指令自动化；初次安装默认直接开启零权限端侧 AI 模型（AMIE-Apex），并在首页提供可一键关闭的轻量引导卡提示用户按需开启自动记账与定位。
- 在「设置 → 自动记账」开启后，Android 通过通知使用权采集支持的交通通知，iOS 通过快捷指令的「交易」自动化调用「记录轨交/公交行程」。回到应用时同步本机队列。识别依赖系统是否提供触发和站名。
- 全自动模式会直接登记可计价且起讫明确的行程。半自动模式、缺站、定位推测或外部链接需在首页核对。多笔待确认支持前后切换，晚到的完整通知可补全同一笔金额记录。

### 5. 出行智能观测台（AMIE Observatory）
- 在 **设置 → 出行智能** 中内置 6 阶段实时前向推理剧场，所有数值 100% 取自当次真实 Dart AOT 推理：
  - **动态路由与熵计**：实时展示 Fast Exit（`H ≤ 0.55` 且 `n ≥ 6`）、深度神经推理与期望效用弃权保护路径。
  - **11 假设周期后验 + 四路空间专家权重**：可视化查看模型在线推断出的法定工作日 / 倒班周期后验，以及四路空间解码器的实时混合占比。
  - **候选贡献分解与权重显微镜**：逐站拆解先验、贝叶斯、Flashback、Repeat 与 Explore 贡献，并将冻结模型中真实 FP16 权重矩阵（`W_MEM`、`W_SET`、`W_GEO`、`W_ROLE`、`W_GATE`、`NODES`）渲染为发散色热力纹理与分布直方图。
  - **一键红队控制**：支持暂停学习（无损保留已有后验）、原子重置个人后验、任意站点测试推理与导出完整 JSON 诊断报告。

---

## AMIE-Apex v4：基准评测全景（纯 Dart AOT · ARM64）

> 全部指标均由编译后的 **纯 Dart AOT 二进制** 在严格因果（$u < t$）、零特征泄漏条件下逐笔回放测得；完整数学推导、实验协议与 4,000 次用户级配对 Bootstrap 95% 置信区间请参阅 [**arXiv 风格技术白皮书**](docs/paper/AMIE-Apex-v4-Technical-Report.md)。

### 1. 七大锁死基准全面对比（70,061 笔严格因果查询）

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/apex_01_locked_arena_dark.png">
  <img alt="AMIE-Apex v4 七大锁死基准总览" src="docs/charts/apex_01_locked_arena_light.png" width="100%">
</picture>

- **常规锁死集全胜**：`audit` / `final` / `decision` 全部刷新纪录，Top-1 达 **79.73% / 79.23% / 79.55%**，NLL 降至 **0.9561 / 0.9796 / 0.9636**。
- **极端压力与分布外大幅拉开代差**：地理迁移 `shift3` Top-1 **`+2.43%`**（NLL `-0.230`），时钟/假期扰动 `perturb2` Top-1 **`+5.24%`**（NLL `-0.186`），真实分布外 `realworld_locked` Top-1 **`+4.20%`**（NLL `-0.296`），训练全程未见的零样本 `zeroshot_ood` Top-1 **`+4.32%`**（NLL **`-0.332`**）。

### 2. 分布外概率校准（ECE）与未见新站零样本召回

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/apex_02_ood_frontier_dark.png">
  <img alt="分布外校准前沿与未见新站召回跃升" src="docs/charts/apex_02_ood_frontier_light.png" width="100%">
</picture>

- **彻底根治 OOD 过自信**：前代 `v00c79ce` 在 `realworld_locked` 与 `zeroshot_ood` 上相对 `Phase24` 均出现 Top-1 退步与 ECE 恶化（`0.069–0.092`）；**AMIE-Apex v4** 将零样本 ECE 压低 **`5.8×`** 至 **`0.0160`**。
- **未去过新站召回跃升 `9.2×`**：依靠内置 `415×415` 精确路网表与四路空间元解码器，`realworld_locked` 未见新站 Top-5 从 `1.93%` 飙升至 **`17.81%`**，`shift3` 提升 **`2.8×`**。

### 3. 架构演进、控制消融与五教师蒸馏增益

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/apex_03_ablation_evolution_dark.png">
  <img alt="架构演进与五教师蒸馏排行榜" src="docs/charts/apex_03_ablation_evolution_light.png" width="100%">
</picture>

- **逐项可控验证**：仅升级架构（`E0_same_data`）即降 `-0.018 nats`；移除跨候选 Set-Transformer（`A1_no_set_attn`）会损失 `+0.0241 nats`；叠加精确跳数核、异方差自适应温度与 Drift-Resilient PFN 通用先验后单教师达 `1.2637`；最终经 **5 教师 Born-Again 蒸馏** 的单模型 `S_apex_v4_d96_kd` 压至 **`1.2595`**，**单模型收回 5 教师集成 96.2% 收益**。

### 4. 端侧帕累托前沿：延迟、体积、内存与数值一致性

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/charts/apex_04_pareto_latency_dark.png">
  <img alt="端侧效率帕累托前沿与工程指标仪表盘" src="docs/charts/apex_04_pareto_latency_light.png" width="100%">
</picture>

---

## 技术深度拆解：AMIE-Apex v4 内部原理

> 完整公式推导、梯度检验、误差剖析与 14 篇参考文献见 [**AMIE-Apex v4 技术白皮书（arXiv 风格）**](docs/paper/AMIE-Apex-v4-Technical-Report.md)。

```mermaid
flowchart TD
    IN["严格因果历史 (u < t, ≤96 笔) + 起点 o + 上海时间 t"] --> M0["Module 0: 零梯度非参数贝叶斯时序核"]
    IN --> TBL["415×415 紧凑 uint8 精确路网表 (688.9 KB)<br/>km_u8 · hop_xfer_u8 · rank_u8 · rad_u8"]

    subgraph BAYES["在线统计与变点推断 (46d 查询 / 44d 候选)"]
        M0 --> BMA["11 假设在线周期 BMA (全量 + γ=0.86)<br/>法定工作日 / 周一至五 / day%7 / 2..6d / 做二休二 + 因果惊奇度 ema_nll"]
        M0 --> BOCPD["精确 H-BOCPD (全量 + 同工作日) · 圆形时钟 KDE · 长间隔前后一致性 · 16h 跨午夜返程锚"]
    end

    TBL & BAYES --> MB["Module B: 四路自适应空间元解码器 + 异方差温度 τ_sp(q)<br/>Role+Grav+Rad (31d) · Rad+Corridor 无角色 (26d) · Pure-Topo 无先验 (21d) · Uniform (≥0.004)"]
    MB & BAYES --> MA["Module A: 两层 Pre-Norm RMSNorm 竞争 Set-Transformer (4H · d=96)<br/>相对对比 (h_i − h_max) + 异方差记忆温度 τ_mem(q) + Softcap(±10) + Dirichlet 熟站底限"]
    MA & MB & BAYES --> MC["Module C: 三路 EPR 互斥门控 + Good-Turing 探索底限 0.25/(n_dir+10)<br/>P_final = π_0·P_mem + π_1·P_sp + π_2·P_nov"]
    MC --> OUT["期望效用选择性决策 → 首页/选站推荐 & 观测台 26 维实时遥测"]
```

### 六大关键技术机制

1. **11 假设在线周期 BMA + 因果惊奇度仪表**：同时在无折扣（$\gamma=1.0$）与指数折扣（$\gamma=0.86$）两条轨道上在线维护 11 类周期/日历假设的对数边际似然，显式输出获胜假设族后验与预序惊奇度 $\text{ema\_nll}$——模型无需硬编码即可在上下文中自动辨别法定工作日通勤、单双周/自定义休假、医院 5/6 天跨午夜倒班与做二休二。
2. **精确 H-BOCPD + 长间隔一致性判别**：运行 Adams & MacKay 层次在线变点检测（$\lambda=0.035$）应对搬家/换工作等突变；同时比对 `>14 天` 长间隔前后的直达余弦一致性 `gap_agree`，精准区分「长假归来（沿用旧习惯）」与「搬家迁移（快速切向新锚点）」。
3. **O(1) 位压缩路网表与零增量精确跳数核**：4 张 `415×415` `uint8` 查找表总计仅 `688.9 KB`（其中 `hop_xfer_u8 = (min_xfer << 6) | min(hop, 63)` 单字节同时编码精确换乘次数与站间跳数），通过 256/64 项预计算 LUT 在单次缓存局部 415 站循环内完成 Simini 辐射律、Noulas 排位距离、公里重力与 $\exp(-\text{hop}/10)$ 跳数核计算。
4. **唯一 OD 对经验贝叶斯空间对齐**：严格在**去重唯一 OD 对**上估计用户的先验、同线、近邻、重力与辐射对齐因子，避免高频重复通勤淹没真实空间探索偏好。
5. **异方差上下文自适应温度与贝叶斯不确定性底限**：
   - 记忆分支与空间专家分别预测上下文温度 $\tau_{\text{mem}}(q)\in(0.40,1.80)$、$\tau_{\text{sp}}(q)\in(0.50,1.75)$，叠加 Gemma-2 软截断（$\pm 10/\pm 8$）；
   - 熟站平滑 $\epsilon_m = 0.06/(n_{\text{dir}}+6)$ 与 Good-Turing 新站底限 $f_{\text{nov}} = 0.25/(n_{\text{dir}}+10)$ 从数学上杜绝极端过自信。
6. **Drift-Resilient PFN 通用先验 + 联动行为 Dropout + 五教师蒸馏**：训练期同步在查询与候选侧屏蔽 `workingDay` 相关信号（`work_drop=0.18`）并叠加无偏条件新站辅助梯度（仅作用于 Module B）；最终将 5 位跨宽度/跨先验教师（`d=96/80/64` + `v2/v4`）经 Born-Again 蒸馏压缩进单一 `1.19 MB` SHA-256 锁定二进制，并保留遗留 ANP/Phase24 兼容张量。

---

## 隐私、安全与诚实披露

- **100% 离线零回传**：个人行程、偏好与自适应后验永不离开设备；端侧严格零反向传播。
- **SHA-256 与红队不变量**：加载权重时强制校验 SHA-256（任意篡改立即拒绝）；未知起点站自动安全回退传统规则；暂停学习无损保留个人后验。
- **评测局限说明**：所有基准均为基于真实上海地铁 415 站图谱构造的合成/半合成人类移动仿真（含 12 类真实及完全未见分布外机制），不等同于真实人群长期线上日志表现。

---

## 本地构建与复现

```bash
# 1. 构建并测试 Flutter 应用（Flutter >= 3.47 / Dart >= 3.10）
flutter pub get
flutter analyze --no-fatal-infos
flutter test
flutter build apk --release                     # 正式版: com.shmetro.toolbox
SH_METRO_PREVIEW=1 flutter build apk --release  # 预览沙盒: com.shmetro.toolbox.transit

# 2. 复现 AMIE-Apex v4 训练、五教师蒸馏、导出与纯 Dart AOT 锁死评测
PYTHONPATH=ml python3 ml/apex_cache.py && PYTHONPATH=ml python3 ml/zeroshot_ood_gen.py && PYTHONPATH=ml python3 ml/pfn_prior.py
PYTHONPATH=ml python3 ml/apex_v4.py gradcheck
PYTHONPATH=ml python3 ml/apex_v4.py train V4_pfn_d96_s202 96 202 20 pfn
PYTHONPATH=ml python3 ml/apex_distill.py soft
PYTHONPATH=ml python3 ml/apex_distill.py student S_apex_v4_d96_kd 96 6 0.65 0.0013 702 V4_pfn_d96_s202
PYTHONPATH=ml python3 ml/export_apex.py build/apex_exp_v4/S_apex_v4_d96_kd assets/models/amie_foundation.bin
PYTHONPATH=ml python3 ml/apex_eval_locked.py current docs/experiments/apex/locked_eval.json
PYTHONPATH=ml python3 ml/generate_apex_charts.py
```

---

## 文档索引与致谢

- [arXiv 风格技术白皮书 / 论文](docs/paper/AMIE-Apex-v4-Technical-Report.md) · [AMIE-Apex v4 架构速览](docs/amie-apex.md) · [锁死基准与消融明细](docs/experiments/apex/summary.md) · [模型卡](docs/amie-model-card.md) · [数据卡](docs/amie-data-card.md) · [设计系统](docs/design-system.md) · [历史版本日志](docs/releases/)
- 项目界面组件基于 [prism_ui](https://github.com/chen08209/prism_ui)，数字指标采用 D-DIN 字体，许可说明详见上游项目与仓库声明。
