// 推理剧场：把 AMIE 一次真实前向推理拆成 6 个可逐帧观看的阶段。
// 每一帧只画本次推理产生的真实张量与标量（嵌入向量、情景检索相似度、先验 / 后验、路由耗时、
// 多头注意力、Repeat–Explore 门控、校准概率与弃权阈值），不画任何装饰性的假数据。
//
// 交互：自动逐步播放（可见且未开启减弱动效时），点击轨道节点定格到该步，点击播放键重新推理。

import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';

import '../../../data/engine/amie_fast_path.dart';
import '../../../data/engine/neural_telemetry.dart';
import '../../../data/network/metro_network.dart';
import '../../../design/glyphs.dart';
import '../../../design/tokens.dart';
import '../../../widgets/core.dart';
import 'neural_theme.dart';

// MARK: - 生命周期色

Signal lifecycleSignal(EngineLifecycleState st, NeuralPalette p) => switch (st) {
      EngineLifecycleState.active => p.bayes,
      EngineLifecycleState.idle || EngineLifecycleState.loading => p.neural,
      EngineLifecycleState.inferring || EngineLifecycleState.training || EngineLifecycleState.adapting => p.neural,
      EngineLifecycleState.shadow => p.explore,
      EngineLifecycleState.paused => p.memory,
      EngineLifecycleState.fallback => p.alert,
      EngineLifecycleState.rulesOnly || EngineLifecycleState.offline => p.neutral,
    };

// MARK: - 阶段定义

class _Stage {
  const _Stage(this.no, this.name, this.glyph, this.signal);
  final String no;
  final String name;
  final Glyph glyph;
  final Signal Function(NeuralPalette) signal;
}

final _stages = <_Stage>[
  _Stage('01', '图谱嵌入', NG.embed, (p) => p.neural),
  _Stage('02', '后验与记忆', NG.memory, (p) => p.memory),
  _Stage('03', '动态路由', NG.route, (p) => p.bayes),
  _Stage('04', '循环注意', NG.attention, (p) => p.explore),
  _Stage('05', '双头门控', NG.gate, (p) => p.bayes),
  _Stage('06', '效用裁决', NG.verdict, (p) => p.neural),
];

// MARK: - 剧场

class InferenceTheatre extends StatefulWidget {
  const InferenceTheatre({
    super.key,
    required this.lifecycle,
    required this.observation,
    required this.fullMap,
    required this.originEmbedding,
    required this.dModel,
    required this.heads,
    required this.loops,
    required this.active,
    required this.onReplay,
  });

  final EngineLifecycleState lifecycle;
  final PredictionObservation? observation;
  final MetroFullMapNetwork fullMap;
  final Float32List? originEmbedding;
  final int dModel, heads, loops;

  /// 页面在前台且为当前路由：否则停止一切循环动画。
  final bool active;
  final VoidCallback onReplay;

  @override
  State<InferenceTheatre> createState() => _InferenceTheatreState();
}

class _InferenceTheatreState extends State<InferenceTheatre> with TickerProviderStateMixin {
  late final AnimationController _ambient = AnimationController(vsync: this, duration: const Duration(seconds: 6));
  late final AnimationController _hold = AnimationController(vsync: this, duration: NMotion.stepHold);
  late final AnimationController _reveal = AnimationController(vsync: this, duration: const Duration(milliseconds: 1100));
  int _step = 0;
  bool _auto = true;

  bool get _motion => widget.active && !context.reduceMotion;

  @override
  void initState() {
    super.initState();
    _hold.addStatusListener((s) {
      if (s == AnimationStatus.completed && _auto && mounted) {
        _go(_step == _stages.length - 1 ? 0 : _step + 1, fromUser: false);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(restart: _reveal.value == 0);
  }

  @override
  void didUpdateWidget(covariant InferenceTheatre old) {
    super.didUpdateWidget(old);
    if (old.observation?.timestampMs != widget.observation?.timestampMs && widget.observation != null) {
      _auto = true;
      _go(0, fromUser: false);
    }
    _sync();
  }

  void _sync({bool restart = false}) {
    if (!_motion) {
      _ambient.stop();
      _hold.stop();
      _reveal.value = 1;
      return;
    }
    if (!_ambient.isAnimating) _ambient.repeat();
    if (restart) _springReveal();
    if (_auto && widget.observation != null && !_hold.isAnimating && _hold.value < 1) _hold.forward();
  }

  void _go(int i, {required bool fromUser}) {
    setState(() {
      _step = i;
      if (fromUser) _auto = false;
    });
    if (!_motion) {
      _reveal.value = 1;
      return;
    }
    _springReveal();
    _hold.value = 0;
    if (_auto) _hold.forward();
  }

  /// 显影由弹簧驱动（有界控制器会截住过冲，只保留弹簧的起势与收尾手感）。
  void _springReveal() {
    _reveal.value = 0;
    _reveal.animateWith(SpringSimulation(NSpring.make(70, .92), 0, 1.0001, 0));
  }

  void _replay() {
    _auto = true;
    widget.onReplay();
    _go(0, fromUser: false);
  }

  @override
  void dispose() {
    _ambient.dispose();
    _hold.dispose();
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final obs = widget.observation;
    final life = lifecycleSignal(widget.lifecycle, p);
    final stage = _stages[_step];
    final stageSignal = _step == 5 && (obs?.utilityDecision?.abstained ?? false) ? p.memory : stage.signal(p);

    return InstrumentPanel(
      accent: life,
      padding: const EdgeInsets.fromLTRB(Gap.x4, Gap.x3, Gap.x4, Gap.x4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 状态行
          Row(
            children: [
              SignalLamp(signal: life, live: widget.active),
              const SizedBox(width: 2),
              Text(widget.lifecycle.code, style: din(12, life.line, ls: 1.4)),
              const SizedBox(width: Gap.x2),
              Expanded(
                child: Text(
                  widget.lifecycle.label,
                  style: AppText.footnote.copyWith(color: p.ink2),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              _ReplayButton(onTap: _replay, auto: _auto && _motion),
            ],
          ),
          const SizedBox(height: Gap.x2),
          _PredictionHeadline(observation: obs),
          const SizedBox(height: Gap.x3),

          // 舞台
          SizedBox(
            height: 248,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: p.well.withValues(alpha: p.isDark ? .7 : .55),
                  border: Border.all(color: p.glassEdge, width: .6),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: RepaintBoundary(
                  child: AnimatedSwitcher(
                    duration: NMotion.of(context, NMotion.swap),
                    switchInCurve: Motion.springCurve(Motion.gentle),
                    switchOutCurve: Curves.easeInCubic,
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a.drive(CurveTween(curve: const Interval(0, .6))),
                      child: ScaleTransition(scale: Tween(begin: .955, end: 1.0).animate(a), child: child),
                    ),
                    child: KeyedSubtree(
                      key: ValueKey('${obs?.timestampMs}-$_step'),
                      child: obs == null
                          ? _IdleStage(ambient: _ambient, onRun: _replay)
                          : AnimatedBuilder(
                              animation: Listenable.merge([_ambient, _reveal]),
                              builder: (_, _) => CustomPaint(
                                foregroundPainter: HudFramePainter(
                                  p,
                                  accent: stageSignal,
                                  tl: 'AMIE/${stage.no} ${_codes[_step]}',
                                  tr: _clock(obs.timestampMs),
                                  bl: _hudBottomLeft(_step, obs),
                                  br: _hudBottomRight(_step, obs),
                                  scan: _motion ? seg(_reveal.value, 0, .75) : 1,
                                ),
                                child: _stageFor(_step, obs, p, _reveal.value, _ambient.value),
                              ),
                            ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: Gap.x3 + 2),

          // 阶段轨道
          _StageRail(
            step: _step,
            hold: _hold,
            ambient: _ambient,
            enabled: obs != null,
            onSelect: (i) => _go(i, fromUser: true),
          ),
          const SizedBox(height: Gap.x3),
          Row(
            children: [
              Text(stage.no, style: din(13, stageSignal.line, ls: .6)),
              const SizedBox(width: 6),
              Expanded(
                child: AnimatedSwitcher(
                  duration: NMotion.of(context, const Duration(milliseconds: 280)),
                  transitionBuilder: (c, a) => FadeTransition(
                    opacity: a,
                    child: SlideTransition(position: Tween(begin: const Offset(0, .35), end: Offset.zero).animate(a), child: c),
                  ),
                  layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
                  child: Text(
                    stage.name,
                    key: ValueKey(_step),
                    style: AppText.subhead.copyWith(color: p.ink, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              if (obs != null) _stageReadout(_step, obs, p, stageSignal),
            ],
          ),
          if (obs != null) ...[
            const SizedBox(height: Gap.x3),
            Container(height: .6, color: p.gridStrong),
            const SizedBox(height: 6),
            TelemetryTicker(items: _tickerItems(obs, p), active: widget.active),
          ],
        ],
      ),
    );
  }

  static const _codes = ['EMBED', 'RETRIEVE', 'ROUTE', 'ATTEND', 'GATE', 'DECIDE'];

  String _clock(int ms) {
    final d = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(d.hour)}:${two(d.minute)}:${two(d.second)}.${d.millisecond.toString().padLeft(3, '0')}';
  }

  String _hudBottomLeft(int i, PredictionObservation o) => switch (i) {
        0 => 'TABLE ${widget.dModel}D · ${o.visitedStations.length} VISITED',
        1 => 'EPISODES ${o.topEpisodes.length} · HIST ${o.historyCount}',
        2 => 'EXIT p≥0.86 · H≤0.55 · n≥6',
        3 => 'H=${widget.heads} · T=${widget.loops} · M=${o.memoryLabels.length}',
        4 => 'W_B ${fmtPct(o.bayesWeight)} · W_N ${fmtPct(o.neuralWeight)}',
        _ => o.utilityDecision == null ? 'NO UTILITY' : 'τ ${fmtPct(o.utilityDecision!.abstainThreshold)}',
      };

  String _hudBottomRight(int i, PredictionObservation o) => switch (i) {
        0 => o.originName == null ? 'ORIGIN ∅' : 'Q ← ${o.isOriginTask ? 'ORIGIN TASK' : 'DEST TASK'}',
        1 => 'H ${o.posteriorEntropy.toStringAsFixed(3)}',
        2 => 'Σ ${fmtMicros(o.latencyMicros)}',
        3 => o.attentions.isEmpty ? 'SKIPPED' : 'Σα=1 / HEAD',
        4 => 'r ${o.copyGate.toStringAsFixed(3)}',
        _ => 'P̂ ${(o.utilityDecision?.calibratedTopProb ?? 0).toStringAsFixed(3)}',
      };

  List<TickerItem> _tickerItems(PredictionObservation o, NeuralPalette p) => [
        TickerItem('LAT', fmtMicros(o.latencyMicros), p.neural),
        TickerItem('PATH', o.computePath.code, o.computePath == AmieComputePath.fastExit ? p.bayes : p.neural),
        TickerItem('H', o.posteriorEntropy.toStringAsFixed(3), p.memory),
        TickerItem('r', o.copyGate.toStringAsFixed(3), p.bayes),
        TickerItem('‖z‖', o.zUserNorm.toStringAsFixed(3), p.explore),
        TickerItem('MEM', '${o.memoryLabels.length}', p.memory),
        TickerItem('HIST', '${o.historyCount}/96', p.neutral),
        TickerItem('W_B', o.bayesWeight.toStringAsFixed(3), p.bayes),
        TickerItem('W_N', o.neuralWeight.toStringAsFixed(3), p.neural),
        if (o.utilityDecision != null) TickerItem('E[U]', o.utilityDecision!.expectedUtility.toStringAsFixed(3), p.neural),
        if (o.candidates.isNotEmpty) TickerItem('TOP', '${o.candidates.first.stationName} ${fmtPct(o.candidates.first.pFinal, 1)}', p.bayes),
        TickerItem('SRC', o.sourceLabel, p.neutral),
      ];

  Widget _stageReadout(int i, PredictionObservation o, NeuralPalette p, Signal s) {
    final text = switch (i) {
      0 => 'd=${widget.dModel} · ${o.memoryLabels.length} tok',
      1 => 'H ${o.posteriorEntropy.toStringAsFixed(2)}',
      2 => o.computePath.code,
      3 => o.attentions.isEmpty ? 'BYPASS' : '${widget.heads}×${o.memoryLabels.length} · T${o.attentions.length}',
      4 => 'r ${fmtPct(o.copyGate)}',
      _ => o.utilityDecision == null
          ? fmtPct(o.candidates.isEmpty ? 0 : o.candidates.first.pFinal)
          : 'EU ${o.utilityDecision!.expectedUtility >= 0 ? '+' : ''}${o.utilityDecision!.expectedUtility.toStringAsFixed(2)}',
    };
    return ReadoutChip(text: text, signal: s, dense: true);
  }

  Widget _stageFor(int i, PredictionObservation o, NeuralPalette p, double t, double clock) => switch (i) {
        0 => CustomPaint(
            painter: _EmbedPainter(p, widget.fullMap, o, widget.originEmbedding, t, clock),
            size: Size.infinite,
          ),
        1 => _RetrievalStage(observation: o, t: t),
        2 => CustomPaint(painter: _RoutePainter(p, o, t, clock), size: Size.infinite),
        3 => o.attentions.isEmpty
            ? _BypassStage(observation: o, t: t)
            : CustomPaint(painter: _AttentionPainter(p, o, t, clock), size: Size.infinite),
        4 => _GateStage(observation: o, t: t),
        _ => _VerdictStage(observation: o, t: t),
      };
}

// MARK: - 顶部预测读数

class _PredictionHeadline extends StatelessWidget {
  const _PredictionHeadline({required this.observation});
  final PredictionObservation? observation;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final o = observation;
    final top = (o == null || o.candidates.isEmpty) ? null : o.candidates.first;
    final origin = o == null ? '—' : (o.isOriginTask ? '出发站' : (o.originName ?? '—'));
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(origin, style: AppText.footnote.copyWith(color: p.ink2), maxLines: 1, overflow: TextOverflow.ellipsis),
                  ),
                  const SizedBox(width: 4),
                  GlyphIcon(G.arrowRight, size: 12, color: p.ink3),
                ],
              ),
              const SizedBox(height: 2),
              AnimatedSwitcher(
                duration: NMotion.of(context, NMotion.swap),
                transitionBuilder: (c, a) => FadeTransition(
                  opacity: a,
                  child: SlideTransition(position: Tween(begin: const Offset(0, .25), end: Offset.zero).animate(a), child: c),
                ),
                layoutBuilder: (cur, prev) => Stack(alignment: Alignment.bottomLeft, children: [...prev, ?cur]),
                child: DecodeText(
                  top?.stationName ?? '等待推理',
                  key: ValueKey(top?.stationName),
                  style: AppText.title.copyWith(color: top == null ? p.ink3 : p.ink, fontWeight: FontWeight.w700, letterSpacing: -.3),
                ),
              ),
            ],
          ),
        ),
        if (top != null) ...[
          const SizedBox(width: Gap.x3),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              TweenNumber(
                value: top.pFinal * 100,
                format: (v) => v.toStringAsFixed(v >= 10 ? 0 : 1),
                style: din(38, p.ink, ls: -1.2),
              ),
              Text('%', style: din(16, p.ink2)),
            ],
          ),
        ],
      ],
    );
  }
}

// MARK: - 播放键

class _ReplayButton extends StatelessWidget {
  const _ReplayButton({required this.onTap, required this.auto});
  final VoidCallback onTap;
  final bool auto;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Semantics(
      button: true,
      label: '重新推理',
      child: Pressable(
        onTap: onTap,
        scale: .9,
        child: SizedBox.square(
          dimension: Gap.hit,
          child: Center(
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: ShapeDecoration(
                shape: CircleBorder(side: BorderSide(color: p.glassEdge, width: .8)),
                color: p.glass,
                shadows: p.isDark ? null : const [BoxShadow(color: Color(0x140B2545), blurRadius: 10, offset: Offset(0, 3))],
              ),
              child: Padding(
                padding: const EdgeInsets.only(left: 1.5),
                child: GlyphIcon(NG.play, size: 14, color: p.ink),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// MARK: - 阶段轨道

class _StageRail extends StatelessWidget {
  const _StageRail({required this.step, required this.hold, required this.ambient, required this.enabled, required this.onSelect});
  final int step;
  final Animation<double> hold;
  final Animation<double> ambient;
  final bool enabled;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return SizedBox(
      height: 44,
      child: LayoutBuilder(builder: (context, box) {
        final n = _stages.length;
        final gap = (box.maxWidth - 36) / (n - 1);
        return Stack(
          clipBehavior: Clip.none,
          children: [
            // 轨道与注色
            Positioned.fill(
              child: AnimatedBuilder(
                animation: hold,
                builder: (_, _) => SpringValue(
                  value: step.toDouble(),
                  spring: NSpring.glide,
                  builder: (_, s, _) => CustomPaint(painter: _RailPainter(p, s, hold.value, gap, _stages[step].signal(p))),
                ),
              ),
            ),
            for (var i = 0; i < n; i++)
              Positioned(
                left: i * gap - 4,
                top: 0,
                width: 44,
                height: 44,
                child: Semantics(
                  button: true,
                  selected: i == step,
                  label: '${_stages[i].no} ${_stages[i].name}',
                  child: Pressable(
                    onTap: enabled ? () => onSelect(i) : null,
                    scale: .86,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        if (i == step)
                          Positioned.fill(
                            child: AnimatedBuilder(
                              animation: ambient,
                              builder: (_, _) => CustomPaint(painter: _OrbitPainter(p, _stages[i].signal(p), ambient.value)),
                            ),
                          ),
                        _RailNode(stage: _stages[i], state: i < step ? 1 : (i == step ? 2 : 0)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        );
      }),
    );
  }
}

class _RailNode extends StatelessWidget {
  const _RailNode({required this.stage, required this.state});
  final _Stage stage;
  final int state; // 0 未到 · 1 已过 · 2 当前

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final s = stage.signal(p);
    final on = state == 2;
    final d = NMotion.of(context, const Duration(milliseconds: 420));
    return SpringValue(
      value: on ? 1.0 : .84,
      spring: NSpring.wobble,
      builder: (_, v, child) => Transform.scale(scale: v, child: child),
      child: AnimatedContainer(
        duration: d,
        curve: NMotion.settle,
        width: 34,
        height: 34,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          shape: CircleBorder(
            side: BorderSide(
              color: on ? s.glow.withValues(alpha: p.isDark ? .75 : .6) : (state == 1 ? s.glow.withValues(alpha: .35) : p.glassEdge),
              width: on ? 1.2 : .8,
            ),
          ),
          color: on ? Color.alphaBlend(s.soft(p, 1.6), p.stageTop) : p.stageTop,
          shadows: on ? [BoxShadow(color: s.glow.withValues(alpha: p.isDark ? .45 : .22), blurRadius: 14)] : null,
        ),
        child: GlyphIcon(stage.glyph, size: 16, color: state == 0 ? p.ink3 : s.line),
      ),
    );
  }
}

/// 当前节点外的虚线轨道环：缓慢自转，两粒卫星点反向运行。
class _OrbitPainter extends CustomPainter {
  _OrbitPainter(this.p, this.s, this.t);
  final NeuralPalette p;
  final Signal s;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    const r = 21.0;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .9
      ..strokeCap = StrokeCap.round
      ..color = s.glow.withValues(alpha: p.isDark ? .55 : .45);
    const n = 18;
    for (var i = 0; i < n; i++) {
      final a = t * math.pi * 2 + i * math.pi * 2 / n;
      canvas.drawArc(Rect.fromCircle(center: c, radius: r), a, math.pi * 2 / n * .45, false, paint);
    }
    for (final k in [0.0, .5]) {
      final a = -t * math.pi * 4 + k * math.pi * 2;
      final pt = c + Offset(math.cos(a), math.sin(a)) * r;
      canvas.drawCircle(pt, 3, p.glowPaint(s.glow, 2.5, .8));
      canvas.drawCircle(pt, 1.5, Paint()..color = p.isDark ? const Color(0xFFFFFFFF) : s.line);
    }
  }

  @override
  bool shouldRepaint(_OrbitPainter o) => o.t != t || o.s != s || o.p != p;
}

class _RailPainter extends CustomPainter {
  _RailPainter(this.p, this.pos, this.hold, this.gap, this.s);
  final NeuralPalette p;
  final double pos, hold, gap;
  final Signal s;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    const x0 = 18.0;
    final x1 = x0 + gap * (_stages.length - 1);
    canvas.drawLine(Offset(x0, y), Offset(x1, y), Paint()
      ..color = p.gridStrong
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round);
    // 已完成段 + 当前段的驻留进度（像进度条在节点间「流」过去）。
    final head = x0 + gap * (pos + (pos < _stages.length - 1 ? hold * .999 : 0));
    if (head > x0) {
      canvas.drawLine(Offset(x0, y), Offset(head, y), p.glowPaint(s.glow, 3, .6)..strokeWidth = 2.5);
      canvas.drawLine(
        Offset(x0, y),
        Offset(head, y),
        Paint()
          ..strokeWidth = 1.8
          ..strokeCap = StrokeCap.round
          ..shader = ui.Gradient.linear(Offset(x0, y), Offset(head, y), [s.glow.withValues(alpha: .25), p.isDark ? s.glow : s.line]),
      );
    }
  }

  @override
  bool shouldRepaint(_RailPainter o) => o.pos != pos || o.hold != hold || o.p != p || o.s != s;
}

// MARK: - 空闲舞台

class _IdleStage extends StatelessWidget {
  const _IdleStage({required this.ambient, required this.onRun});
  final Animation<double> ambient;
  final VoidCallback onRun;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Stack(
      children: [
        Positioned.fill(
          child: AnimatedBuilder(
            animation: ambient,
            builder: (_, _) => CustomPaint(painter: _IdlePainter(p, ambient.value)),
          ),
        ),
        Center(
          child: Pressable(
            onTap: onRun,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
              decoration: ShapeDecoration(shape: StadiumBorder(side: BorderSide(color: p.neural.glow.withValues(alpha: .4))), color: p.glass),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                GlyphIcon(NG.play, size: 14, color: p.neural.line),
                const SizedBox(width: 8),
                Text('运行一次推理', style: AppText.subhead.copyWith(color: p.neural.line, fontWeight: FontWeight.w600)),
              ]),
            ),
          ),
        ),
      ],
    );
  }
}

class _IdlePainter extends CustomPainter {
  _IdlePainter(this.p, this.t);
  final NeuralPalette p;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    paintFadedGrid(canvas, size, p);
    final c = size.center(Offset.zero);
    for (var i = 0; i < 4; i++) {
      final ph = (t + i / 4) % 1;
      canvas.drawCircle(
        c,
        30 + ph * size.shortestSide * .55,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = p.neural.glow.withValues(alpha: (1 - ph) * (p.isDark ? .35 : .28)),
      );
    }
  }

  @override
  bool shouldRepaint(_IdlePainter o) => o.t != t || o.p != p;
}

// MARK: - 01 图谱嵌入：路网中点亮起点 + 记忆令牌连线 + 起点站的真实 d 维嵌入向量

class _EmbedPainter extends CustomPainter {
  _EmbedPainter(this.p, this.map, this.o, this.emb, this.t, this.clock);
  final NeuralPalette p;
  final MetroFullMapNetwork map;
  final PredictionObservation o;
  final Float32List? emb;
  final double t, clock;

  @override
  void paint(Canvas canvas, Size size) {
    paintFadedGrid(canvas, size, p);
    final barH = emb == null ? 0.0 : 44.0;
    final mapRect = Rect.fromLTWH(10, 10, size.width - 20, size.height - 20 - barH);
    final proj = MapProjection(map, mapRect);
    if (proj.valid) {
      // 路网：线路本色的极淡描边，随 t 由中心向外显影。
      for (final line in map.lines) {
        final path = proj.linePath(line);
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.1
            ..strokeJoin = StrokeJoin.round
            ..color = lineColorOf(line.hexColor).withValues(alpha: (p.isDark ? .30 : .32) * seg(t, 0, .45)),
        );
      }
      final origin = o.originName == null ? null : proj.stationPoint(o.originName!);
      // 记忆令牌：从起点逐条射出的连线（按记忆序错峰），节点大小 = 新近度。
      final seen = <String>{};
      for (var i = 0; i < o.memoryLabels.length; i++) {
        final name = o.memoryLabels[i];
        if (!seen.add(name)) continue;
        final pt = proj.stationPoint(name);
        if (pt == null) continue;
        final k = seg(t, .25 + i * .04, .6 + i * .04);
        if (k <= 0) continue;
        final age = i < o.memoryAgesDays.length ? o.memoryAgesDays[i] : 30.0;
        final fresh = (1 - (age / 30).clamp(0.0, 1.0));
        if (origin != null) {
          final end = Offset.lerp(origin, pt, k)!;
          final mid = Offset.lerp(origin, pt, .5)! + Offset(0, -18 - 14 * fresh);
          final path = Path()
            ..moveTo(origin.dx, origin.dy)
            ..quadraticBezierTo(mid.dx, mid.dy, end.dx, end.dy);
          canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = .9 + fresh
              ..color = p.memory.glow.withValues(alpha: (p.isDark ? .55 : .5) * k),
          );
        }
        if (k >= 1) {
          canvas.drawCircle(pt, 5 + fresh * 4, p.glowPaint(p.memory.glow, 4, .45));
          canvas.drawCircle(pt, 2 + fresh * 1.6, Paint()..color = p.isDark ? p.memory.glow : p.memory.line);
        }
      }
      if (origin != null) {
        final k = seg(t, .1, .4);
        final pulse = (clock * 2) % 1;
        canvas.drawCircle(origin, 6 + pulse * 22, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = p.neural.glow.withValues(alpha: (1 - pulse) * .6 * k));
        canvas.drawCircle(origin, 9, p.glowPaint(p.neural.glow, 7, .8 * k));
        canvas.drawCircle(origin, 4.2 * k, Paint()..color = p.isDark ? const Color(0xFFFFFFFF) : p.neural.line);
        canvas.drawCircle(origin, 4.2 * k, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..color = p.neural.glow);
        _label(canvas, o.originName!, origin + const Offset(8, -16), p.ink, k);
      }
    }

    // 嵌入向量条码：起点站在冻结基座中的 d 维向量，正值向上、负值向下。
    final e = emb;
    if (e != null && e.isNotEmpty) {
      final top = size.height - barH - 2;
      final base = top + barH / 2;
      canvas.drawLine(Offset(14, base), Offset(size.width - 14, base), Paint()
        ..color = p.gridStrong
        ..strokeWidth = .6);
      var maxAbs = 1e-6;
      for (final v in e) {
        maxAbs = math.max(maxAbs, v.abs());
      }
      final w = (size.width - 28) / e.length;
      for (var i = 0; i < e.length; i++) {
        final k = seg(t, .35 + .4 * i / e.length, .55 + .4 * i / e.length);
        final v = e[i] / maxAbs;
        final h = v * (barH / 2 - 5) * k;
        final x = 14 + i * w + w / 2;
        final s = v >= 0 ? p.neural : p.explore;
        canvas.drawLine(
          Offset(x, base),
          Offset(x, base - h),
          Paint()
            ..strokeWidth = math.max(1.2, w * .62)
            ..strokeCap = StrokeCap.round
            ..color = (p.isDark ? s.glow : s.line).withValues(alpha: .35 + .65 * v.abs()),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_EmbedPainter o2) => o2.t != t || o2.clock != clock || o2.o != o || o2.p != p;
}

void _label(Canvas canvas, String s, Offset at, Color color, [double alpha = 1, double size = 11, FontWeight w = FontWeight.w600]) {
  if (alpha <= 0) return;
  final tp = TextPainter(
    text: TextSpan(
      text: s,
      style: TextStyle(
        fontSize: size,
        fontWeight: w,
        color: color.withValues(alpha: alpha),
        fontFamily: AppFonts.fallback.first,
        fontFamilyFallback: AppFonts.fallback,
      ),
    ),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    ellipsis: '…',
  )..layout(maxWidth: 110);
  tp.paint(canvas, at);
}

void _num(Canvas canvas, String s, Offset at, Color color, {double size = 10, TextAlign align = TextAlign.left}) {
  final tp = TextPainter(
    text: TextSpan(text: s, style: AppText.num(size, weight: FontWeight.w700).copyWith(color: color)),
    textDirection: TextDirection.ltr,
  )..layout();
  final dx = switch (align) {
    TextAlign.right => at.dx - tp.width,
    TextAlign.center => at.dx - tp.width / 2,
    _ => at.dx,
  };
  tp.paint(canvas, Offset(dx, at.dy - tp.height / 2));
}

/// 路网坐标 → 画布投影（保持纵横比居中）。
class MapProjection {
  MapProjection(this.map, this.rect) {
    if (map.stations.isEmpty) return;
    var minX = double.infinity, maxX = -double.infinity, minY = double.infinity, maxY = -double.infinity;
    for (final s in map.stations) {
      minX = math.min(minX, s.x);
      maxX = math.max(maxX, s.x);
      minY = math.min(minY, s.y);
      maxY = math.max(maxY, s.y);
    }
    final sx = math.max(1.0, maxX - minX), sy = math.max(1.0, maxY - minY);
    _scale = math.min(rect.width / sx, rect.height / sy);
    _ox = rect.left + (rect.width - sx * _scale) / 2 - minX * _scale;
    _oy = rect.top + (rect.height - sy * _scale) / 2 - minY * _scale;
    valid = true;
  }

  final MetroFullMapNetwork map;
  final Rect rect;
  bool valid = false;
  double _scale = 1, _ox = 0, _oy = 0;

  Offset project(FullMapStation s) => Offset(_ox + s.x * _scale, _oy + s.y * _scale);

  Offset? stationPoint(String name) {
    final id = map.stationID(name);
    final s = id == null ? null : map.station(id);
    return s == null ? null : project(s);
  }

  Path linePath(FullMapLineInfo line) {
    final path = Path();
    var first = true;
    for (final sid in line.stationIDs) {
      final s = map.station(sid);
      if (s == null) continue;
      final pt = project(s);
      if (first) {
        path.moveTo(pt.dx, pt.dy);
        first = false;
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    return path;
  }
}

// MARK: - 02 后验与记忆：情景记忆相似度环 + 先验 → 后验哑铃图

class _RetrievalStage extends StatelessWidget {
  const _RetrievalStage({required this.observation, required this.t});
  final PredictionObservation observation;
  final double t;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final eps = observation.topEpisodes.take(4).toList();
    final maxSim = eps.fold<double>(1e-6, (m, e) => math.max(m, e.similarity));
    final cands = observation.candidates.take(4).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 88,
            child: eps.isEmpty
                ? Center(child: GlyphIcon(NG.memory, size: 28, color: p.ink3.withValues(alpha: .5)))
                : Row(
                    children: [
                      for (var i = 0; i < 4; i++)
                        Expanded(
                          child: i >= eps.length
                              ? const SizedBox()
                              : Opacity(
                                  opacity: seg(t, i * .08, .3 + i * .08),
                                  child: _EpisodeTile(hit: eps[i], norm: eps[i].similarity / maxSim, t: seg(t, i * .08, .7 + i * .08)),
                                ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(height: 8),
          Container(height: .6, color: p.gridStrong),
          const SizedBox(height: 6),
          Expanded(
            child: CustomPaint(painter: _DumbbellPainter(p, cands, t), size: Size.infinite),
          ),
        ],
      ),
    );
  }
}

class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile({required this.hit, required this.norm, required this.t});
  final EpisodicHit hit;
  final double norm, t;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final s = hit.directMatch ? p.memory : p.neutral;
    return Column(
      children: [
        SizedBox.square(
          dimension: 50,
          child: CustomPaint(
            painter: _MiniRingPainter(p, s, norm.clamp(0.0, 1.0) * t),
            child: Center(child: Text(hit.similarity.toStringAsFixed(hit.similarity >= 10 ? 0 : 1), style: din(13, p.ink))),
          ),
        ),
        const SizedBox(height: 4),
        Text(hit.stationName, style: AppText.caption.copyWith(color: p.ink, fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
        Text('${hit.ageDays.toStringAsFixed(1)}d', style: din(9.5, p.ink3)),
      ],
    );
  }
}

class _MiniRingPainter extends CustomPainter {
  _MiniRingPainter(this.p, this.s, this.v);
  final NeuralPalette p;
  final Signal s;
  final double v;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    final r = size.shortestSide / 2 - 3;
    canvas.drawCircle(c, r, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..color = p.gridStrong);
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * v, false, p.glowPaint(s.glow, 3, .55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3);
    canvas.drawArc(rect, -math.pi / 2, math.pi * 2 * v, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = p.isDark ? s.glow : s.line);
  }

  @override
  bool shouldRepaint(_MiniRingPainter o) => o.v != v || o.p != p;
}

class _DumbbellPainter extends CustomPainter {
  _DumbbellPainter(this.p, this.cands, this.t);
  final NeuralPalette p;
  final List<CandidateBreakdown> cands;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (cands.isEmpty) return;
    var maxV = 1e-6;
    for (final c in cands) {
      maxV = math.max(maxV, math.max(c.pPrior, c.pBayes));
    }
    const labelW = 74.0;
    final x0 = labelW, x1 = size.width - 38;
    final rowH = size.height / cands.length;
    // 纵向刻度
    for (var k = 0; k <= 4; k++) {
      final x = x0 + (x1 - x0) * k / 4;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), Paint()
        ..color = p.grid
        ..strokeWidth = .6);
    }
    for (var i = 0; i < cands.length; i++) {
      final c = cands[i];
      final y = rowH * (i + .5);
      final k = seg(t, .2 + i * .08, .75 + i * .08);
      _label(canvas, c.stationName, Offset(0, y - 8), p.ink, seg(t, i * .06, .3 + i * .06), 11.5);
      final xa = x0 + (x1 - x0) * (c.pPrior / maxV);
      final xbTarget = x0 + (x1 - x0) * (c.pBayes / maxV);
      final xb = ui.lerpDouble(xa, xbTarget, k)!;
      final lift = c.pBayes >= c.pPrior;
      final s = lift ? p.bayes : p.memory;
      canvas.drawLine(Offset(xa, y), Offset(xb, y), Paint()
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..shader = ui.Gradient.linear(Offset(xa, y), Offset(xb + .01, y), [p.neutral.glow.withValues(alpha: .25), s.glow.withValues(alpha: .8)]));
      canvas.drawCircle(Offset(xa, y), 3.6, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = p.neutral.line);
      canvas.drawCircle(Offset(xb, y), 7, p.glowPaint(s.glow, 4, .6 * k));
      canvas.drawCircle(Offset(xb, y), 4.2, Paint()..color = p.isDark ? s.glow : s.line);
      if (k > .6) _num(canvas, fmtPct(c.pBayes, 1), Offset(size.width, y), s.line, size: 10.5, align: TextAlign.right);
    }
  }

  @override
  bool shouldRepaint(_DumbbellPainter o) => o.t != t || o.cands != cands || o.p != p;
}

// MARK: - 03 动态路由：三通道分流，被选中的通道有彗星粒子流过

class _RoutePainter extends CustomPainter {
  _RoutePainter(this.p, this.o, this.t, this.clock);
  final NeuralPalette p;
  final PredictionObservation o;
  final double t, clock;

  @override
  void paint(Canvas canvas, Size size) {
    paintFadedGrid(canvas, size, p);
    final w = size.width, h = size.height;
    final inP = Offset(34, h * .46);
    final outP = Offset(w - 34, h * .46);
    final lanes = [
      (AmieComputePath.fastExit, p.bayes, h * .18, NG.bolt, fmtMicros(o.fastPathMicros)),
      (AmieComputePath.neuralDeep, p.neural, h * .46, NG.core, fmtMicros(o.neuralPathMicros)),
      (AmieComputePath.abstain, p.memory, h * .74, NG.pause, ''),
    ];
    final chosen = o.computePath == AmieComputePath.ruleFallback ? null : o.computePath;

    for (final (path, s, y, _, us) in lanes) {
      final on = path == chosen;
      final lane = Path()
        ..moveTo(inP.dx, inP.dy)
        ..cubicTo(w * .24, inP.dy, w * .22, y, w * .36, y)
        ..lineTo(w * .64, y)
        ..cubicTo(w * .78, y, w * .76, outP.dy, outP.dx, outP.dy);
      final metric = lane.computeMetrics().first;
      final drawn = metric.extractPath(0, metric.length * seg(t, .1, on ? .7 : .55));
      if (on) {
        canvas.drawPath(drawn, p.glowPaint(s.glow, 5, .7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4);
      }
      canvas.drawPath(
        drawn,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = on ? 2.2 : 1.2
          ..strokeCap = StrokeCap.round
          ..color = on ? (p.isDark ? s.glow : s.line) : p.gridStrong.withValues(alpha: p.isDark ? .22 : .2),
      );
      // 彗星粒子：只在被选中的通道上流动，速度与通道耗时无关（纯表现），间隔均匀。
      if (on && t >= .7) {
        for (var k = 0; k < 4; k++) {
          final ph = (clock * 2.2 + k / 4) % 1;
          final pos = metric.getTangentForOffset(metric.length * ph)!.position;
          final tail = metric.getTangentForOffset(math.max(0, metric.length * ph - 18))!.position;
          canvas.drawLine(tail, pos, Paint()
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round
            ..shader = ui.Gradient.linear(tail, pos, [s.glow.withValues(alpha: 0), s.glow]));
          canvas.drawCircle(pos, 2.2, Paint()..color = p.isDark ? const Color(0xFFFFFFFF) : s.line);
        }
      }
      // 通道标签
      final labelK = seg(t, .35, .75);
      final labelColor = on ? s.line : p.ink3;
      _num(canvas, path.code.replaceAll('_', ' '), Offset(w * .5, y - 11), labelColor.withValues(alpha: labelK), size: 10, align: TextAlign.center);
      if (us.isNotEmpty && (on || path != AmieComputePath.abstain)) {
        _num(canvas, us, Offset(w * .5, y + 11), (on ? p.ink : p.ink3).withValues(alpha: labelK), size: 11.5, align: TextAlign.center);
      }
    }
    // 端点
    for (final (pt, s) in [(inP, p.neural), (outP, chosen == null ? p.neutral : lanes.firstWhere((l) => l.$1 == chosen).$2)]) {
      canvas.drawCircle(pt, 12, p.glowPaint(s.glow, 8, .5));
      canvas.drawCircle(pt, 7, Paint()..color = p.stageTop);
      canvas.drawCircle(pt, 7, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = p.isDark ? s.glow : s.line);
      canvas.drawCircle(pt, 2.6, Paint()..color = p.isDark ? s.glow : s.line);
    }
    // 熵计：决定是否走快速通道的不确定度。
    final mY = h - 18.0;
    final entropy = o.posteriorEntropy;
    final frac = (entropy / math.log(415)).clamp(0.0, 1.0);
    canvas.drawLine(Offset(34, mY), Offset(w - 34, mY), Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..color = p.gridStrong);
    final ex = 34 + (w - 68) * frac * seg(t, .3, .9);
    canvas.drawLine(Offset(34, mY), Offset(ex, mY), Paint()
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..shader = ui.Gradient.linear(Offset(34, mY), Offset(w - 34, mY), [p.bayes.glow, p.neural.glow, p.memory.glow], const [0, .5, 1]));
    canvas.drawCircle(Offset(ex, mY), 4, Paint()..color = p.isDark ? const Color(0xFFFFFFFF) : p.ink);
    _num(canvas, 'H', Offset(20, mY), p.ink3, size: 10);
    // 快速通道的熵门槛 H ≤ 0.55（amie_fast_path.dart 中的真实常数）
    final tx = 34 + (w - 68) * (.55 / math.log(415));
    canvas.drawLine(Offset(tx, mY - 7), Offset(tx, mY + 7), Paint()
      ..strokeWidth = 1.4
      ..color = p.bayes.line);
    _num(canvas, '0.55', Offset(tx, mY - 13), p.bayes.line, size: 8.5, align: TextAlign.center);
    _num(canvas, 'n=${o.historyCount}${o.historyCount >= 6 ? ' ✓' : ' <6'}', Offset(w - 34, mY - 13), o.historyCount >= 6 ? p.bayes.line : p.ink3, size: 8.5, align: TextAlign.right);
  }

  @override
  bool shouldRepaint(_RoutePainter o2) => o2.t != t || o2.clock != clock || o2.o != o || o2.p != p;
}

// MARK: - 04 循环注意：查询 → 记忆令牌的多头光束，T 次循环之间平滑演化；右侧为逐头热力格

class _AttentionPainter extends CustomPainter {
  _AttentionPainter(this.p, this.o, this.t, this.clock);
  final NeuralPalette p;
  final PredictionObservation o;
  final double t, clock;

  @override
  void paint(Canvas canvas, Size size) {
    paintFadedGrid(canvas, size, p);
    final loops = o.attentions;
    final heads = loops.last.length;
    final m = math.min(8, loops.last.isEmpty ? 0 : loops.last.first.length);
    if (m == 0 || heads == 0) return;

    // 第 1 次循环 → 最后一次循环：随 t 插值，看得见注意力在「思考」中收敛。
    final evolve = loops.length > 1 ? seg(t, .35, .95) : 1.0;
    double att(int head, int tok) {
      final a = loops.first[head][tok];
      final b = loops.last[head][tok];
      return ui.lerpDouble(a, b, evolve)!;
    }

    final means = List.generate(m, (j) {
      var s = 0.0;
      for (var hh = 0; hh < heads; hh++) {
        s += att(hh, j);
      }
      return s / heads;
    });
    final maxMean = means.fold<double>(1e-6, math.max);

    final w = size.width, h = size.height;
    final q = Offset(36, h / 2);
    const cellW = 15.0;
    final gridW = heads * cellW;
    final tokX = w - gridW - 96;
    final rowH = (h - 24) / m;
    final headColors = [for (var k = 0; k < heads; k++) Color.lerp(p.neural.glow, p.explore.glow, heads == 1 ? 0 : k / (heads - 1))!];

    for (var j = 0; j < m; j++) {
      final y = 12 + rowH * (j + .5);
      final tok = Offset(tokX, y);
      final k = seg(t, .05 + j * .03, .4 + j * .03);
      final weight = means[j] / maxMean;
      // 每个头一条细光束，按头错开一点点，像光纤束。
      for (var hh = 0; hh < heads; hh++) {
        final aw = att(hh, j);
        final off = (hh - (heads - 1) / 2) * 1.6;
        final ctrl = Offset((q.dx + tok.dx) / 2, q.dy + (y - q.dy) * .15 + off * 4);
        final end = Offset.lerp(q, tok, k)!;
        final path = Path()
          ..moveTo(q.dx, q.dy + off)
          ..quadraticBezierTo(ctrl.dx, ctrl.dy, end.dx, end.dy + off * .4);
        final alpha = (.08 + .8 * (aw / maxMean).clamp(0.0, 1.0)) * k;
        canvas.drawPath(path, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = .6 + 2.2 * (aw / maxMean).clamp(0.0, 1.0)
          ..color = headColors[hh].withValues(alpha: alpha * (p.isDark ? 1 : .85))
          ..blendMode = p.glowBlend);
      }
      // 沿最强光束流动的能量点
      if (t > .5 && weight > .25) {
        final ph = (clock * 3 + j / m) % 1;
        final pos = _quad(q, Offset((q.dx + tok.dx) / 2, q.dy + (y - q.dy) * .15), tok, ph);
        canvas.drawCircle(pos, 1.6 + weight, Paint()..color = (p.isDark ? const Color(0xFFFFFFFF) : p.neural.line).withValues(alpha: weight));
      }
      // 令牌节点 + 站名
      canvas.drawCircle(tok, 4 + 5 * weight, p.glowPaint(p.explore.glow, 5, .6 * weight * k));
      canvas.drawCircle(tok, 3.2, Paint()..color = k >= 1 ? (p.isDark ? p.explore.glow : p.explore.line) : p.gridStrong);
      if (j < o.memoryLabels.length) _label(canvas, o.memoryLabels[j], Offset(tokX + 9, y - 8), weight > .6 ? p.ink : p.ink2, k, 11);
      // 逐头热力格
      for (var hh = 0; hh < heads; hh++) {
        final v = (att(hh, j) / maxMean).clamp(0.0, 1.0) * seg(t, .3 + hh * .05, .8);
        final r = RRect.fromRectAndRadius(Rect.fromLTWH(w - gridW - 10 + hh * cellW + 1, y - rowH / 2 + 1.5, cellW - 2, rowH - 3), const Radius.circular(3));
        canvas.drawRRect(r, Paint()..color = p.gridStrong.withValues(alpha: p.isDark ? .12 : .1));
        canvas.drawRRect(r, Paint()..color = headColors[hh].withValues(alpha: .1 + .85 * v));
      }
    }
    // 头编号
    for (var hh = 0; hh < heads; hh++) {
      _num(canvas, 'H${hh + 1}', Offset(w - gridW - 10 + hh * cellW + cellW / 2, 6), p.ink3, size: 8, align: TextAlign.center);
    }
    // 查询节点：起点 + 上一站构成的 query
    canvas.drawCircle(q, 14, p.glowPaint(p.neural.glow, 9, .8));
    canvas.drawCircle(q, 8, Paint()..color = p.stageTop);
    canvas.drawCircle(q, 8, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..color = p.isDark ? p.neural.glow : p.neural.line);
    _num(canvas, 'Q', q, p.isDark ? p.neural.glow : p.neural.line, size: 9, align: TextAlign.center);
    if (loops.length > 1) {
      final step = 1 + ((loops.length - 1) * evolve).round();
      _num(canvas, 'T$step/${loops.length}', Offset(q.dx, q.dy + 24), p.ink2, size: 10, align: TextAlign.center);
    }
  }

  Offset _quad(Offset a, Offset c, Offset b, double t) {
    final u = 1 - t;
    return a * (u * u) + c * (2 * u * t) + b * (t * t);
  }

  @override
  bool shouldRepaint(_AttentionPainter o2) => o2.t != t || o2.clock != clock || o2.o != o || o2.p != p;
}

class _BypassStage extends StatelessWidget {
  const _BypassStage({required this.observation, required this.t});
  final PredictionObservation observation;
  final double t;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    return Opacity(
      opacity: t.clamp(0.0, 1.0),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              alignment: Alignment.center,
              decoration: ShapeDecoration(shape: const CircleBorder(), color: p.bayes.soft(p, 1.4)),
              child: GlyphIcon(NG.bypass, size: 30, color: p.bayes.line),
            ),
            const SizedBox(height: 10),
            Text('快速通道 · 已跳过', style: AppText.subhead.copyWith(color: p.ink, fontWeight: FontWeight.w600)),
            const SizedBox(height: 2),
            Text(fmtMicros(observation.fastPathMicros), style: din(12, p.bayes.line)),
          ],
        ),
      ),
    );
  }
}

// MARK: - 05 双头门控：Repeat / Explore 天平 + 蝴蝶图 + 专家权重

class _GateStage extends StatelessWidget {
  const _GateStage({required this.observation, required this.t});
  final PredictionObservation observation;
  final double t;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final o = observation;
    final r = o.copyGate.clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              GlyphIcon(G.repeat, size: 13, color: p.bayes.line),
              const SizedBox(width: 4),
              Text(fmtPct(r * seg(t, 0, .6)), style: din(14, p.bayes.line)),
              const Spacer(),
              Text(fmtPct((1 - r) * seg(t, 0, .6)), style: din(14, p.explore.line)),
              const SizedBox(width: 4),
              GlyphIcon(G.sparkle, size: 13, color: p.explore.line),
            ],
          ),
          const SizedBox(height: 6),
          SizedBox(height: 14, child: CustomPaint(painter: _BalancePainter(p, ui.lerpDouble(.5, r, seg(t, 0, .7))!))),
          const SizedBox(height: 10),
          Expanded(child: CustomPaint(painter: _ButterflyPainter(p, o.candidates.take(5).toList(), t), size: Size.infinite)),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('BAYES', style: din(9, p.ink3, ls: .8)),
              const SizedBox(width: 6),
              Expanded(
                child: SizedBox(height: 6, child: CustomPaint(painter: _SplitPainter(p, o.bayesWeight / math.max(1e-6, o.bayesWeight + o.neuralWeight) * seg(t, .3, .9) + .5 * (1 - seg(t, .3, .9))))),
              ),
              const SizedBox(width: 6),
              Text('NEURAL', style: din(9, p.ink3, ls: .8)),
            ],
          ),
        ],
      ),
    );
  }
}

class _BalancePainter extends CustomPainter {
  _BalancePainter(this.p, this.r);
  final NeuralPalette p;
  final double r;

  @override
  void paint(Canvas canvas, Size size) {
    final y = size.height / 2;
    final x = size.width * r;
    final rr = Radius.circular(size.height / 2);
    final left = RRect.fromRectAndCorners(Rect.fromLTWH(0, y - 4, x - 2, 8), topLeft: rr, bottomLeft: rr);
    final right = RRect.fromRectAndCorners(Rect.fromLTWH(x + 2, y - 4, size.width - x - 2, 8), topRight: rr, bottomRight: rr);
    canvas.drawRRect(left, p.glowPaint(p.bayes.glow, 5, .4));
    canvas.drawRRect(right, p.glowPaint(p.explore.glow, 5, .4));
    canvas.drawRRect(left, Paint()
      ..shader = ui.Gradient.linear(Offset.zero, Offset(x, 0), [p.bayes.glow.withValues(alpha: .35), p.isDark ? p.bayes.glow : p.bayes.line]));
    canvas.drawRRect(right, Paint()
      ..shader = ui.Gradient.linear(Offset(x, 0), Offset(size.width, 0), [p.isDark ? p.explore.glow : p.explore.line, p.explore.glow.withValues(alpha: .35)]));
    // 枢轴
    canvas.drawCircle(Offset(x, y), 7, Paint()..color = p.stageTop);
    canvas.drawCircle(Offset(x, y), 7, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..color = p.ink);
  }

  @override
  bool shouldRepaint(_BalancePainter o) => o.r != r || o.p != p;
}

class _SplitPainter extends CustomPainter {
  _SplitPainter(this.p, this.a);
  final NeuralPalette p;
  final double a;

  @override
  void paint(Canvas canvas, Size size) {
    final x = size.width * a.clamp(0.0, 1.0);
    final rr = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndCorners(Rect.fromLTWH(0, 0, math.max(0, x - 1), size.height), topLeft: rr, bottomLeft: rr), Paint()..color = p.isDark ? p.bayes.glow : p.bayes.line);
    canvas.drawRRect(RRect.fromRectAndCorners(Rect.fromLTWH(x + 1, 0, math.max(0, size.width - x - 1), size.height), topRight: rr, bottomRight: rr), Paint()..color = p.isDark ? p.neural.glow : p.neural.line);
  }

  @override
  bool shouldRepaint(_SplitPainter o) => o.a != a || o.p != p;
}

class _ButterflyPainter extends CustomPainter {
  _ButterflyPainter(this.p, this.cands, this.t);
  final NeuralPalette p;
  final List<CandidateBreakdown> cands;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    if (cands.isEmpty) return;
    var maxV = 1e-6;
    for (final c in cands) {
      maxV = math.max(maxV, math.max(c.pPtr, c.pGlobal));
    }
    final cx = size.width / 2;
    const nameW = 84.0;
    final span = cx - nameW / 2 - 4;
    final rowH = size.height / cands.length;
    for (var i = 0; i < cands.length; i++) {
      final c = cands[i];
      final y = rowH * (i + .5);
      final k = seg(t, .15 + i * .07, .7 + i * .07);
      final bh = math.min(9.0, rowH * .42);
      final lw = span * (c.pPtr / maxV) * k;
      final rw = span * (c.pGlobal / maxV) * k;
      final rr = Radius.circular(bh / 2);
      canvas.drawRRect(
        RRect.fromRectAndCorners(Rect.fromLTWH(cx - nameW / 2 - 4 - lw, y - bh / 2, lw, bh), topLeft: rr, bottomLeft: rr),
        Paint()..color = (p.isDark ? p.bayes.glow : p.bayes.line).withValues(alpha: .3 + .7 * (c.pPtr / maxV)),
      );
      canvas.drawRRect(
        RRect.fromRectAndCorners(Rect.fromLTWH(cx + nameW / 2 + 4, y - bh / 2, rw, bh), topRight: rr, bottomRight: rr),
        Paint()..color = (p.isDark ? p.explore.glow : p.explore.line).withValues(alpha: .3 + .7 * (c.pGlobal / maxV)),
      );
      final tp = TextPainter(
        text: TextSpan(
          text: c.stationName,
          style: TextStyle(fontSize: 11, fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500, color: (i == 0 ? p.ink : p.ink2).withValues(alpha: seg(t, i * .05, .3 + i * .05)), fontFamily: AppFonts.fallback.first, fontFamilyFallback: AppFonts.fallback),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
        ellipsis: '…',
      )..layout(maxWidth: nameW);
      tp.paint(canvas, Offset(cx - tp.width / 2, y - tp.height / 2));
      if (c.isUnseen) {
        canvas.drawCircle(Offset(cx + tp.width / 2 + 4, y - 4), 2, Paint()..color = p.explore.line);
      }
    }
  }

  @override
  bool shouldRepaint(_ButterflyPainter o) => o.t != t || o.cands != cands || o.p != p;
}

// MARK: - 06 效用裁决：校准概率表盘（含弃权阈值刻度）+ 最终排名

class _VerdictStage extends StatelessWidget {
  const _VerdictStage({required this.observation, required this.t});
  final PredictionObservation observation;
  final double t;

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final o = observation;
    final u = o.utilityDecision;
    final topP = u?.calibratedTopProb ?? (o.candidates.isEmpty ? 0.0 : o.candidates.first.pFinal);
    final abstain = u?.abstained ?? false;
    final s = abstain ? p.memory : p.bayes;
    final cands = o.candidates.take(3).toList();
    final maxP = cands.isEmpty ? 1.0 : math.max(1e-6, cands.first.pFinal);
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        children: [
          RingGauge(
            value: topP * seg(t, 0, .8),
            signal: s,
            size: 132,
            stroke: 7,
            marker: u?.abstainThreshold,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedScale(
                  scale: t > .55 ? 1 : .4,
                  duration: NMotion.of(context, const Duration(milliseconds: 500)),
                  curve: Motion.springCurve(Motion.bouncy),
                  child: GlyphIcon(abstain ? NG.pause : G.check, size: 22, color: s.line),
                ),
                const SizedBox(height: 2),
                Text(fmtPct(topP * seg(t, 0, .8), 1), style: din(20, p.ink, ls: -.4)),
                Text(abstain ? '弃权' : '采纳', style: AppText.caption.copyWith(color: s.line, fontWeight: FontWeight.w700)),
              ],
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < cands.length; i++) ...[
                  Opacity(
                    opacity: seg(t, .25 + i * .1, .6 + i * .1),
                    child: Row(
                      children: [
                        Text('${i + 1}', style: din(12, i == 0 ? s.line : p.ink3)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            cands[i].stationName,
                            style: AppText.subhead.copyWith(color: i == 0 ? p.ink : p.ink2, fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        Text(fmtPct(cands[i].pFinal, 1), style: din(11.5, i == 0 ? p.ink : p.ink2)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 5),
                  SizedBox(
                    height: 4,
                    child: CustomPaint(painter: _BarPainter(p, i == 0 ? s : p.neutral, cands[i].pFinal / maxP * seg(t, .3 + i * .1, .85 + i * .05))),
                  ),
                  if (i < cands.length - 1) const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BarPainter extends CustomPainter {
  _BarPainter(this.p, this.s, this.v);
  final NeuralPalette p;
  final Signal s;
  final double v;

  @override
  void paint(Canvas canvas, Size size) {
    final rr = Radius.circular(size.height / 2);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, rr), Paint()..color = p.gridStrong.withValues(alpha: p.isDark ? .6 : .5));
    if (v <= 0) return;
    final r = RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, size.width * v.clamp(0.0, 1.0), size.height), rr);
    canvas.drawRRect(r, Paint()
      ..shader = ui.Gradient.linear(Offset.zero, Offset(size.width * v, 0), [s.glow.withValues(alpha: .45), p.isDark ? s.glow : s.line]));
  }

  @override
  bool shouldRepaint(_BarPainter o) => o.v != v || o.s != s || o.p != p;
}
