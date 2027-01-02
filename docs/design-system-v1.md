# 设计系统与重构方案

> 本文最初为 Compose 版方案（v1），2.0 已改用 Flutter + prism_ui 落地。令牌与组件的唯一实现位置：
> - 色彩 / 字体 / 间距 / 圆角 / 动效：`lib/design/tokens.dart`
> - 图标：`lib/design/glyphs.dart`
> - 组件：`lib/widgets/`（core 基础件、controls 控件、page 页面骨架与 Toast）
> 文中提到的 Compose API（spring / AnchoredDraggable 等）在 Flutter 中分别对应 SpringSimulation、prism 的 showSheet / ElasticPress / LiquidGlass。

## 0. 现状摸底（代码 × 录屏）

- **技术栈**：Android 端为 Jetpack Compose（Kotlin 2.3.20，Compose BOM 2025.05.00，minSdk 26），仓库另有一套 SwiftUI iOS 端。录屏为 Android（1280×2772）。Framer Motion / Vaul / Sonner 的理念会用 Compose 原生物理动画（`spring` / `Animatable` / `AnchoredDraggable` / `LookaheadScope`）等价实现，不引入 Web 依赖。
- **视觉外壳集中在 3 个文件**：`RelayTheme.kt`（393 行）、`RelayComponents.kt`（883 行）、`RelayHaptics.kt`；12 个 Screen 全部调用 `Relay*` 组件。业务在 `data/` + `viewmodel/`（约 3,500 行），**本次一行不动**。
- **两处需要纠偏的考据**：
  1. 中文字体 `Panel12RelayIndustrialR8` 并非虚构：文件真实存在（7,096,564 字节，33,063 个字形），并通过 `buildRelayAnnotatedString` 逐字切换生效。移除结论不变，额外收益是 APK 约瘦 6.8 MB，长列表也不再逐字分段构建 Span。
  2. `D-DIN` **不是等宽数字**：0–9 字宽在 329–512 之间（“1”最窄），且无 `tnum` 特性，直接写 tabular-nums 不会生效。方案见 §3。
- **录屏补充发现（清单外）**：Tab 切换时新旧页面半透明叠影（`AnimatedContent` 交叉淡入 + 透明页背景透出马赛克）；「车型立绘」仅约 56dp，被元信息挤成配角；票价页右上 `ⓘ`、首页/线路/车辆右上 `☰` 实为「备份」，语义与图标不符。
- **对比度实测**（WCAG 相对亮度）：现有白字仅 3 条线路做了深色字例外。24 条线中 **15 条白字 < 4.5:1**：2(2.36) 3(1.42) 6(4.17) 7(2.85) 8(2.89) 9(1.90) 10(2.00) 13(2.51) 14(3.94) 15(1.76) 16(1.72) 18(2.59) 浦江(2.05) 磁浮(4.07)，以及原本只靠白字的 6 号线。

## 1. 信息架构

- 底部 4 Tab 保持：**首页 · 票价 · 线路 · 车辆**（与现有 `MetroTab` 一一对应，不改路由逻辑）。
- **右上角统一为唯一的「设置」齿轮**，四个根页位置、图标、语义完全一致；「备份与同步」「票价规则」收进设置页分组（设置页本就有这两行）。
- 上下文入口就地化：票价卡内放「规则」文字链接；线路页「同步次卡」放在足迹卡内。
- 子页面统一：左上返回（48dp 热区）+ 居中标题；Sheet 类（选站、编辑记录、车号档案）改为手势抽屉，不再用「取消/关闭」按钮式全屏弹窗。

## 2. 色彩 Token（浅/深独立定义，禁止反色）

| Token | 浅色 | 深色 | 用途 |
|---|---|---|---|
| `bg.canvas` | #F4F4F6 | #0E0E10 | 页面底（深色不用纯黑，避免 OLED 拖影） |
| `bg.elev1` | #FFFFFF | #1C1C1F | 卡片 |
| `bg.elev2` | #F0F0F3 | #26262A | 卡内分组/输入框/分段轨道 |
| `bg.elev3` | #FFFFFF | #2E2E33 | 抽屉、分段选中滑块、Toast |
| `glass.bar` | elev1 @ 78% + blur 24dp | elev1 @ 72% + blur 24dp | 底栏/顶栏（API 31+ 模糊，以下降级为 94% 实色） |
| `separator` | #3C3C43 @ 12% | #FFFFFF @ 10% | 仅列表行间 0.5dp 发丝线 |
| `label.primary` | #111114 | #F5F5F7 | 正文/数字 |
| `label.secondary` | #6B6B73（5.28:1） | #A1A1A8（6.62:1） | 说明文字 |
| `label.tertiary` | #8E8E95 | #7C7C84 | 仅占位/禁用（豁免级） |
| `accent` | #0A5FD8（白字 5.77:1） | 填充 #2E6BE6（白字 4.81:1）/ 文字 #6EA4FF（6.81:1） | 主按钮、选中态、链接 |
| `success` | #1A7F45（5.04:1） | #4ED189（8.75:1） | 「月省 ¥36.6」、回本 |
| `warning` | #A75400 | #FFB054 | 调价上浮「+¥2」 |
| `danger` | #C9262E | #FF6B6B | 清空/删除 |

- **深色主按钮不再是米白大色块**：一律 accent 中明度填充；分段选中态用 `elev3` 滑块 + 主文字色，不用高亮反白。
- **轨交色体系**：
  - 线路徽章：官方色填充，字色自动取 `#FFFFFF` 与 `#111114` 中对比度高者；实测 24 条全部 ≥ 4.52:1（6 号线、14 号线、磁浮切为深字）。
  - 大面积不铺线路色：卡片一律中性底，线路仅以「左侧 3dp 色条 + 徽章」出现。
  - 线路色作文字时，浅色模式压暗到 OKLCH L ≤ 0.55，深色模式提亮到 L ≥ 0.75，保证 ≥ 4.5:1（如 3 号线黄在浅色下变为暗金）。
  - 构建期单元测试遍历 24 线 × 2 模式断言对比度，防回归。

## 3. 字体

- 中文：`FontFamily.Default`（红米 HyperOS 自动走 MiSans，其它机型为 Noto Sans CJK），靠字重拉开层级，不再逐字切字体。
- 数字：保留 D-DIN 作票价/里程/车号的品牌数字。
  - 首选：用 fontTools 生成 **D-DIN Tabular** 衍生字体，把 0–9 统一为 512 单位字宽并居中字形（OFL 衍生须改名）。
  - 备选：数字滚动组件按最宽字形固定槽宽。
- 字号阶梯（sp / 行高 / 字重）：
  - Large Title 30/36/700，Title 22/28/600，Headline 17/22/600
  - Body 15/22/400，Subhead 13/18/500，Footnote 12/16/400，Caption 11/14/500
  - 数字：Hero 44（¥6）、Metric 24、Inline 15，全部为 D-DIN Tabular。

## 4. 空间、圆角、层级

- 4pt 网格：间距 4/8/12/16/20/24/32/40；页边距 16，卡内边距 16，卡间距 12，分区间距 28。
- 圆角：徽章 6 · 输入/芯片 10 · 按钮 14 · 卡片 20 · 抽屉顶 28。用连续曲率（squircle，平滑度约 0.6）自定义 Shape，替代标准圆弧。
- 层级规则：**卡片嵌套 ≤ 2 层**（elev1 卡 → elev2 分组），全局取消 1px 描边与马赛克底纹；浅色模式 elev1 加极淡阴影（y2 / blur8 / 4%），深色模式只靠明度差。
- 触控：所有可点控件 ≥ 48×48dp（Android 规范，大于 44pt），包括 Stepper、线路芯片、复选、车号格、区间胶囊；视觉小的控件用热区外扩。

## 5. 动效 Token

| Token | 参数 | 场景 |
|---|---|---|
| `spring.snappy` | damping 0.9 / stiffness 700 | 按压回弹、开关、复选 |
| `spring.smooth` | 0.86 / 380 | Tab 指示器、分段滑块、布局变化 |
| `spring.gentle` | 0.78 / 420 | Toast 入场、抽屉落位 |
| `fade.fast/base/slow` | 120 / 200 / 280ms，标准缓动 (0.2,0,0,1) | 透明度 |
| `stagger` | 每项 24ms，最多 8 项，位移 8dp + 渐显 | 列表入场 |

- 按压：缩放 0.97 + 背景加深 4%，配合现有 `RelayHaptics` 映射（轻触 / 确认 / 拒绝）。
- Tab 切换：页面背景改实色，改为 fade-through（旧页 90ms 淡出后新页 200ms 淡入），根治叠影；底栏胶囊指示器以 `spring.smooth` 滑动。
- 数字跳动：沿用逐位滚动思路，改为固定槽宽，消除抖动。
- **减弱动效**：读取系统「移除动画」/ `ANIMATOR_DURATION_SCALE == 0`，提供 `LocalReducedMotion`；开启后弹簧改为瞬切，只保留 ≤ 120ms 淡入淡出，无位移、无缩放、无错峰。

## 6. 关键组件改造

- **GlassTabBar**：毛玻璃底栏、滑动胶囊指示器，图标 + 标签常显，适配手势导航安全区。
- **Toaster（Sonner 式）**：底栏上方 12dp 弹出，最多堆叠 3 条（后者缩放 0.94 并下沉）；可下滑关闭，带成功/错误图标；**永不遮挡顶部标题与线路 Tab**。
- **Sheet（Vaul 式）**：中/大两档停靠，拖拽跟手、速度阈值关闭、背景 scrim 联动；用于选站、编辑记录、车号档案、留存卡。
- **SegmentedControl**：elev2 轨道 + elev3 滑块弹簧滑动，每段高 36dp，热区 48dp。
- **Stepper（票价 ±）**：48dp 圆形按钮，支持长按连发，到边界时变为禁用态并给拒绝触感。
- **LineChipBar**：横向滚动线路选择，选中为徽章填充 + 外圈；进度显示为徽章下 2dp 细进度，不再写「0%」文字墙。
- **StationRail（线路打卡双层结构）**：
  - 竖向轨道：站点为圆形节点，换乘徽章在右侧。
  - 两站之间放独立的**区间胶囊**「A 站 ↔ B 站 · 1.6 km」，整行 48dp 可点。
  - 已打卡区间的轨道段填充线路色，未打卡为分隔灰，站点与区间的归属一眼可辨。
- **TrainHeadCard（立绘为主角）**：立绘放大至 96dp 高，放在 elev2 柔底板上；车型编号用 D-DIN，元信息降为 Footnote；车号网格每格 48dp，已打卡为线路色描边填充。
- **ProgressBar**：取消斜线填充，改为 6dp 圆角轨道，用 accent / success 色。
- **状态全集**：Hover（外接设备）/ Pressed / Focus（键盘可见焦点环 2dp accent）/ Disabled（38% 透明）/ Empty（插画占位 + 一句引导 + 主操作）/ Loading（骨架屏微光，减弱动效时为静态）。

## 7. 页面落地顺序

1. **P0** 新主题与组件库：`ui/design/` 下的 Tokens、Typography、Shapes、Motion、Components；旧 `Relay*` 改为适配层并逐步下线。
2. **P1** 首页 + 票价计算器。
3. **P2** 全路网线路打卡（StationRail、站点清单）。
4. **P3** 在役车辆打卡（车号库、立绘卡、技术档案 Sheet）。
5. **P4** 登记乘车 / 次卡精算 / 留存卡。
6. **P5** 设置（删除电路示意图与网格浓度选项）、备份同步、规则页、选站 Sheet。
7. **P6** 自检：
   - 393dp 视口浅/深色截图测试（Roborazzi，JVM 端无需模拟器）；
   - 24 线对比度单测；
   - 热区扫描（任何可点节点 < 48dp 即失败）；
   - 减弱动效模式回归；
   - 旧版 JSON 备份导入导出往返测试。

**兼容红线**：`AppPreferences` 的 `relayPalette` / `gridStyle` 枚举字段原样保留（旧备份可读），新 UI 只是不再读取网格项；业务层与 JSON 结构零改动。