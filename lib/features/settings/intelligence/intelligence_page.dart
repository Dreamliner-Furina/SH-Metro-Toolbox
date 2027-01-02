import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../../../design/glyphs.dart';
import '../../../design/tokens.dart';
import '../../../state/toolbox_controller.dart';
import '../../../widgets/controls.dart';
import '../../../widgets/core.dart';
import '../../../widgets/page.dart';
import '../../../data/engine/neural_telemetry.dart';
import 'research.dart';
import 'inference_theatre.dart';
import 'insight_panels.dart';
import 'model_panels.dart';
import 'neural_theme.dart';

class IntelligencePage extends StatefulWidget {
  const IntelligencePage({super.key});

  static const title = '出行智能';

  @override
  State<IntelligencePage> createState() => _IntelligencePageState();
}

class _IntelligencePageState extends State<IntelligencePage> with WidgetsBindingObserver {
  bool _foreground = true;
  int tab = 0;
  NeuralTelemetryBus? bus;
  PredictionObservation? replay;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    bus?.stopCapture();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible = state == AppLifecycleState.resumed;
    if (!visible) bus?.stopCapture();
    if (visible != _foreground) setState(() => _foreground = visible);
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final active = (ModalRoute.of(context)?.isCurrent ?? true) && _foreground;
    final p = context.np;
    final amie = ctl.amieRanker;
    final aw = ctl.amieWeights;
    final telemetry = ctl.telemetry;
    bus = telemetry;
    if (!active) {
      telemetry.stopCapture();
      replay = null;
    } else if (!telemetry.collecting) {
      telemetry.collecting = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && telemetry.collecting && ctl.learningEnabled && ctl.amieRanker != null) {
          ctl.runTestInference(originName: telemetry.lastObservation?.originName);
        }
      });
    }
    final frames = telemetry.frames;
    if (!frames.contains(replay)) replay = null;
    final obs = replay ?? frames.firstOrNull;
    const labels = ['推理', '张量', '适应', '实验', '控制'];
    const gap = SizedBox(height: 16);
    final trips = ctl.trainingTrips;
    return TickerMode(
      enabled: active,
      child: AppPage(
        title: IntelligencePage.title,
        subtitle: 'AMIE Neural Observatory',
        showBack: true,
        revealKey: tab,
        retainPanels: true,
        children: [
          prism.SegmentedControl<int>(
            segments: labels.indexed.toList(),
            value: tab,
            onChanged: (i) => setState(() {
              tab = i;
              if (i == 0) replay = null;
            }),
          ),
          const SizedBox(height: 6),
          if (tab == 0) ...[
            InferenceTheatre(
              observation: obs,
              weights: aw,
              frames: frames,
              names: amie?.neural.stationNames ?? const [],
              select: (frame) => setState(() => replay = frame),
              onProbe: () {
                setState(() => replay = null);
                ctl.runTestInference(originName: obs?.originName, isOriginTask: obs?.isOriginTask ?? false);
              },
            ),
            gap,
            if (obs?.memoryLabels.isNotEmpty ?? false) MemoryTapePanel(observation: obs, active: active),
            gap,
            CandidateAnatomyPanel(observation: obs),
            gap,
            NetworkProjectionPanel(
              fullMap: ctl.fullMap,
              observation: obs,
              visited:
                  obs?.visitedStations ??
                  {
                    for (final t in trips) ...[t.from, t.to],
                  },
              active: active,
            ),
          ],
          if (tab == 1) ...[
            if (aw != null) WeightMicroscopePanel(key: ValueKey((aw, p.isDark)), weights: aw),
            gap,
            ArchitecturePanel(
              layers: amie?.allLayerSpecs() ?? ctl.v3Ranker?.allLayerSpecs() ?? const [],
              weights: aw,
              amie: amie,
              observation: obs,
            ),
          ],
          if (tab == 2) ...[
            LearningCurvePanel(curve: amie?.curve ?? ctl.v3Ranker?.adapter.curve ?? const [], amie: amie),
            gap,
            if (amie != null) PersonalModelPanel(amie: amie, observation: null),
            gap,
            TelemetryPanel(telemetry: telemetry, amie: amie, adaptMicros: telemetry.lastTrainMicros),
            gap,
            EventTimeline(events: telemetry.events),
          ],
          if (tab == 3) const ResearchView(),
          if (tab == 4) _ControlPanel(ctl: ctl),
          gap,
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              GlyphIcon(NG.lock, size: 12, color: p.ink2),
              const SizedBox(width: 6),
              Text('离线 · 本机', style: AppText.caption.copyWith(color: p.ink2)),
              if (aw != null)
                Text('     ${fmtInt(aw.weightBytes)} B     /     ${aw.blobSha256.substring(0, 8)}', style: din(11, p.ink2)),
            ],
          ),
        ],
      ),
    );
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
                      ToggleRow(title: '冻结端侧适应', value: ctl.learningPaused, onChanged: (_) => ctl.toggleLearningPaused()),
                    ],
                  ),
          ),
          const SizedBox(height: Gap.x3),
          // 探针：一键对不同场景做真实推理
          Row(
            children: [
              Expanded(
                child: _Probe(
                  glyph: G.dot,
                  label: here,
                  signal: p.neural,
                  onTap: () => _probe(context, here, origin: here),
                ),
              ),
              const SizedBox(width: Gap.x2),
              Expanded(
                child: _Probe(
                  glyph: G.sparkle,
                  label: '滴水湖',
                  signal: p.explore,
                  onTap: () => _probe(context, '滴水湖', origin: '滴水湖'),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.x2),
          Row(
            children: [
              Expanded(
                child: _Probe(
                  glyph: G.train,
                  label: '虹桥火车站',
                  signal: p.bayes,
                  onTap: () => _probe(context, '虹桥火车站', origin: '虹桥火车站'),
                ),
              ),
              const SizedBox(width: Gap.x2),
              Expanded(
                child: _Probe(glyph: G.flag, label: '出发站', signal: p.memory, onTap: () => _probe(context, '出发站', originTask: true)),
              ),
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
            label: '导出脱敏行程数据集（助力模型优化）',
            glyph: G.export,
            tone: ButtonTone.secondary,
            successLabel: '已导出',
            onPressed: () async {
              final ds = ctl.encodeModelTrainingDataset();
              if (ds.tripCount == 0) {
                if (context.mounted) context.toast('还没有可导出的行程记录', kind: ToastKind.info);
                return false;
              }
              try {
                final path = await FilePicker.platform.saveFile(
                  dialogTitle: '导出模型优化行程数据集',
                  fileName: ds.suggestedFileName,
                  type: FileType.custom,
                  allowedExtensions: const ['json'],
                  bytes: Uint8List.fromList(utf8.encode(ds.json)),
                );
                if (path == null) return false;
                if (context.mounted) context.toast('已导出 ${ds.tripCount} 笔脱敏行程（${ds.uniqueStations} 站）');
                return true;
              } catch (e) {
                if (context.mounted) context.toast('导出失败：$e', kind: ToastKind.error);
                return false;
              }
            },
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
                child: Text(
                  label,
                  style: AppText.subhead.copyWith(color: p.ink, fontWeight: FontWeight.w600),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              GlyphIcon(NG.play, size: 10, color: signal.line),
            ],
          ),
        ),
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
