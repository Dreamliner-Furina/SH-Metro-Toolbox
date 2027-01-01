// 本机神经学习驾驶舱：端侧双头 Transformer 实时拓扑动效、双维同心环形仪表盘、
// 三方策略对比柱状图、2,048 参数结构条与实时会话遥测，全部基于真实回放数据离线渲染。

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../data/engine/local_destination_ranker.dart';
import '../../data/engine/trip_transformer.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';

class LearningPage extends StatefulWidget {
  const LearningPage({super.key});
  @override
  State<LearningPage> createState() => _LearningPageState();
}

class _LearningPageState extends State<LearningPage> {
  bool _rulesOpen = false;

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final prefs = ctl.state.preferences;
    final c = context.c;
    final report = ctl.learningReport;
    final count = ctl.trainingTrips.length;
    final dur = context.reduceMotion ? Duration.zero : Motion.slow;

    final (badgeText, statusLine, accentGlow) = !prefs.personalized
        ? ('OFFLINE', '个性化选站已关闭', c.label3)
        : !ctl.learningEnabled
        ? ('RULES', '仅使用时间与同线规则', c.label2)
        : ctl.trainingFailed
        ? ('FALLBACK', '训练异常 · 已回退规则', c.warning)
        : ctl.training
        ? ('TRAINING', '端侧双头 Transformer 运算中', const Color(0xFF38BDF8))
        : count < 8
        ? ('WARMUP', '再记录 ${8 - count} 笔上海行程启动学习', const Color(0xFF818CF8))
        : ctl.rankerReady
        ? ('ACTIVE', '神经 / 统计策略已通过回放生效', const Color(0xFF34D399))
        : ('SHADOW', '影子评估中 · 胜出后自动接管', const Color(0xFF38BDF8));

    return AppPage(
      title: '本机学习',
      subtitle: '端侧双头 Transformer · 100% 离线内存运行',
      showBack: true,
      children: [
        // 1) 科幻全息神经核心拓扑 Hero 仪表板
        _NeuralCoreHero(
          badgeText: badgeText,
          statusLine: statusLine,
          glowColor: accentGlow,
          tripCount: count,
          maxTrips: LocalDestinationRanker.maxHistory,
          weightBytes: report?.bytes ?? TripTransformer.parameters * 4,
          training: ctl.training,
          active: ctl.rankerReady,
          enabled: prefs.personalized && ctl.learningEnabled,
        ),
        const SizedBox(height: Gap.x3),

        // 2) 核心开关控制卡（统一对齐，从设置页收拢至此）
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ToggleRow(
                title: '个性化选站',
                subtitle: '结合行程、固定路线与时段排序',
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
                            title: '双头 Transformer 学习与预加载',
                            subtitle: '近 96 笔上海行程端侧离线训练',
                            value: prefs.neuralRanking,
                            onChanged: (v) => ctl.setRecommendations(neural: v),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),

        // 3) 历史回放双同心环形仪表盘 + 三方柱状对比图
        const SectionLabel('历史回放'),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _PolicyGaugeCard(title: '出发站 Head', policy: report?.startPolicy, tint: const Color(0xFF0EA5E9))),
              const SizedBox(width: Gap.x2),
              Expanded(child: _PolicyGaugeCard(title: '目的地 Head', policy: report?.endPolicy, tint: const Color(0xFF10B981))),
            ],
          ),
        ),
        const SizedBox(height: Gap.x3),
        _ReplayBarChartCard(startPolicy: report?.startPolicy, endPolicy: report?.endPolicy),

        // 4) 架构参数占比条 + 实时会话遥测图
        const SectionLabel('参数矩阵与实时遥测'),
        _TelemetryCard(ctl: ctl, report: report),

        // 5) 渐进式折叠：算法口径与隐私边界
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
                          child: Text('回放门槛与隐私边界', style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w600)),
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
                              '• 样本范围：仅取最近 96 笔有效上海行程的起止站与时间，不含定位、票款、备注与模拟记录。\n'
                              '• 晋升门槛：第 9 笔起逐笔回放；需累计 ≥12 次比较、≥4 次有效学习、首选多命中 ≥2 次且前三与近 8 次不退步，神经头才接管排序。\n'
                              '• 绝对隐私：2,048 个 Float32 权重仅驻留本机内存，后台即清会话记忆，绝不上传云端。',
                              style: AppText.footnote.copyWith(color: c.label2, height: 1.55),
                            ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),

        // 6) 底部全宽规范操作区
        const SizedBox(height: Gap.x4),
        MorphButton(
          label: '从现在重新学习',
          glyph: G.repeat,
          tone: ButtonTone.secondary,
          onPressed: () async {
            if (!await confirmRemoval(
                  context,
                  '重新学习选站偏好',
                  confirmLabel: '滑动重新学习',
                  message: '设置时间分界并清空旧模型，之后仅学习新行程；账本、次卡与固定路线保留。',
                ) ||
                !context.mounted) {
              return false;
            }
            ctl.restartLearning();
            context.toast('已重置模型，保留乘车账本');
            return false;
          },
        ),
        const SizedBox(height: Gap.x2),
        MorphButton(
          label: '删除学习数据并关闭',
          glyph: G.trash,
          tone: ButtonTone.danger,
          onPressed: () async {
            if (!await confirmRemoval(
                  context,
                  '删除学习数据并关闭',
                  confirmLabel: '滑动删除并关闭',
                  message: '清除本机模型、会话与最近查询并关闭个性化；乘车账本、固定路线与次卡保持不变。',
                ) ||
                !context.mounted) {
              return false;
            }
            ctl.deleteLearningData();
            context.toast('已关闭学习，保留乘车账本', kind: ToastKind.info);
            return false;
          },
        ),
      ],
    );
  }
}

// MARK: - 1. 科幻双头 Transformer 神经拓扑 Hero

class _NeuralCoreHero extends StatefulWidget {
  const _NeuralCoreHero({
    required this.badgeText,
    required this.statusLine,
    required this.glowColor,
    required this.tripCount,
    required this.maxTrips,
    required this.weightBytes,
    required this.training,
    required this.active,
    required this.enabled,
  });

  final String badgeText;
  final String statusLine;
  final Color glowColor;
  final int tripCount;
  final int maxTrips;
  final int weightBytes;
  final bool training;
  final bool active;
  final bool enabled;

  @override
  State<_NeuralCoreHero> createState() => _NeuralCoreHeroState();
}

class _NeuralCoreHeroState extends State<_NeuralCoreHero> with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncClock();
  }

  @override
  void didUpdateWidget(_NeuralCoreHero old) {
    super.didUpdateWidget(old);
    if (old.enabled != widget.enabled || old.training != widget.training) _syncClock();
  }

  void _syncClock() {
    if (context.reduceMotion || !widget.enabled) {
      _pulse.stop();
      _pulse.value = 0.28;
    } else {
      final nextDur = Duration(milliseconds: widget.training ? 2100 : 5200);
      final changed = _pulse.duration != nextDur;
      _pulse.duration = nextDur;
      if (!_pulse.isAnimating || changed) _pulse.repeat();
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fillRatio = (widget.tripCount / widget.maxTrips).clamp(0.0, 1.0);
    const bgDeep = Color(0xFF0A101F);
    const bgMid = Color(0xFF101A33);
    const ink = Color(0xFFF1F5F9);
    const inkSub = Color(0xFF94A3B8);

    return ClipRSuperellipse(
      borderRadius: BorderRadius.circular(Radii.card),
      child: DecoratedBox(
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [bgMid, bgDeep],
          ),
          border: Border.all(color: widget.glowColor.withValues(alpha: 0.26), width: 1),
          borderRadius: BorderRadius.circular(Radii.card),
        ),
        child: Padding(
          padding: const EdgeInsets.all(Gap.x4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 顶部状态行
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: ShapeDecoration(
                      color: widget.glowColor.withValues(alpha: 0.18),
                      shape: RoundedSuperellipseBorder(
                        borderRadius: BorderRadius.circular(8),
                        side: BorderSide(color: widget.glowColor.withValues(alpha: 0.48), width: 0.8),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(color: widget.glowColor, shape: BoxShape.circle),
                        ),
                        const SizedBox(width: 5),
                        Text(
                          widget.badgeText,
                          style: AppText.num(11, weight: FontWeight.w700).copyWith(color: widget.glowColor, letterSpacing: 0.8),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: Gap.x2),
                  Expanded(
                    child: Text(
                      widget.statusLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.subhead.copyWith(color: ink, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Gap.x3),
              // 全息神经拓扑画布
              RepaintBoundary(
                child: ClipRSuperellipse(
                  borderRadius: BorderRadius.circular(14),
                  child: Container(
                    height: 158,
                    decoration: BoxDecoration(
                      color: const Color(0xFF070C17),
                      border: Border.all(color: const Color(0x1E94A3B8), width: 0.8),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: AnimatedBuilder(
                      animation: _pulse,
                      builder: (_, _) => CustomPaint(
                        size: Size.infinite,
                        painter: _TransformerTopologyPainter(
                          phase: _pulse.value,
                          fillRatio: fillRatio,
                          accent: widget.glowColor,
                          active: widget.active || widget.training,
                          enabled: widget.enabled,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: Gap.x3),
              // 3 格核心参数遥测胶囊（12dp 同心圆角）
              Row(
                children: [
                  Expanded(
                    child: _HeroMetricChip(
                      label: '可用样本',
                      value: '${widget.tripCount}',
                      unit: '/${widget.maxTrips}',
                      color: const Color(0xFF38BDF8),
                    ),
                  ),
                  const SizedBox(width: Gap.x2),
                  Expanded(
                    child: _HeroMetricChip(
                      label: '参数量',
                      value: '${TripTransformer.parameters}',
                      unit: 'f32',
                      color: const Color(0xFFA78BFA),
                    ),
                  ),
                  const SizedBox(width: Gap.x2),
                  Expanded(
                    child: _HeroMetricChip(
                      label: '权重体积',
                      value: (widget.weightBytes / 1024).toStringAsFixed(1),
                      unit: 'KB',
                      color: const Color(0xFF34D399),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Gap.x3),
              // 霓虹进度轨道
              Row(
                children: [
                  Text('上下文记忆窗口 ${LocalDestinationRanker.window} 程', style: AppText.caption.copyWith(color: inkSub)),
                  const Spacer(),
                  Text('${(fillRatio * 100).round()}%', style: AppText.num(12, weight: FontWeight.w700).copyWith(color: widget.glowColor)),
                ],
              ),
              const SizedBox(height: 6),
              ClipRSuperellipse(
                borderRadius: BorderRadius.circular(4),
                child: SizedBox(
                  height: 6,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      const ColoredBox(color: Color(0x2694A3B8)),
                      FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: fillRatio.clamp(0.03, 1.0),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(colors: [const Color(0xFF38BDF8), widget.glowColor]),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HeroMetricChip extends StatelessWidget {
  const _HeroMetricChip({required this.label, required this.value, required this.unit, required this.color});
  final String label;
  final String value;
  final String unit;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
    decoration: ShapeDecoration(
      color: const Color(0x1694A3B8),
      shape: RoundedSuperellipseBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: color.withValues(alpha: 0.25), width: 0.8),
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: AppText.caption.copyWith(color: const Color(0xFF94A3B8), fontSize: 10.5)),
        const SizedBox(height: 3),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(value, style: AppText.num(17, weight: FontWeight.w700).copyWith(color: const Color(0xFFF8FAFC))),
              const SizedBox(width: 2),
              Text(unit, style: AppText.num(10.5, weight: FontWeight.w500).copyWith(color: color)),
            ],
          ),
        ),
      ],
    ),
  );
}

class _TransformerTopologyPainter extends CustomPainter {
  _TransformerTopologyPainter({
    required this.phase,
    required this.fillRatio,
    required this.accent,
    required this.active,
    required this.enabled,
  });

  final double phase;
  final double fillRatio;
  final Color accent;
  final bool active;
  final bool enabled;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;

    // 1) 微弱坐标网格与扫描光带
    final gridPaint = Paint()
      ..color = const Color(0x1264748B)
      ..strokeWidth = 0.6;
    for (var x = 18.0; x < w; x += 22) {
      canvas.drawLine(Offset(x, 0), Offset(x, h), gridPaint);
    }
    for (var y = 18.0; y < h; y += 22) {
      canvas.drawLine(Offset(0, y), Offset(w, y), gridPaint);
    }
    if (enabled) {
      final scanX = ((phase * 1.4) % 1.4 - 0.2) * w;
      final scanRect = Rect.fromLTWH(scanX - 36, 0, 72, h);
      canvas.drawRect(
        scanRect,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset(scanX - 36, 0),
            Offset(scanX + 36, 0),
            [const Color(0x0038BDF8), accent.withValues(alpha: 0.10), const Color(0x0038BDF8)],
            const [0.0, 0.5, 1.0],
          ),
      );
    }

    // 2) 四级结构坐标：Memory(左) -> Dual-Head Q/K/V(中左) -> FFN 16->24->16(中右) -> Pointer(右)
    final memX = w * 0.11;
    final headX = w * 0.38;
    final ffnX = w * 0.64;
    final outX = w * 0.87;

    const tokenCount = 6;
    final tokens = <Offset>[
      for (var i = 0; i < tokenCount; i++) Offset(memX, h * (0.16 + i * 0.135)),
    ];
    final head0 = Offset(headX, h * 0.33);
    final head1 = Offset(headX, h * 0.67);
    final ffnCenter = Offset(ffnX, h * 0.50);
    final outCenter = Offset(outX, h * 0.50);

    const head0Col = Color(0xFF38BDF8);
    const head1Col = Color(0xFFA78BFA);
    const outCol = Color(0xFF34D399);

    void drawArc(Offset a, Offset b, Color col, double weight, double travelOffset) {
      final midX = (a.dx + b.dx) / 2;
      final path = Path()
        ..moveTo(a.dx, a.dy)
        ..cubicTo(midX, a.dy, midX, b.dy, b.dx, b.dy);
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8 + weight * 1.4
          ..color = col.withValues(alpha: enabled ? (0.14 + weight * 0.34) : 0.08),
      );
      if (enabled && weight > 0.35) {
        final t = (phase * 2.0 + travelOffset) % 1.0;
        final mt = 1 - t;
        final px = mt * mt * mt * a.dx + 3 * mt * mt * t * midX + 3 * mt * t * t * midX + t * t * t * b.dx;
        final py = mt * mt * mt * a.dy + 3 * mt * mt * t * a.dy + 3 * mt * t * t * b.dy + t * t * t * b.dy;
        canvas.drawCircle(Offset(px, py), 2.3, Paint()..color = col.withValues(alpha: 0.92));
      }
    }

    // Memory -> Head 0 & Head 1 注意力连线
    final activeTokens = math.max(2, (fillRatio * tokenCount).ceil());
    for (var i = 0; i < tokenCount; i++) {
      final lit = i < activeTokens;
      final w0 = lit ? (0.35 + 0.65 * (0.5 + 0.5 * math.sin(phase * math.pi * 2 + i * 1.1))) : 0.12;
      final w1 = lit ? (0.35 + 0.65 * (0.5 + 0.5 * math.cos(phase * math.pi * 2 + i * 0.9))) : 0.12;
      drawArc(tokens[i], head0, head0Col, w0, i * 0.17);
      drawArc(tokens[i], head1, head1Col, w1, i * 0.23 + 0.5);
    }

    // Heads -> FFN -> Pointer 连线
    drawArc(head0, ffnCenter, head0Col, 0.82, 0.2);
    drawArc(head1, ffnCenter, head1Col, 0.82, 0.7);
    drawArc(ffnCenter, outCenter, outCol, active ? 0.95 : 0.55, 0.45);

    // 绘制左侧 Memory Token 节点
    for (var i = 0; i < tokenCount; i++) {
      final lit = i < activeTokens;
      final col = lit ? head0Col : const Color(0xFF334155);
      canvas.drawCircle(tokens[i], lit ? 4.5 : 3.2, Paint()..color = col.withValues(alpha: lit ? 0.28 : 0.2));
      canvas.drawCircle(tokens[i], lit ? 2.6 : 2.0, Paint()..color = col);
    }

    // 绘制 Head 0 & Head 1 双头核心环
    for (final (center, col) in [(head0, head0Col), (head1, head1Col)]) {
      final pulseR = 11.0 + 3.0 * math.sin(phase * math.pi * 4);
      canvas.drawCircle(center, pulseR, Paint()..color = col.withValues(alpha: enabled ? 0.16 : 0.06));
      canvas.drawCircle(
        center,
        9.0,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = col.withValues(alpha: enabled ? 0.9 : 0.35),
      );
      canvas.drawCircle(center, 3.8, Paint()..color = col);
    }

    // 绘制中右 FFN 4×6 激活矩阵晶格（24 维隐层）
    const cols = 4, rows = 6;
    const cell = 6.5, gap = 3.0;
    final gridW = cols * cell + (cols - 1) * gap;
    final gridH = rows * cell + (rows - 1) * gap;
    final gx0 = ffnCenter.dx - gridW / 2;
    final gy0 = ffnCenter.dy - gridH / 2;
    for (var r = 0; r < rows; r++) {
      for (var cIdx = 0; cIdx < cols; cIdx++) {
        final wave = 0.5 + 0.5 * math.sin(phase * math.pi * 4 + r * 0.7 + cIdx * 1.1);
        final alpha = enabled ? (0.18 + 0.72 * wave * (active ? 1.0 : 0.65)) : 0.14;
        final cellCol = Color.lerp(head0Col, head1Col, (r + cIdx) / (rows + cols - 2))!;
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(gx0 + cIdx * (cell + gap), gy0 + r * (cell + gap), cell, cell), const Radius.circular(2)),
          Paint()..color = cellCol.withValues(alpha: alpha),
        );
      }
    }

    // 绘制右侧 Pointer Softmax 旋转目标环
    final outerR = 19.0;
    canvas.drawCircle(
      outCenter,
      outerR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = outCol.withValues(alpha: 0.25),
    );
    final sweepStart = phase * math.pi * 2;
    canvas.drawArc(
      Rect.fromCircle(center: outCenter, radius: outerR),
      sweepStart,
      math.pi * 1.25,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 2.4
        ..color = enabled ? outCol : const Color(0xFF475569),
    );
    canvas.drawCircle(outCenter, 8.5, Paint()..color = outCol.withValues(alpha: enabled ? 0.22 : 0.08));
    canvas.drawCircle(outCenter, 4.2, Paint()..color = enabled ? outCol : const Color(0xFF64748B));

    // 底部极简英文架构标注
    void label(String text, double cx) {
      final tp = TextPainter(
        text: TextSpan(
          text: text,
          style: AppText.num(9.5, weight: FontWeight.w600).copyWith(color: const Color(0xFF64748B), letterSpacing: 0.5),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(cx - tp.width / 2, h - 15));
      tp.dispose();
    }

    label('MEM×32', memX);
    label('2-HEAD', headX);
    label('FFN·24', ffnX);
    label('PTR', outX);
  }

  @override
  bool shouldRepaint(_TransformerTopologyPainter old) =>
      old.phase != phase || old.fillRatio != fillRatio || old.accent != accent || old.active != active || old.enabled != enabled;
}

// MARK: - 2. 双同心圆环命中率仪表盘（外环 Top-3 / 内环 Top-1）

class _PolicyGaugeCard extends StatelessWidget {
  const _PolicyGaugeCard({required this.title, required this.policy, required this.tint});
  final String title;
  final TaskPolicy? policy;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final s = policy?.served;
    final n = s?.samples ?? 0;
    final top1 = n == 0 ? 0.0 : (s!.learnedFirst / n).clamp(0.0, 1.0);
    final top3 = n == 0 ? 0.0 : (s!.learnedThree / n).clamp(0.0, 1.0);
    final status = policy == null
        ? '待启动'
        : policy!.allowNeural
        ? '神经生效'
        : policy!.stats.enabled
        ? '统计生效'
        : '规则观察';
    final statusCol = (policy?.enabled ?? false) ? c.success : c.label2;

    return AppCard(
      padding: const EdgeInsets.all(Gap.x3 + 2),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(title, style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w600)),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: ShapeDecoration(
                  color: statusCol.withValues(alpha: 0.14),
                  shape: squircle(6) as OutlinedBorder,
                ),
                child: Text(status, style: AppText.caption.copyWith(color: statusCol, fontSize: 10.5)),
              ),
            ],
          ),
          const SizedBox(height: Gap.x3),
          SizedBox(
            width: 102,
            height: 102,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 780),
              curve: Motion.emphasized,
              builder: (_, anim, _) => Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: const Size(102, 102),
                    painter: _ConcentricGaugePainter(
                      outerValue: top3 * anim,
                      innerValue: top1 * anim,
                      tint: tint,
                      track: c.elev2,
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        n == 0 ? '—' : '${(top1 * 100).round()}%',
                        style: AppText.num(21, weight: FontWeight.w700).copyWith(color: c.label),
                      ),
                      Text('Top-1', style: AppText.caption.copyWith(color: c.label3, fontSize: 10)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: Gap.x2),
          Text(
            n == 0 ? '暂无回放样本' : 'Top-3 ${(top3 * 100).round()}% · $n 次',
            style: AppText.caption.copyWith(color: c.label2),
          ),
        ],
      ),
    );
  }
}

class _ConcentricGaugePainter extends CustomPainter {
  _ConcentricGaugePainter({required this.outerValue, required this.innerValue, required this.tint, required this.track});
  final double outerValue;
  final double innerValue;
  final Color tint;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const start = -math.pi / 2;

    void ring(double r, double stroke, double val, Color color) {
      canvas.drawCircle(
        center,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..color = track,
      );
      if (val > 0.005) {
        canvas.drawArc(
          Rect.fromCircle(center: center, radius: r),
          start,
          math.pi * 2 * val,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeCap = StrokeCap.round
            ..strokeWidth = stroke
            ..color = color,
        );
      }
    }

    ring(size.width * 0.45, 5.5, outerValue, tint.withValues(alpha: 0.42));
    ring(size.width * 0.35, 7.5, innerValue, tint);
  }

  @override
  bool shouldRepaint(_ConcentricGaugePainter old) =>
      old.outerValue != outerValue || old.innerValue != innerValue || old.tint != tint || old.track != track;
}

// MARK: - 3. 规则 / 统计 / 神经 三方分组柱状图

class _ReplayBarChartCard extends StatelessWidget {
  const _ReplayBarChartCard({required this.startPolicy, required this.endPolicy});
  final TaskPolicy? startPolicy;
  final TaskPolicy? endPolicy;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    double rate(int hits, int n) => n <= 0 ? 0.0 : (hits / n).clamp(0.0, 1.0);

    final sp = startPolicy;
    final ep = endPolicy;
    final sn = sp?.served.samples ?? 0;
    final en = ep?.served.samples ?? 0;

    final groups = <_BarGroup>[
      _BarGroup(
        label: '出发 Top-1',
        rule: rate(sp?.served.ruleFirst ?? 0, sn),
        stats: rate(sp?.stats.learnedFirst ?? 0, sp?.stats.samples ?? 0),
        neural: rate(sp?.againstRule.learnedFirst ?? 0, sp?.againstRule.samples ?? 0),
      ),
      _BarGroup(
        label: '出发 Top-3',
        rule: rate(sp?.served.ruleThree ?? 0, sn),
        stats: rate(sp?.stats.learnedThree ?? 0, sp?.stats.samples ?? 0),
        neural: rate(sp?.againstRule.learnedThree ?? 0, sp?.againstRule.samples ?? 0),
      ),
      _BarGroup(
        label: '目的 Top-1',
        rule: rate(ep?.served.ruleFirst ?? 0, en),
        stats: rate(ep?.stats.learnedFirst ?? 0, ep?.stats.samples ?? 0),
        neural: rate(ep?.againstRule.learnedFirst ?? 0, ep?.againstRule.samples ?? 0),
      ),
      _BarGroup(
        label: '目的 Top-3',
        rule: rate(ep?.served.ruleThree ?? 0, en),
        stats: rate(ep?.stats.learnedThree ?? 0, ep?.stats.samples ?? 0),
        neural: rate(ep?.againstRule.learnedThree ?? 0, ep?.againstRule.samples ?? 0),
      ),
    ];

    final switches = (sp?.switches ?? 0) + (ep?.switches ?? 0);
    final wins = (sp?.wins ?? 0) + (ep?.wins ?? 0);
    final losses = (sp?.losses ?? 0) + (ep?.losses ?? 0);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('策略命中率对照', style: AppText.headline.copyWith(color: c.label)),
              ),
              _LegendDot('规则', c.label3),
              const SizedBox(width: 8),
              _LegendDot('统计', const Color(0xFF0EA5E9)),
              const SizedBox(width: 8),
              _LegendDot('神经', const Color(0xFF10B981)),
            ],
          ),
          const SizedBox(height: Gap.x3),
          SizedBox(
            height: 138,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: 1),
              duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 700),
              curve: Motion.emphasized,
              builder: (_, anim, _) => CustomPaint(
                size: Size.infinite,
                painter: _GroupedBarPainter(
                  groups: groups,
                  anim: anim,
                  ruleColor: c.label3,
                  statsColor: const Color(0xFF0EA5E9),
                  neuralColor: const Color(0xFF10B981),
                  gridColor: c.separator,
                  labelColor: c.label2,
                ),
              ),
            ),
          ),
          const SizedBox(height: Gap.x3),
          Container(height: 0.5, color: c.separator),
          const SizedBox(height: Gap.x2),
          Row(
            children: [
              Expanded(child: _MiniStat('策略改排', '$switches 次', c.label)),
              Expanded(child: _MiniStat('多猜对', '+$wins', c.success)),
              Expanded(child: _MiniStat('少猜对', '-$losses', losses > 0 ? c.warning : c.label2)),
            ],
          ),
        ],
      ),
    );
  }
}

class _BarGroup {
  const _BarGroup({required this.label, required this.rule, required this.stats, required this.neural});
  final String label;
  final double rule;
  final double stats;
  final double neural;
}

class _GroupedBarPainter extends CustomPainter {
  _GroupedBarPainter({
    required this.groups,
    required this.anim,
    required this.ruleColor,
    required this.statsColor,
    required this.neuralColor,
    required this.gridColor,
    required this.labelColor,
  });

  final List<_BarGroup> groups;
  final double anim;
  final Color ruleColor;
  final Color statsColor;
  final Color neuralColor;
  final Color gridColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    const topPad = 14.0;
    const bottomPad = 24.0;
    const leftPad = 26.0;
    final chartH = size.height - topPad - bottomPad;
    final chartW = size.width - leftPad;

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.7;

    for (final level in [0.0, 0.5, 1.0]) {
      final y = topPad + chartH * (1 - level);
      canvas.drawLine(Offset(leftPad, y), Offset(size.width, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: '${(level * 100).round()}%',
          style: AppText.num(9.5).copyWith(color: labelColor),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, y - tp.height / 2));
      tp.dispose();
    }

    final slotW = chartW / groups.length;
    const barW = 9.0;
    const barGap = 4.0;

    for (var i = 0; i < groups.length; i++) {
      final g = groups[i];
      final cx = leftPad + slotW * (i + 0.5);
      final vals = [(g.rule, ruleColor), (g.stats, statsColor), (g.neural, neuralColor)];
      final totalW = vals.length * barW + (vals.length - 1) * barGap;
      final startX = cx - totalW / 2;

      for (var j = 0; j < vals.length; j++) {
        final (v, col) = vals[j];
        final bh = math.max(3.0, chartH * v * anim);
        final rect = Rect.fromLTWH(startX + j * (barW + barGap), topPad + chartH - bh, barW, bh);
        canvas.drawRRect(
          RRect.fromRectAndCorners(rect, topLeft: const Radius.circular(4), topRight: const Radius.circular(4)),
          Paint()..color = col.withValues(alpha: v > 0 ? 0.92 : 0.25),
        );
      }

      final tp = TextPainter(
        text: TextSpan(text: g.label, style: AppText.caption.copyWith(color: labelColor, fontSize: 10.5)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(cx - tp.width / 2, size.height - bottomPad + 7));
      tp.dispose();
    }
  }

  @override
  bool shouldRepaint(_GroupedBarPainter old) => old.anim != anim || old.groups != groups;
}

class _LegendDot extends StatelessWidget {
  const _LegendDot(this.label, this.color);
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(width: 7, height: 7, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
      const SizedBox(width: 4),
      Text(label, style: AppText.caption.copyWith(color: context.c.label2, fontSize: 11)),
    ],
  );
}

class _MiniStat extends StatelessWidget {
  const _MiniStat(this.label, this.value, this.color);
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(label, style: AppText.caption.copyWith(color: context.c.label2)),
      const SizedBox(height: 2),
      Text(value, style: AppText.num(16, weight: FontWeight.w700).copyWith(color: color)),
    ],
  );
}

// MARK: - 4. 参数结构占比条 & 本次会话遥测图

class _TelemetryCard extends StatelessWidget {
  const _TelemetryCard({required this.ctl, required this.report});
  final ToolboxController ctl;
  final LocalDestinationRanker? report;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final sess = ctl.session;
    final nav = ctl.navigation;
    final selN = sess.selections;
    final firstRate = selN == 0 ? 0.0 : sess.first / selN;
    final threeRate = selN == 0 ? 0.0 : sess.three / selN;
    final navRate = nav.trials == 0 ? 0.0 : nav.hits / nav.trials;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('参数矩阵解剖（2,048 f32）', style: AppText.bodyStrong.copyWith(color: c.label))),
              Text('优化器 ${((report?.optimizerBytes ?? 0) / 1024).toStringAsFixed(1)} KB', style: AppText.caption.copyWith(color: c.label2)),
            ],
          ),
          const SizedBox(height: Gap.x2),
          // 分段比例条：Q/K/V/O 50% · FFN 37.5% · Pointer 12.5%
          ClipRSuperellipse(
            borderRadius: BorderRadius.circular(6),
            child: const SizedBox(
              height: 10,
              child: Row(
                children: [
                  Expanded(flex: 500, child: ColoredBox(color: Color(0xFF0EA5E9))),
                  SizedBox(width: 2),
                  Expanded(flex: 375, child: ColoredBox(color: Color(0xFF8B5CF6))),
                  SizedBox(width: 2),
                  Expanded(flex: 125, child: ColoredBox(color: Color(0xFF10B981))),
                ],
              ),
            ),
          ),
          const SizedBox(height: Gap.x2),
          const Wrap(
            spacing: 12,
            runSpacing: 4,
            children: [
              _LegendDot('Q/K/V/O 1,024', Color(0xFF0EA5E9)),
              _LegendDot('FFN 768', Color(0xFF8B5CF6)),
              _LegendDot('Pointer 256', Color(0xFF10B981)),
            ],
          ),
          const SizedBox(height: Gap.x4),
          Container(height: 0.5, color: c.separator),
          const SizedBox(height: Gap.x3),
          Row(
            children: [
              Expanded(child: Text('本次会话遥测', style: AppText.bodyStrong.copyWith(color: c.label))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(8) as OutlinedBorder),
                child: Text(
                  '${ctl.currentActivity} → ${sess.next?.title ?? '待机'}',
                  style: AppText.caption.copyWith(color: c.accentText, fontSize: 10.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: Gap.x3),
          _TelemetryMeter(label: '选站首选命中', value: firstRate, trailing: '${sess.first} / $selN', color: const Color(0xFF0EA5E9)),
          const SizedBox(height: Gap.x2),
          _TelemetryMeter(label: '选站前三命中', value: threeRate, trailing: '${sess.three} / $selN', color: const Color(0xFF8B5CF6)),
          const SizedBox(height: Gap.x2),
          _TelemetryMeter(label: '下一页预加载命中', value: navRate, trailing: '${nav.hits} / ${nav.trials}', color: const Color(0xFF10B981)),
        ],
      ),
    );
  }
}

class _TelemetryMeter extends StatelessWidget {
  const _TelemetryMeter({required this.label, required this.value, required this.trailing, required this.color});
  final String label;
  final double value;
  final String trailing;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: AppText.footnote.copyWith(color: c.label2))),
            Text(trailing, style: AppText.num(12, weight: FontWeight.w600).copyWith(color: c.label)),
          ],
        ),
        const SizedBox(height: 5),
        ProgressTrack(value: value.clamp(0.0, 1.0), color: color, height: 6),
      ],
    );
  }
}
