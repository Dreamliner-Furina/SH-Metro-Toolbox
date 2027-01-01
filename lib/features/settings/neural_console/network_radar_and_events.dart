// 模块 7（上海路网实时概率投影）、模块 8（模型控制中心）与 模块 9（真实事件流）。

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../data/engine/neural_telemetry.dart';
import '../../../data/network/metro_network.dart';
import '../../../design/glyphs.dart';
import '../../../design/tokens.dart';
import '../../../state/toolbox_controller.dart';
import '../../../widgets/controls.dart';
import '../../../widgets/core.dart';
import '../../../widgets/page.dart';

// MARK: - 7. 上海路网神经概率雷达投影（含动态扫描波束与轨迹粒子流）

class MetroNetworkRadarCard extends StatefulWidget {
  const MetroNetworkRadarCard({
    super.key,
    required this.fullMap,
    required this.observation,
    required this.visitedStations,
    this.activeViewport = true,
  });

  final MetroFullMapNetwork fullMap;
  final PredictionObservation? observation;
  final Set<String> visitedStations;
  final bool activeViewport;

  @override
  State<MetroNetworkRadarCard> createState() => _MetroNetworkRadarCardState();
}

class _MetroNetworkRadarCardState extends State<MetroNetworkRadarCard> with SingleTickerProviderStateMixin {
  late final AnimationController _radarCtrl;

  @override
  void initState() {
    super.initState();
    _radarCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 5200));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncRadar();
  }

  @override
  void didUpdateWidget(covariant MetroNetworkRadarCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncRadar();
  }

  void _syncRadar() {
    final run = widget.activeViewport && !context.reduceMotion;
    if (run) {
      if (!_radarCtrl.isAnimating) _radarCtrl.repeat();
    } else {
      if (_radarCtrl.isAnimating) _radarCtrl.stop();
    }
  }

  @override
  void dispose() {
    _radarCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final obs = widget.observation;
    final isDark = c.isDark;

    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF070E1B) : const Color(0xFF0C1626),
        borderRadius: BorderRadius.circular(Radii.card),
        border: Border.all(color: const Color(0xFF38BDF8).withValues(alpha: 0.34), width: 0.9),
      ),
      padding: const EdgeInsets.all(Gap.x3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '上海轨交路网神经投影 (415 评分站 · 435 全网底图)',
                  style: AppText.footnote.copyWith(color: const Color(0xFFE2ECF8), fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                obs == null ? '待推理' : '已映射 Top-${obs.candidates.length}',
                style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: const Color(0xFF38BDF8)),
              ),
            ],
          ),
          const SizedBox(height: Gap.x2),
          ClipRRect(
            borderRadius: BorderRadius.circular(Radii.chip),
            child: SizedBox(
              height: 224,
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _radarCtrl,
                  builder: (_, _) => CustomPaint(
                    painter: _MetroRadarPainter(
                      fullMap: widget.fullMap,
                      observation: obs,
                      visitedStations: widget.visitedStations,
                      sweepPhase: context.reduceMotion ? 0.14 : _radarCtrl.value,
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: Gap.x2),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            children: const [
              _RadarLegend(color: Color(0xFF22D3EE), label: '当前出发站'),
              _RadarLegend(color: Color(0xFF10B981), label: '历史指针候选'),
              _RadarLegend(color: Color(0xFF818CF8), label: '未见站探索召回'),
              _RadarLegend(color: Color(0xFFF59E0B), label: '已访问站点'),
            ],
          ),
        ],
      ),
    );
  }
}

class _RadarLegend extends StatelessWidget {
  const _RadarLegend({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(label, style: AppText.caption.copyWith(color: const Color(0xFF9FB4D1), fontSize: 10)),
      ],
    );
  }
}

class _MetroRadarPainter extends CustomPainter {
  _MetroRadarPainter({
    required this.fullMap,
    required this.observation,
    required this.visitedStations,
    required this.sweepPhase,
  });

  final MetroFullMapNetwork fullMap;
  final PredictionObservation? observation;
  final Set<String> visitedStations;
  final double sweepPhase;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF070E1A));

    // Subtle dispatch radar grid
    final gridPaint = Paint()
      ..color = const Color(0x126495ED)
      ..strokeWidth = 0.5;
    for (var x = 0.0; x < w; x += 24) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), gridPaint);
    }
    for (var y = 0.0; y < h; y += 24) {
      canvas.drawLine(Offset(0, y), Offset(w, y), gridPaint);
    }

    // Compute coordinate bounding box from fullMap stations
    if (fullMap.stations.isEmpty) return;
    var minX = double.infinity, maxX = -double.infinity;
    var minY = double.infinity, maxY = -double.infinity;
    for (final s in fullMap.stations) {
      if (s.x < minX) minX = s.x;
      if (s.x > maxX) maxX = s.x;
      if (s.y < minY) minY = s.y;
      if (s.y > maxY) maxY = s.y;
    }
    final spanX = math.max(1.0, maxX - minX);
    final spanY = math.max(1.0, maxY - minY);
    const pad = 16.0;
    final scale = math.min((w - pad * 2) / spanX, (h - pad * 2) / spanY);
    final offX = (w - spanX * scale) * 0.5;
    final offY = (h - spanY * scale) * 0.5;

    Offset project(FullMapStation s) => Offset(offX + (s.x - minX) * scale, offY + (s.y - minY) * scale);

    // 1. Draw all 24 Shanghai Metro line polylines softly
    for (final line in fullMap.lines) {
      final path = Path();
      var moved = false;
      for (final sid in line.stationIDs) {
        final s = fullMap.station(sid);
        if (s == null) continue;
        final pt = project(s);
        if (!moved) {
          path.moveTo(pt.dx, pt.dy);
          moved = true;
        } else {
          path.lineTo(pt.dx, pt.dy);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = Color(int.parse('FF${line.hexColor.replaceFirst("#", "")}', radix: 16)).withValues(alpha: 0.24)
          ..strokeWidth = 1.15
          ..style = PaintingStyle.stroke,
      );
    }

    // 2. Highlight user's visited history stations (amber)
    final visitedPaint = Paint()..color = const Color(0xCCF59E0B);
    for (final name in visitedStations) {
      final sid = fullMap.stationID(name);
      final s = sid == null ? null : fullMap.station(sid);
      if (s != null) {
        canvas.drawCircle(project(s), 2.5, visitedPaint);
      }
    }

    final obs = observation;
    if (obs == null) return;

    // 3. Draw origin crosshair + concentric radar rings + live radar sweep beam
    Offset? originPt;
    if (obs.originName != null) {
      final oid = fullMap.stationID(obs.originName!);
      final os = oid == null ? null : fullMap.station(oid);
      if (os != null) {
        originPt = project(os);
        // Concentric dispatch radar range rings
        for (final r in [24.0, 50.0, 78.0]) {
          canvas.drawCircle(
            originPt,
            r,
            Paint()
              ..color = const Color(0x1E38BDF8)
              ..style = PaintingStyle.stroke
              ..strokeWidth = 0.7,
          );
        }
        // Rotating conic radar sweep sector
        final sweepAngle = sweepPhase * math.pi * 2;
        canvas.save();
        canvas.translate(originPt.dx, originPt.dy);
        canvas.rotate(sweepAngle);
        final sweepRect = Rect.fromCircle(center: Offset.zero, radius: 78.0);
        canvas.drawArc(
          sweepRect,
          -0.55,
          0.55,
          true,
          Paint()
            ..shader = ui.Gradient.sweep(
              Offset.zero,
              [const Color(0x0022D3EE), const Color(0x3822D3EE)],
              const [0.0, 1.0],
              TileMode.clamp,
              -0.55,
              0.0,
            ),
        );
        canvas.drawLine(
          Offset.zero,
          const Offset(78.0, 0),
          Paint()
            ..color = const Color(0x8822D3EE)
            ..strokeWidth = 1.0,
        );
        canvas.restore();

        canvas.drawCircle(originPt, 9, Paint()..color = const Color(0x3822D3EE));
        canvas.drawCircle(
          originPt,
          6,
          Paint()
            ..color = const Color(0xFF22D3EE)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.4,
        );
        canvas.drawCircle(originPt, 2.8, Paint()..color = const Color(0xFFE0F2FE));
      }
    }

    // 4. Project Top-K candidate probability halos & animated trajectory signal packets
    for (var i = 0; i < obs.candidates.length; i++) {
      final cand = obs.candidates[i];
      final cid = fullMap.stationID(cand.stationName);
      final cs = cid == null ? null : fullMap.station(cid);
      if (cs == null) continue;
      final pt = project(cs);
      final col = cand.isUnseen ? const Color(0xFF818CF8) : const Color(0xFF10B981);
      final radius = 4.0 + math.sqrt(cand.pFinal.clamp(0.01, 1.0)) * 12.0;

      if (originPt != null) {
        final mid = Offset((originPt.dx + pt.dx) * 0.5, (originPt.dy + pt.dy) * 0.5 - 14);
        final arc = Path()
          ..moveTo(originPt.dx, originPt.dy)
          ..quadraticBezierTo(mid.dx, mid.dy, pt.dx, pt.dy);
        canvas.drawPath(
          arc,
          Paint()
            ..color = col.withValues(alpha: (0.28 + cand.pFinal * 0.68).clamp(0.28, 0.92))
            ..strokeWidth = i == 0 ? 1.9 : 1.0
            ..style = PaintingStyle.stroke,
        );
        if (i < 3) {
          final metrics = arc.computeMetrics().toList();
          if (metrics.isNotEmpty) {
            final tPos = metrics.first.getTangentForOffset(metrics.first.length * ((sweepPhase * 1.4 + i * 0.27) % 1.0))?.position;
            if (tPos != null) {
              canvas.drawCircle(tPos, 4.2, Paint()..color = col.withValues(alpha: 0.4));
              canvas.drawCircle(tPos, 2.0, Paint()..color = const Color(0xFFFFFFFF));
            }
          }
        }
      }

      canvas.drawCircle(pt, radius, Paint()..color = col.withValues(alpha: 0.24));
      canvas.drawCircle(
        pt,
        math.max(3.2, radius * 0.45),
        Paint()
          ..color = col
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
      canvas.drawCircle(pt, 2.4, Paint()..color = const Color(0xFFFFFFFF));

      if (i < 3) {
        final tp = TextPainter(
          text: TextSpan(
            text: '${cand.stationName} ${(cand.pFinal * 100).toStringAsFixed(0)}%',
            style: TextStyle(
              fontFamily: AppFonts.din,
              fontFamilyFallback: AppFonts.fallback,
              fontSize: 9.5,
              color: const Color(0xFFF1F5F9),
              backgroundColor: const Color(0xAA070E1A),
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();
        final lx = (pt.dx + 6).clamp(4.0, w - tp.width - 4.0);
        final ly = (pt.dy - tp.height - 2).clamp(4.0, h - tp.height - 4.0);
        tp.paint(canvas, Offset(lx, ly));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MetroRadarPainter old) =>
      old.observation != observation ||
      old.visitedStations.length != visitedStations.length ||
      old.sweepPhase != sweepPhase;
}

// MARK: - 8. 模型控制中心 (Control Deck)

class ModelControlDeckCard extends StatelessWidget {
  const ModelControlDeckCard({
    super.key,
    required this.ctl,
  });

  final ToolboxController ctl;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final prefs = ctl.state.preferences;
    final dur = context.reduceMotion ? Duration.zero : Motion.slow;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ToggleRow(
                title: '启用个性化与基座选站',
                subtitle: '融合 AMIE 基座、行程历史与固定路线',
                value: prefs.personalized,
                onChanged: (v) => ctl.setRecommendations(personalized: v),
              ),
              AnimatedSize(
                duration: dur,
                curve: Motion.standard,
                alignment: Alignment.topCenter,
                child: !prefs.personalized
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        children: [
                          Container(height: 0.5, color: c.separator),
                          ToggleRow(
                            title: '启用 AMIE 神经推理引擎',
                            subtitle: '关闭后仅保留传统规则排序',
                            value: prefs.neuralRanking,
                            onChanged: (v) => ctl.setRecommendations(neural: v),
                          ),
                          Container(height: 0.5, color: c.separator),
                          ToggleRow(
                            title: '暂停端侧持续适应',
                            subtitle: ctl.learningPaused ? '已冻结当前个人后验与潜状态，停止后台更新' : '允许在后台 Isolate 低功耗无梯度适应',
                            value: ctl.learningPaused,
                            onChanged: (_) => ctl.toggleLearningPaused(),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.x3),
        // Live Test Inference Launcher
        AppCard(
          padding: const EdgeInsets.all(Gap.x3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('实时测试推理', style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                '立即执行一次真实前向传播并刷新预测观察器、Attention 热力图与路网投影。',
                style: AppText.caption.copyWith(color: c.label2),
              ),
              const SizedBox(height: Gap.x2),
              Wrap(
                spacing: Gap.x2,
                runSpacing: Gap.x2,
                children: [
                  _ProbeChip(
                    label: '当前站 (${ctl.state.calcOriginName})',
                    onTap: () {
                      ctl.runTestInference(originName: ctl.state.calcOriginName);
                      context.toast('已完成 ${ctl.state.calcOriginName} 实时推理');
                    },
                  ),
                  _ProbeChip(
                    label: '滴水湖 (冷启动)',
                    onTap: () {
                      ctl.runTestInference(originName: '滴水湖');
                      context.toast('已完成 滴水湖 实时推理');
                    },
                  ),
                  _ProbeChip(
                    label: '虹桥火车站 (枢纽)',
                    onTap: () {
                      ctl.runTestInference(originName: '虹桥火车站');
                      context.toast('已完成 虹桥火车站 实时推理');
                    },
                  ),
                  _ProbeChip(
                    label: '出发站预测',
                    onTap: () {
                      ctl.runTestInference(isOriginTask: true);
                      context.toast('已完成 出发站 实时推理');
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.x3),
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
                        confirmLabel: '滑动重置个人状态',
                        message: '将贝叶斯后验、情景记忆缓存与个人潜状态 z_user 归零并恢复到冻结 AMIE 基座，乘车账本与次卡保持不变。',
                      ) ||
                      !context.mounted) {
                    return false;
                  }
                  ctl.resetPersonalV3Weights();
                  context.toast('已重置个人状态，AMIE 基座保持不变');
                  return false;
                },
              ),
            ),
            const SizedBox(width: Gap.x2),
            Expanded(
              child: MorphButton(
                label: '导出诊断 JSON',
                glyph: G.copy,
                tone: ButtonTone.secondary,
                onPressed: () async {
                  final json = ctl.exportNeuralDiagnosticsJson();
                  await Clipboard.setData(ClipboardData(text: json));
                  if (context.mounted) {
                    context.toast('已复制真实诊断 JSON (${(json.length / 1024).toStringAsFixed(1)} KB)');
                  }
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
                  message: '清空本机个人权重、遥测日志、会话与最近查询并关闭个性化；乘车账本与固定路线保持不变。',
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
    );
  }
}

class _ProbeChip extends StatelessWidget {
  const _ProbeChip({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Pressable(
      onTap: onTap,
      scale: 0.96,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: c.elev2,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: const Color(0xFF0EA5E9).withValues(alpha: 0.4), width: 0.7),
        ),
        child: Text(
          label,
          style: AppText.footnote.copyWith(color: c.label, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

// MARK: - 9. 实时事件流 (Real Event Stream)

class EventStreamCard extends StatelessWidget {
  const EventStreamCard({
    super.key,
    required this.events,
  });

  final List<NeuralEvent> events;

  Color _tagColor(NeuralEventKind kind) => switch (kind) {
        NeuralEventKind.load => const Color(0xFF818CF8),
        NeuralEventKind.infer => const Color(0xFF0EA5E9),
        NeuralEventKind.train => const Color(0xFF10B981),
        NeuralEventKind.adapt => const Color(0xFF22D3EE),
        NeuralEventKind.eval => const Color(0xFF60A5FA),
        NeuralEventKind.drift => const Color(0xFFEF4444),
        NeuralEventKind.fallback => const Color(0xFFF59E0B),
        NeuralEventKind.control => const Color(0xFF94A3B8),
      };

  String _fmtClock(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final hh = dt.hour.toString().padLeft(2, '0');
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = dt.second.toString().padLeft(2, '0');
    return '$hh:$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final visible = events.take(14).toList();

    return AppCard(
      padding: const EdgeInsets.all(Gap.x3),
      child: visible.isEmpty
          ? Text('尚无引擎事件记录。触发推理、训练或控制操作后将实时写入事件流。', style: AppText.footnote.copyWith(color: c.label2))
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < visible.length; i++) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _fmtClock(visible[i].timestampMs),
                        style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: c.label3, fontSize: 10),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                        decoration: BoxDecoration(
                          color: _tagColor(visible[i].kind).withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Text(
                          visible[i].kind.tag,
                          style: AppText.caption.copyWith(
                            fontFamily: AppFonts.din,
                            color: _tagColor(visible[i].kind),
                            fontSize: 9.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              visible[i].title,
                              style: AppText.footnote.copyWith(color: c.label, fontWeight: FontWeight.w600),
                            ),
                            Text(
                              visible[i].detail,
                              style: AppText.caption.copyWith(fontFamily: AppFonts.din, color: c.label2, fontSize: 10),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (i < visible.length - 1) Container(height: 0.5, margin: const EdgeInsets.symmetric(vertical: 7), color: c.separator),
                ],
              ],
            ),
    );
  }
}
