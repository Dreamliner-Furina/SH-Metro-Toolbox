# 上海地铁工具箱 · SH Metro Toolbox

在上海坐地铁时，选两站就能查票价、里程和换乘。乘车后可以登记单程或往返，跟踪次卡余量、比较月度方案，也能在全路网查看足迹、收藏车型。

[Android ARM64 预览构建](https://github.com/zy839971925-zyy/SH-Metro-Toolbox/actions/runs/53231874771) · [深浅色截图](docs/screens/transit/) · [模型卡](docs/amie-model-card.md) · [训练与复现](docs/amie-transit.md) · [设计系统](docs/design-system.md)

| 首页 | 路线与票价 | 地图 | 车辆 |
|---|---|---|---|
| ![浅色首页](docs/screens/transit/home_light.png) | ![深色票价](docs/screens/transit/fare_dark.png) | ![浅色线路](docs/screens/transit/map_light.png) | ![深色车辆](docs/screens/transit/fleet_dark.png) |

## 开发预览

分支为 `dev/amie-transit-memory`，继承 `dev/amie-observatory` 的 a90c7d9。登录 GitHub 下载 [transit-arm64](https://github.com/zy839971925-zyy/SH-Metro-Toolbox/actions/runs/53231874771/artifacts/18438937448)，解压得到 APK。[完整文件校验值](docs/experiments/transit/SH-Metro-Transit-90cdc30-arm64.apk.sha256) 对应解压后的安装包。Flutter 运行库和应用代码仅包含 ARM64，依赖另附两个其他架构的 JNI 辅助库。预览包使用独立应用 ID `com.shmetro.toolbox.transit`、独立本地账本和 `shmetro-transit` 链接协议。CI 使用临时调试签名，不保证跨批次覆盖安装。已有数据请先在设置里导出备份，恢复备份会替换目标应用中的数据。

- 首页直接打开选站或线路图。附近车站和上次行程可以生成建议，点按建议进入票价页。固定路线和最近查询保留在本机。
- 上海为默认城市。设置中的「多城市」实验开关默认关闭。开启后可以切换车辆目录、识别其他城市的站点与通知。关闭后隐藏外地记录，保留原始数据。上海计价和 AMIE 仍仅覆盖上海。
- 设置 → 出行智能可查看推理、张量、适应、实验与控制。模型在 Dart 内离线运行，个人行程不上传。自动记录和定位可以独立选择。用户主动导出的备份含个人数据，请妥善保管。

| 真实推理路径 | 注意力与概率 | 参数分布 | 对照与训练曲线 |
|---|---|---|---|
| ![路径](docs/screens/transit/console_graph_dark.png) | ![细节](docs/screens/transit/console_detail_light.png) | ![参数](docs/screens/transit/console_tensor_dark.png) | ![实验](docs/screens/transit/console_lab_light.png) |

## AMIE Transit

已知出发站和时间，模型将“去过的站”和“第一次到达的站”分开估计。返程也能利用以前只作为起点出现的站。对于陌生站，模型根据同线关系、八个路网地标和站点先验分配概率。新增网络从零训练，与冻结的 Phase24 组合导出，合计 **152,064 字节**。

同一批 120 名新合成用户、12,000 笔查询的 Dart AOT 回放如下。未见站分母为 1,514，其中首笔 120 笔。模型指标在规则保护前计算，不能直接外推真实乘客表现。

| 模型 | Top‑1 | 未见站 Top‑5 | NLL ↓ | ECE‑5 ↓ |
|---|---:|---:|---:|---:|
| 0835f92 | 75.85% | 9.78% | 1.1862 | 0.0542 |
| Phase24 | 77.97% | 11.82% | 1.0593 | 0.0126 |
| Transit | 78.73% | 14.27% | 1.0307 | 0.0095 |

变化查询 P50 从 426 增到 488 微秒，完整快照 P95 从 468 增到 605 微秒。仅 3 笔和 10 笔历史时 Top‑1 有退步。打乱站点身份后，未见站 Top‑5 低于 1%。[实验记录](docs/experiments/transit/)包含第一轮失败结果、不同宽度、单独解码器、混合比例和分组评测。

## 构建

CI 使用 Flutter 3.50.4、Java 17 和 Android SDK。分支不自动创建 Release。

```sh
flutter pub get
SH_METRO_PREVIEW=1 flutter build apk --release --target-platform android-arm64
```

输出位于 `build/app/outputs/flutter-apk/app-release.apk`。不设预览变量会使用原应用 ID。iOS 构建需要 macOS 和 Xcode，本轮未验证。

[历史架构、基座训练和图表](https://github.com/zy839971925-zyy/SH-Metro-Toolbox/blob/a90c7d9c8d89983f4c4176c984260e9270f5727c/README.md)保留在前一阶段提交。项目使用 [prism_ui](https://github.com/chen08209/prism_ui) 和 D-DIN 字体，许可说明见上游项目及仓库原文。
