// Transformer 模型神经引擎控制台（设置 → Transformer 模型）。
// 融合未来科研仪器、神经网络计算中心与轨道交通调度台视觉语言，包含 9 大真实数据驱动模块：
// 1. 神经引擎核心拓扑  2. 模型规格信息  3. 实时遥测矩阵  4. 学习曲线  5. 层级结构与 Attention Explorer
// 6. 预测观察器  7. 上海路网概率投影  8. 模型控制中心  9. 实时事件流
// 离开控制台或应用进入后台后自动停止非必要动画，零伪造指标，100% 离线隐私安全。

import 'package:flutter/widgets.dart';

import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';
import 'neural_console/amie_observatory_cards.dart';
import 'neural_console/attention_and_observer.dart';
import 'neural_console/network_radar_and_events.dart';
import 'neural_console/neural_core_card.dart';
import 'neural_console/telemetry_and_curves.dart';

class LearningPage extends StatefulWidget {
  const LearningPage({super.key});
  @override
  State<LearningPage> createState() => _LearningPageState();
}

class _LearningPageState extends State<LearningPage> with WidgetsBindingObserver {
  bool _rulesOpen = false;
  bool _foreground = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (active != _foreground) {
      setState(() => _foreground = active);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final c = context.c;
    final dur = context.reduceMotion ? Duration.zero : Motion.slow;
    final v3 = ctl.v3Ranker;
    final weights = ctl.v3Weights;
    final amie = ctl.amieRanker;
    final amieWeights = ctl.amieWeights;
    final obs = ctl.telemetry.lastObservation;
    final trips = ctl.trainingTrips;
    final visited = <String>{
      for (final t in trips) ...[t.from, t.to],
    };
    final routeActive = (ModalRoute.of(context)?.isCurrent ?? true) && _foreground;
    final layers = amie?.allLayerSpecs() ?? v3?.allLayerSpecs() ?? const [];
    final curve = amie?.curve ?? v3?.adapter.curve ?? const [];

    return AppPage(
      title: 'Transformer 模型',
      subtitle: 'AMIE 自适应移动智能引擎观测台 · 100% 离线本机运行',
      showBack: true,
      children: [
        // 1. 神经引擎核心拓扑
        NeuralCoreHeroCard(
          lifecycle: ctl.engineLifecycleState,
          amieWeights: amieWeights,
          amieRanker: amie,
          weights: weights,
          ranker: v3,
          tripCount: trips.length,
          copyGate: obs?.copyGate,
          activeViewport: routeActive,
        ),

        // 1b. AMIE 动态计算路由、专家融合、效用弃权与适应机制分类
        const SectionLabel('AMIE 动态计算路由与效用决策'),
        AmieRoutingAndMechanicsCard(amie: amie, observation: obs),

        // 2. 模型信息
        const SectionLabel('模型规格与后端'),
        ModelSpecDeckCard(
          amieWeights: amieWeights,
          amieRanker: amie,
          weights: weights,
          ranker: v3,
          lifecycle: ctl.engineLifecycleState,
        ),

        // 3. 实时遥测
        const SectionLabel('实时遥测'),
        TelemetryMatrixCard(
          telemetry: ctl.telemetry,
          amie: amie,
          ranker: v3,
          tripCount: trips.length,
        ),

        // 3b. 个人潜状态 z_user、贝叶斯先验/后验更新与情景记忆检索
        const SectionLabel('个人潜状态、贝叶斯后验与情景记忆'),
        AmieLatentAndEpisodicCard(amie: amie, observation: obs),

        // 4. 学习曲线
        const SectionLabel('学习曲线与漂移演进'),
        LearningCurvesCard(
          curve: curve,
          latencyMicros: ctl.telemetry.inferenceMicros,
        ),

        // 5. 模型结构与 Attention Explorer
        const SectionLabel('模型结构与 Attention Explorer'),
        AttentionExplorerCard(
          layers: layers,
          observation: obs,
        ),

        // 6. 预测观察器
        const SectionLabel('预测观察器'),
        PredictionObserverCard(observation: obs),

        // 7. 路网可视化
        const SectionLabel('上海轨交路网神经投影'),
        MetroNetworkRadarCard(
          fullMap: ctl.fullMap,
          observation: obs,
          visitedStations: visited,
        ),

        // 8. 模型控制中心
        const SectionLabel('模型控制中心'),
        ModelControlDeckCard(ctl: ctl),

        // 9. 实时事件流
        const SectionLabel('实时事件流'),
        EventStreamCard(events: ctl.telemetry.events),

        // 渐进式披露：算法声明与隐私边界
        const SizedBox(height: Gap.x3),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                expanded: _rulesOpen,
                button: true,
                child: Pressable(
                  onTap: () => setState(() => _rulesOpen = !_rulesOpen),
                  scale: 0.99,
                  child: SizedBox(
                    height: 50,
                    child: Row(
                      children: [
                        GlyphIcon(G.info, size: 17, color: c.label2),
                        const SizedBox(width: Gap.x2),
                        Expanded(
                          child: Text('架构边界、校准声明与隐私保证', style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w600)),
                        ),
                        AnimatedRotation(
                          turns: _rulesOpen ? 0.5 : 0.0,
                          duration: dur,
                          curve: Motion.standard,
                          child: GlyphIcon(G.chevronDown, size: 16, color: c.label2),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              AnimatedSize(
                duration: dur,
                curve: Motion.emphasized,
                alignment: Alignment.topCenter,
                child: !_rulesOpen
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const EdgeInsets.only(bottom: Gap.x3),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(height: 0.5, color: c.separator),
                            const SizedBox(height: Gap.x2),
                            Text(
                              '• 通用基座 + 端侧持续学习：内嵌冻结上海轨交 415 站图嵌入基座，解决 0 历史冷启动与未见站召回；端侧仅微调低秩 LoRA 与稀疏走廊偏置，不污染基座权重。\n'
                              '• 安全边界：模型仅用于排序建议，绝不未经确认自动下单、改票价或写入账本；异常或近期回放退步时自动回退传统规则。\n'
                              '• 隐私与真实性：所有计算 100% 离线驻留本机内存，不上传个人轨迹或权重；界面所有遥测、Loss、概率与 Attention 均取自真实运行状态。',
                              style: AppText.footnote.copyWith(color: c.label2, height: 1.55),
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
