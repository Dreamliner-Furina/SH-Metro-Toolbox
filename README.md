# 申通工具箱 (SH Metro Toolbox)

上海轨道交通离线通勤与轨交迷工具箱，原生适配 **iOS / macOS（SwiftUI）** 与 **Android（Jetpack Compose）** 双端，采用**扁平化上海地铁继电联锁调度台风格（Flat Relay Dispatch Console）**设计。

## 下载安装包（Releases）

前往 [**GitHub Releases**](https://github.com/Dreamliner-Furina/SH-Metro-Toolbox/releases) 直接下载最新正式版安装包：

- **Android（`SH-Metro-Toolbox-v*-android.apk`）**：已启用 R8 体积优化与正式签名，支持 Android 8.0+（API 26+），下载后直接点击安装即可。
- **iOS（`SH-Metro-Toolbox-v*-ios-unsigned.ipa`）**：支持 iOS 18.0+（arm64 真机），下载未签名 IPA 后可通过 **TrollStore（巨魔商店）** 永久直装，或使用 **AltStore / SideStore / Sideloadly / 爱思助手** 等工具自签安装。

## 核心功能

1. **2026.12.01 最新票价与电子计次票（次卡）精算**
   - 内置上海地铁 19 条次卡适用线路（1–18 号线及浦江线，415 座车站）最短里程拓扑图与 Dijkstra 算路。
   - 完整实现 2026.12.01 分段票价标准（0–4 km ¥3，4–8 km ¥4，8–12 km ¥5，12–16 km ¥6，16–23 km ¥7，23–30 km ¥8，30–40 km ¥9，40–50 km ¥10，超 50 km 每 15 km 加 ¥1），并对比旧规票价变化，首页直出 44 次月度次卡参考省额。
   - 精准测算 4 档电子计次票（35 次 ¥190 / 45 次 ¥210 / 60 次 ¥270 / 90 次 ¥390）、自然月满 90 元 9 折、120 分钟公交↔地铁换乘立减 1 元（及次卡不享公交换乘/9 折的互斥规则），支持超出次数「常规补差」与「续购最优（动态规划）」对比曲线。
2. **已购次卡追踪、乘车登记与到期留存卡**
   - 首页实时展示剩余次数、有效天数、**次卡乘车花费**（次卡价格 + 公交现金支出）与常规刷卡回本进度，支持一键「同路线 +1」与「记返程 +1」。
   - 乘车记录支持编辑修改与实际线路选择，勾选多条线路后自动按路网拓扑顺序排列（如嘉定北 → 南京东路勾选 2 号线、11 号线自动排为 `11号线 → 2号线`），并自动同步点亮全路网打卡。
   - 支持次卡到期留存纪念卡，汇总到达站点与乘坐线路，并支持随时二次编辑。
3. **24 线全路网探索打卡**
   - 覆盖全部 24 条线路（19 条常规地铁 + 22 号线崇明线、磁浮线、机场联络线、南汇线、金山铁路，共 435 座车站、530 个区间路段）。
   - 支持单段点按打卡、两点区间批量打卡、环线（4 号线）与 Y 型支线（5/10/11 号线）结构、换乘站一键跨线跳转、全网 24 线线路代表色**探索度（0%–100%）**总览与已到达站点清单。
4. **在役车辆与车号打卡库（57/57 全车型车头立绘）**
   - 收录全路网 57 种在役车型、1,315 列列车（不含已退役车型与非官方别称），全系 57/57 配备 384px 高清透明车头正视立绘图标（涵盖 1–18/22 号线、浦江线 `T01`、磁浮 `SMTC`、市域 `JC4001`、金山铁路 `CRH6A` 及 9 号线 `0952` 红头专属涂装）。
   - 支持 4/5 位列车号及 5/6 位车厢号自动识别（如输入 `1152` 或 `110521` 自动识别为 `1152 · 11A01`，`JC40011` 识别为 `JC4001`），以及未收录新车的自定义打卡。
   - 「我的车辆足迹」严格按官方线路顺序分组并按车号自然排序。
5. **100% 离线运行与跨平台单文件同步**
   - 全部数据零联网、本地沙盒持久化存储，支持导出/导入单文件 `申通工具箱备份.json`，**iOS / macOS 与 Android 之间完全互通**。

## 视觉风格与字体

- **扁平化继电联锁调度台风格**：浅米色（`#EAE5D8`）/ 夜间值班深炭色（`#1E1D1A`）方格马赛克底板、零阴影蚀刻线框、扁平方块信号指示（`■`/`□`）、单线条 45° 斜线填充进度条、贴底无空隙四栏导航栏，提供 6 套信号配色、2 档底纹浓度与日/夜/跟随系统模式。
- **混排工业字形**：中文采用控制盘体二代工业修订八版（`Panel12RelayIndustrialR8-Regular.ttf`），英文、编号与数字配对开源德标 DIN 1451 字体（`D-DIN.ttf` / `D-DIN-Bold.ttf`，SIL OFL 1.1）。

## 目录结构

```text
.
├── 地铁票价计算器.xcodeproj/      # iOS & macOS Xcode 工程
├── 地铁票价计算器/                # SwiftUI 源码、离线 JSON 路网、TrainHeads 立绘与字体资源
├── android/                      # Android 原生工程（Kotlin + Jetpack Compose + Gradle）
│   ├── app/src/main/kotlin/      # 路网/票价引擎、在役车型库、扁平化调度台 Compose UI
│   ├── app/src/main/assets/      # shmetro_compact.json、shmetro_full_map.json 与 train_heads/
│   ├── app/src/main/res/font/    # Panel12RelayIndustrialR8 & D-DIN 字体
│   └── app/src/test/kotlin/      # 核心算法与资源完整性 JVM 单元测试
└── .github/workflows/            # GitHub Actions 持续集成与双端 Release 自动打包（APK + IPA）
```

## 本地构建指南

### iOS / macOS
- 使用 Xcode 16+ / 26+ 打开 `地铁票价计算器.xcodeproj`，选择目标设备（iOS 18+ / macOS 15+）直接运行。

### Android
- 环境要求：JDK 21、Android SDK Platform 35（minSdk 26 / targetSdk 35）。
- 命令行运行单元测试并构建 R8 优化 Release APK：

```bash
cd android
./gradlew testDebugUnitTest assembleRelease
```

构建产物位于 `android/app/build/outputs/apk/release/app-release.apk`。
