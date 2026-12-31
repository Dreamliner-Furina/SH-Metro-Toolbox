# 申通工具箱 · SH Metro Toolbox

上海轨道交通离线通勤与车迷工具箱。**2.0 起改为 Flutter 单代码库**，iOS 与 Android 共用同一套界面：液态玻璃导航坞、按压形变按钮、弹簧动效全部双端一致。

## 一眼看懂仓库

```text
.
├── lib/                      应用源码（Dart）
│   ├── main.dart             入口
│   ├── app/                  应用外壳：主题、导航坞、Tab 切换、中文文案
│   ├── design/               设计令牌（色彩 / 字体 / 间距 / 动效）与图标
│   ├── widgets/              通用组件：卡片、形变按钮、步进器、线路徽章、Toast、页面骨架
│   ├── features/             各页面，一个文件夹一个功能
│   │   ├── home/             首页：当前次卡、回本进度、一键再记
│   │   ├── fare/             票价：2026 新票价、换乘路线、月度参考
│   │   ├── map/              线路：24 线全路网区间打卡（站点 + 区间胶囊）
│   │   ├── fleet/            车辆：57 种在役车型、1315 列车号打卡
│   │   ├── ride_log/         登记乘车、次卡录入
│   │   ├── planner/          次卡精算与方案对比
│   │   ├── archive/          次卡到期留存卡
│   │   ├── settings/         设置、备份与同步
│   │   ├── policy/           2026 官方票价与规则
│   │   └── common/           选站抽屉等共享页面件
│   ├── data/                 业务数据与算法（不含任何界面代码）
│   │   ├── models/           数据模型 + 备份 JSON 编解码
│   │   ├── network/          路网：最短路、线路排序、区段结构
│   │   ├── engine/           计费引擎：9 折、换乘、次卡、回本、调价对冲
│   │   └── fleet/            在役车型与车号库
│   └── state/                状态中枢：持有数据、原子化落盘
├── assets/
│   ├── data/                 路网 JSON（19 线次卡网 + 24 线全路网）
│   ├── train_heads/          58 张车头立绘
│   └── fonts/                D-DIN Tabular（等宽数字，仅用于票价 / 里程 / 车号）
├── test/
│   ├── core_engine_test.dart 核心算法回归测试（与 1.x 数值一致）
│   └── visual/               截图自检（手动运行）
├── tool/                     辅助脚本（生成等宽数字字体）
├── docs/                     设计系统说明
├── android/  ios/            Flutter 平台工程（一般无需改动）
└── legacy/                   1.x 原生代码归档（Compose / SwiftUI），不参与构建
```

## 功能

1. **2026.12.01 票价与次卡精算**：分段里程票价（0–4 km ¥3 … 50 km 以上每 15 km +¥1），与旧规对比；35 / 45 / 60 / 90 次卡、自然月满 90 元 9 折、120 分钟公交↔地铁换乘立减 1 元；超出次数「常规补差 / 续购最优（动态规划）」；调价对冲测算。
2. **已购次卡追踪**：剩余次数与天数、按时间顺序逐笔记账的回本进度、一键「同路线 +1 / 记返程 +1」、到期留存卡。
3. **24 线全路网打卡**：435 站、530 个区间；站点节点与区间胶囊双层结构，点按两站批量打卡，环线与 Y 型支线自动分段；乘车记录自动点亮路段。
4. **在役车辆打卡**：57 种在役车型、1315 列列车、57/57 车头立绘；4/5 位车号与 5/6 位车厢号自动识别，未收录新车可自定义打卡。
5. **100% 离线**：全部数据只存在本机；单文件 `申通工具箱备份.json` 导出导入，与 1.x 的 iOS / macOS / Android 备份完全互通。

## 设计

- 界面基于 [prism_ui](https://github.com/chen08209/prism_ui)：液态玻璃（Impeller 着色器实时折射）、导航坞滑动透镜、按压弹性形变、吸附式抽屉。
- 浅色 / 深色两套独立语义色板；24 条线路徽章按 WCAG 相对亮度自动选字色，全部 ≥ 4.5:1。
- 中文使用系统字体（iOS 苹方、HyperOS MiSans），数字使用等宽 D-DIN；可点控件热区 ≥ 48dp；Toast 从底部弹出，不遮挡导航。
- 动效：弹簧曲线、逐位滚动数字、列表错峰入场、进度掠光、形变确认按钮；系统开启「减弱动态效果」时自动降级。

详见 `docs/design-system.md`。

## 构建

```bash
flutter pub get
flutter test test/core_engine_test.dart     # 核心算法测试
flutter build apk --release                  # Android
flutter build ios --release --no-codesign    # iOS（需 macOS + Xcode）
```

要求 Flutter ≥ 3.47（prism_ui 的最低版本）。推送 `v*` 标签会由 GitHub Actions 自动打包 APK 与未签名 IPA 并发布到 Releases。

## 许可

本应用依赖 GPL-3.0 许可的 prism_ui，分发的安装包需遵循 GPL-3.0。D-DIN 字体为 SIL OFL 1.1，`D-DIN Tabular` 为其改名衍生版。
