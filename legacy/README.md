# legacy/ — 旧版原生代码（只读归档）

2.0 起全部改为 Flutter 单代码库（见仓库根目录 `lib/`）。这里保留 1.x 的两套原生实现，仅供对照与追溯，**不再参与构建**。

| 目录 | 内容 |
|---|---|
| `android-compose/` | 1.x Android 版（Kotlin + Jetpack Compose） |
| `ios-swiftui/`、`ios-swiftui.xcodeproj/`、`Info.plist` | 1.x iOS / macOS 版（SwiftUI） |

数据算法已逐函数移植到 `lib/data/`，并由 `test/core_engine_test.dart` 保证数值一致；备份 JSON 格式完全兼容。
