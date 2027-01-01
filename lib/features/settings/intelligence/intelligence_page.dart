// 设置 → 出行智能：AMIE 自适应移动智能引擎观测台。
//
// AMIE 不是 Transformer：它是「冻结图谱基座 + 共轭贝叶斯后验 + 情景记忆 + 无梯度个人潜状态 +
// ANP 循环注意 + Repeat–Explore 双头门控 + 期望效用弃权」的混合引擎。本页按这条真实数据流组织：
//   推理剧场（6 阶段逐帧）→ 个人模型 → 运行遥测 → 学习曲线 → 路网投影 → 控制 → 事件 → 规格
// 所有读数来自 ToolboxController 的真实运行状态；页面离开前台或开启减弱动效时停止一切循环动画。

import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../data/engine/trip_transformer.dart';
import '../../../design/glyphs.dart';
import '../../../design/tokens.dart';
import '../../../state/toolbox_controller.dart';
import '../../../widgets/controls.dart';
import '../../../widgets/core.dart';
import '../../../widgets/page.dart';
import 'inference_theatre.dart';
import 'insight_panels.dart';
import 'neural_theme.dart';

class IntelligencePage extends StatefulWidget {
  const IntelligencePage({super.key});

  static const title = '出行智能';

  @override
  State<IntelligencePage> createState() => _IntelligencePageState();
}

class _IntelligencePageState extends State<IntelligencePage> with WidgetsBindingObserver {
  bool _foreground = true;
  bool _specOpen = false;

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
    final on = state == AppLifecycleState.resumed;
    if (on != _foreground) setState(() => _foreground = on);
  }

  Float32List? _originEmbedding(ToolboxController ctl, String? origin) {
    final amie = ctl.amieRanker;
    final w = ctl.amieWeights;
    if (amie == null || w == null || origin == null) return null;
    final id = amie.neural.nameToId[origin];
    final d = w.dModel;
    if (id == null || (id + 1) * d > w.stationTable.length) return null;
    return Float32List.sublistView(w.stationTable, id * d, (id + 1) * d);
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final p = context.np;
    final amie = ctl.amieRanker;
    final aw = ctl.amieWeights;
    final v3 = ctl.v3Weights;
    final obs = ctl.telemetry.lastObservation;
    final trips = ctl.trainingTrips;
    final visited = <String>{for (final t in trips) ...[t.from, t.to]};
    final active = (ModalRoute.of(context)?.isCurrent ?? true) && _foreground;
    final curve = amie?.curve ?? ctl.v3Ranker?.adapter.curve ?? const [];
    final adaptUs = ctl.telemetry.lastTrainMicros > 0 ? ctl.telemetry.lastTrainMicros : (amie?.lastAdaptMicros ?? ctl.v3Ranker?.lastTrainMicros ?? 0);

    const gap = SizedBox(height: Gap.x4);

    return AppPage(
      title: IntelligencePage.title,
      subtitle: 'AMIE · 本机离线运行',
      showBack: true,
      children: [
        InferenceTheatre(
          lifecycle: ctl.engineLifecycleState,
          observation: obs,
          fullMap: ctl.fullMap,
          originEmbedding: _originEmbedding(ctl, obs?.originName),
          dModel: aw?.dModel ?? v3?.dModel ?? 16,
          heads: aw?.nHeads ?? v3?.nHeads ?? 4,
          loops: aw?.nLoops ?? v3?.nLoops ?? 2,
          active: active,
          onReplay: () => ctl.runTestInference(originName: obs?.originName ?? ctl.state.calcOriginName),
        ),
        gap,
        PersonalModelPanel(amie: amie, observation: obs),
        gap,
        TelemetryPanel(telemetry: ctl.telemetry, amie: amie, adaptMicros: adaptUs),
        gap,
        LearningCurvePanel(curve: curve),
        gap,
        NetworkProjectionPanel(fullMap: ctl.fullMap, observation: obs, visited: visited, active: active),
        gap,
        _ControlPanel(ctl: ctl),
        gap,
        EventTimeline(events: ctl.telemetry.events),
        gap,
        _SpecPanel(
          open: _specOpen,
          onToggle: () => setState(() => _specOpen = !_specOpen),
          items: _specItems(ctl),
        ),
        const SizedBox(height: Gap.x5),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            GlyphIcon(NG.lock, size: 12, color: p.ink3),
            const SizedBox(width: 6),
            Text('离线 · 本机 · 零上传', style: AppText.caption.copyWith(color: p.ink3, letterSpacing: 1)),
          ],
        ),
        const SizedBox(height: Gap.x4),
      ],
    );
  }

  List<(Glyph, String, String)> _specItems(ToolboxController ctl) {
    final aw = ctl.amieWeights;
    final w = ctl.v3Weights;
    final params = aw?.totalParams ?? w?.totalParams ?? TripTransformer.parameters;
    final bytes = aw?.weightBytes ?? w?.weightBytes ?? TripTransformer.parameters * 4;
    final sha = aw?.blobSha256 ?? w?.blobSha256 ?? '';
    return [
      (NG.core, '引擎', aw != null ? 'AMIE v${aw.version}' : (w != null ? 'V3.${w.version}' : 'V2')),
      (NG.chip, '参数', fmtInt(params)),
      (NG.memory, '权重', bytes >= 1024 ? '${(bytes / 1024).toStringAsFixed(1)} KiB' : '$bytes B'),
      (NG.embed, '结构', 'd${aw?.dModel ?? w?.dModel ?? 16} · H${aw?.nHeads ?? w?.nHeads ?? 4} · T${aw?.nLoops ?? w?.nLoops ?? 2}'),
      (NG.bolt, '精度', '${(aw?.dtype ?? w?.dtype ?? 'fp32').toUpperCase()} → FP32'),
      (NG.lock, '端侧梯度', aw != null ? '0' : fmtInt(ctl.v3Ranker?.adapter.trainableParamCount ?? 0)),
      (NG.network, '站点', '${aw?.nStations ?? ctl.fullMap.stations.length}'),
      (G.check, 'SHA-256', sha.length >= 10 ? sha.substring(0, 10) : 'IN-MEM'),
    ];
  }
}

// MARK: - 控制

class _ControlPanel extends StatelessWidget {
  const _ControlPanel({required this.ctl});
  final ToolboxController ctl;

  void _probe(BuildContext context, String label, {String? origin, bool originTask = false}) {
    ctl.runTestInference(originName: origin, isOriginTask: originTask);
    context.toast('$label · 推理完成');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final c = context.c;
    final prefs = ctl.state.preferences;
    final dur = NMotion.of(context, Motion.slow);
    final here = ctl.state.calcOriginName;
    Widget hair() => Container(height: .5, color: c.separator);

    return InstrumentPanel(
      padding: const EdgeInsets.fromLTRB(Gap.x4, Gap.x4, Gap.x4, Gap.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeading(glyph: NG.sliders, title: '控制', signal: p.neutral),
          const SizedBox(height: Gap.x1),
          ToggleRow(
            title: '个性化选站',
            value: prefs.personalized,
            onChanged: (v) => ctl.setRecommendations(personalized: v),
          ),
          _Expand(
            duration: dur,
            child: !prefs.personalized
                ? const SizedBox(width: double.infinity)
                : Column(
                    children: [
                      hair(),
                      ToggleRow(
                        title: 'AMIE 神经推理',
                        subtitle: prefs.neuralRanking ? null : '仅规则排序',
                        value: prefs.neuralRanking,
                        onChanged: (v) => ctl.setRecommendations(neural: v),
                      ),
                      hair(),
                      ToggleRow(
                        title: '冻结端侧适应',
                        value: ctl.learningPaused,
                        onChanged: (_) => ctl.toggleLearningPaused(),
                      ),
                    ],
                  ),
          ),
          const SizedBox(height: Gap.x3),
          // 探针：一键对不同场景做真实推理
          Row(
            children: [
              Expanded(child: _Probe(glyph: G.dot, label: here, signal: p.neural, onTap: () => _probe(context, here, origin: here))),
              const SizedBox(width: Gap.x2),
              Expanded(child: _Probe(glyph: G.sparkle, label: '滴水湖', signal: p.explore, onTap: () => _probe(context, '滴水湖', origin: '滴水湖'))),
            ],
          ),
          const SizedBox(height: Gap.x2),
          Row(
            children: [
              Expanded(child: _Probe(glyph: G.train, label: '虹桥火车站', signal: p.bayes, onTap: () => _probe(context, '虹桥火车站', origin: '虹桥火车站'))),
              const SizedBox(width: Gap.x2),
              Expanded(child: _Probe(glyph: G.flag, label: '出发站', signal: p.memory, onTap: () => _probe(context, '出发站', originTask: true))),
            ],
          ),
          const SizedBox(height: Gap.x4),
          Row(
            children: [
              Expanded(
                child: MorphButton(
                  label: '重置个人状态',
                  glyph: G.repeat,
                  tone: ButtonTone.secondary,
                  onPressed: () async {
                    if (!await confirmRemoval(
                          context,
                          '重置个人后验与潜状态',
                          confirmLabel: '滑动重置',
                          message: '后验、情景记忆与 z_user 归零，回到冻结基座；账本与次卡不受影响。',
                        ) ||
                        !context.mounted) {
                      return false;
                    }
                    ctl.resetPersonalV3Weights();
                    context.toast('已重置个人状态');
                    return false;
                  },
                ),
              ),
              const SizedBox(width: Gap.x2),
              Expanded(
                child: MorphButton(
                  label: '导出诊断',
                  glyph: G.copy,
                  tone: ButtonTone.secondary,
                  onPressed: () async {
                    final json = ctl.exportNeuralDiagnosticsJson();
                    await Clipboard.setData(ClipboardData(text: json));
                    if (context.mounted) context.toast('诊断 JSON 已复制 · ${(json.length / 1024).toStringAsFixed(1)} KB');
                    return false;
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.x2),
          MorphButton(
            label: '清除学习数据并关闭',
            glyph: G.trash,
            tone: ButtonTone.danger,
            onPressed: () async {
              if (!await confirmRemoval(
                    context,
                    '清除学习数据并关闭',
                    confirmLabel: '滑动清除并关闭',
                    message: '清空个人权重、遥测、会话与最近查询并关闭个性化；账本与固定路线不受影响。',
                  ) ||
                  !context.mounted) {
                return false;
              }
              ctl.deleteLearningData();
              context.toast('已清除学习数据并关闭', kind: ToastKind.info);
              return false;
            },
          ),
        ],
      ),
    );
  }
}

class _Probe extends StatelessWidget {
  const _Probe({required this.glyph, required this.label, required this.signal, required this.onTap});
  final Glyph glyph;
  final String label;
  final Signal signal;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Semantics(
      button: true,
      label: '推理 $label',
      child: Pressable(
        onTap: onTap,
        scale: .96,
        child: Container(
          height: Gap.hit,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: ShapeDecoration(
            shape: RoundedSuperellipseBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: signal.glow.withValues(alpha: p.isDark ? .28 : .24), width: .7),
            ),
            color: signal.soft(p, .7),
          ),
          child: Row(
            children: [
              GlyphIcon(glyph, size: 15, color: signal.line),
              const SizedBox(width: 8),
              Expanded(
                child: Text(label, style: AppText.subhead.copyWith(color: p.ink, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              GlyphIcon(NG.play, size: 10, color: signal.line),
            ],
          ),
        ),
      ),
    );
  }
}

// MARK: - 规格（折叠）

class _SpecPanel extends StatelessWidget {
  const _SpecPanel({required this.open, required this.onToggle, required this.items});
  final bool open;
  final VoidCallback onToggle;
  final List<(Glyph, String, String)> items;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final dur = NMotion.of(context, const Duration(milliseconds: 420));
    return InstrumentPanel(
      padding: const EdgeInsets.fromLTRB(Gap.x4, Gap.x1, Gap.x4, Gap.x1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: open,
            child: Pressable(
              onTap: onToggle,
              scale: .99,
              elastic: false,
              child: SizedBox(
                height: 56,
                child: PanelHeading(
                  glyph: NG.chip,
                  title: '模型规格',
                  signal: p.neutral,
                  trailing: AnimatedRotation(
                    turns: open ? .5 : 0,
                    duration: dur,
                    curve: NMotion.settle,
                    child: GlyphIcon(G.chevronDown, size: 16, color: p.ink2),
                  ),
                ),
              ),
            ),
          ),
          _Expand(
            duration: dur,
            child: open
                ? Padding(padding: const EdgeInsets.only(bottom: Gap.x3, top: Gap.x1), child: SpecGrid(items: items))
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

/// 展开 / 收起：减弱动效时直接切换（零时长的 AnimatedSize 会在布局中自我标脏）。
class _Expand extends StatelessWidget {
  const _Expand({required this.duration, required this.child});
  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) => duration == Duration.zero
      ? child
      : AnimatedSize(duration: duration, curve: NMotion.settle, alignment: Alignment.topCenter, child: child);
}
