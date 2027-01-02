import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../../../data/engine/amie_engine.dart';
import '../../../data/engine/neural_telemetry.dart';
import '../../../data/network/metro_network.dart';
import '../../../design/tokens.dart';
import '../../../widgets/core.dart';
import 'neural_theme.dart';

/// A snapshot is replayed without calling the ranker or updating its counters.
class InferenceTheatre extends StatefulWidget {
  const InferenceTheatre({
    super.key,
    required this.frames,
    required this.weights,
    required this.onProbe,
    required this.observation,
    required this.select,
    required this.names,
  });
  final List<PredictionObservation> frames;
  final PredictionObservation? observation;
  final AmieFoundationWeights? weights;
  final List<String> names;
  final VoidCallback onProbe;
  final ValueChanged<PredictionObservation> select;
  @override
  State<InferenceTheatre> createState() => _TheatreState();
}

class _TheatreState extends State<InferenceTheatre> {
  int replay = 0;
  int? slot;
  int? station;
  @override
  void didUpdateWidget(InferenceTheatre old) {
    super.didUpdateWidget(old);
    if (old.observation != widget.observation) {
      slot = null;
      station = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.np;
    final o = widget.observation;
    final w = widget.weights;
    final t = o?.trace;
    final deep = t?.neural != null;
    final order = t == null
        ? <int>[]
        : (List<int>.generate(t.probabilities.length, (i) => i)..sort((a, b) => t.probabilities[b].compareTo(t.probabilities[a])));
    final target = station ?? order.firstOrNull;
    final m = o?.memoryLabels.length ?? 0;
    final decision = o?.computePath.code ?? 'IDLE';
    final c = deep ? p.neural : p.bayes;
    final id = o == null ? null : widget.names.indexOf(o.originName ?? '');
    final embedding = w == null || !deep
        ? null
        : w.stationTable.sublist(
            (id == null || id < 0 ? w.nStations : id) * w.dModel,
            (id == null || id < 0 ? w.nStations : id) * w.dModel + w.dModel,
          );
    Widget rule() => Container(height: 1, color: p.gridStrong, margin: const EdgeInsets.symmetric(vertical: 12));
    Widget key(String left, String right, Color color) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Text(
              left,
              style: AppText.caption.copyWith(color: p.ink2, fontWeight: FontWeight.w600),
            ),
          ),
          Flexible(
            flex: 2,
            child: Text(right, textAlign: TextAlign.end, style: din(12, color, ls: .25)),
          ),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                o == null
                    ? '等待推理'
                    : o.isOriginTask
                    ? '出发站预测'
                    : '${o.originName}  →  ${o.candidates.firstOrNull?.stationName ?? "—"}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppText.headline.copyWith(color: p.ink, fontSize: 19),
              ),
            ),
            _Trigger('重新推理', widget.onProbe),
          ],
        ),
        Row(
          children: [
            Text(decision, style: din(12, c.line, ls: .7)),
            const Spacer(),
            if (o != null) Text('N = ${o.historyCount}    /    ${fmtMicros(o.latencyMicros)}', style: din(12, p.ink2)),
          ],
        ),
        if (o != null)
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                _Trigger('回放', () => setState(() => replay++)),
                for (final f in widget.frames)
                  _Trigger('${_clock(f.timestampMs)} · ${f.originName ?? "起点"}', () => widget.select(f), selected: f == o),
              ],
            ),
          ),
        if (t == null || o == null || w == null) ...[
          key('图谱嵌入', '—', p.ink2),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(o?.fallbackReason ?? '等待本机模型就绪', style: AppText.footnote.copyWith(color: p.ink2)),
          ),
        ] else ...[
          key(
            '图谱嵌入',
            deep ? '${w.nStations + 1} × ${w.dModel}   /   ID ${id == null || id < 0 ? w.nStations : id}' : 'BYPASS',
            p.neural.line,
          ),
          if (embedding != null) _Raster([embedding], height: 20, signed: true),
          const SizedBox(height: 8),
          RepaintBoundary(
            child: TweenAnimationBuilder<double>(
              key: ValueKey((o, replay)),
              tween: Tween(begin: 0, end: 1),
              duration: NMotion.of(context, const Duration(milliseconds: 1400)),
              builder: (_, v, _) => CustomPaint(size: const Size(double.infinity, 266), painter: _Graph(p, o, w, v)),
            ),
          ),
          key(
            '计算耗时 · µs',
            'B ${o.fastPathMicros}     ANP ${deep ? o.neuralPathMicros : "—"}     CTX ${o.isOriginTask ? "—" : t.contextMicros}',
            p.ink,
          ),
          rule(),
          key('多头交叉注意力', o.attentions.isEmpty ? 'BYPASS' : '${o.attentions.length} × ${w.nHeads} × $m', p.explore.line),
          if (o.attentions.isNotEmpty) ...[
            for (final (i, heads) in o.attentions.indexed)
              Row(
                children: [
                  SizedBox(width: 27, child: Text('T${i + 1}', style: din(12, p.ink2))),
                  Expanded(
                    child: _Raster(heads, height: 50, selected: slot, onSelect: (v) => setState(() => slot = v)),
                  ),
                ],
              ),
            key(
              slot == null ? '点按一列检索记忆' : '#${slot! + 1} · ${o.memoryLabels[slot!]}',
              slot == null ? 'NEW → OLD' : '${o.memoryAgesDays[slot!].toStringAsFixed(2)} d',
              p.ink,
            ),
            if (slot != null)
              for (final (i, heads) in o.attentions.indexed)
                key('T${i + 1}', heads.map((row) => row[slot!].toStringAsFixed(4)).join('    '), p.explore.line),
          ],
          if (t.z != null && m > 0) ...[
            rule(),
            key('潜状态 · z  /  q0  /  h1  /  h2', '${1 + t.states.length} × ${w.dModel}', p.neural.line),
            _Raster([t.z!, ...t.states], height: 58, signed: true),
          ],
          if (t.transit.isNotEmpty) ...[
            rule(),
            if (t.transit.length == 26) ...[
              key('集合编码', '45 → 12   /   Σ ÷ √N', p.memory.line),
              _Raster([t.transit.sublist(9, 21)], height: 24, signed: true),
              key('端点记忆', '45 + 12 → 48 → 1', p.memory.line),
              key('新站解码', '17 + 12 → 16 → 8', p.explore.line),
            ] else ...[
              key('端点记忆', '45 → 48 → 1', p.memory.line),
              key('新站解码', '17 → 16 → 8', p.explore.line),
            ],
            key('新站概率 · 融合前', fmtPct(t.transit.first, 2), p.explore.line),
            ClipRRect(
              borderRadius: BorderRadius.circular(3),
              child: SizedBox(
                height: 8,
                child: ColoredBox(
                  color: p.memory.line,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: FractionallySizedBox(
                      widthFactor: t.transit.first.clamp(0, 1),
                      child: ColoredBox(color: p.explore.line),
                    ),
                  ),
                ),
              ),
            ),
            key('检索系数', '6 node  /  line  /  Δ km', p.ink2),
            _Raster([t.transit.sublist(1, 9)], height: 24, signed: true),
            if (t.transit.length == 26) ...[
              rule(),
              key('条件融合', '集合模型权重  /  16 → 4', p.ink),
              for (final (i, label) in ['新站总量', '熟站排序', '新站排序', '均匀分量'].indexed)
                key(label, fmtPct(t.transit[21 + i], 2), i == 3 ? p.ink2 : p.memory.line),
              key('新站概率 · 最终', fmtPct(t.transit.last, 2), p.explore.line),
            ] else
              key('混合权重', 'Transit  75%     Phase  25%', p.ink),
          ],
          if (t.phase.isNotEmpty) ...[
            rule(),
            key('周期后验', 'BASE     /     2 – 7 d', p.memory.line),
            Row(
              children: [
                for (final (j, a) in t.phase.indexed)
                  Expanded(
                    child: Column(
                      children: [
                        const SizedBox(height: 9),
                        Text(fmtPct(a, 1), style: din(11, p.ink)),
                        SizedBox(
                          height: 38,
                          child: Align(
                            alignment: Alignment.bottomCenter,
                            child: FractionallySizedBox(
                              heightFactor: a.clamp(0, 1),
                              widthFactor: .76,
                              child: ColoredBox(color: j == 0 ? p.neutral.line : p.memory.line),
                            ),
                          ),
                        ),
                        Text(j == 0 ? '常态' : '${j + 1}d', style: AppText.caption.copyWith(color: p.ink2)),
                      ],
                    ),
                  ),
              ],
            ),
          ],
          rule(),
          key('全站分布 · 按站点 ID', '1 × ${w.nStations}    /    √p', p.bayes.line),
          _Raster([t.probabilities], height: 28, onSelect: (v) => setState(() => station = v), selected: target),
          for (final i in order.take(5))
            Pressable(
              onTap: () => setState(() => station = i),
              child: SizedBox(
                height: 44,
                child: Row(
                  children: [
                    SizedBox(
                      width: 92,
                      child: Text(
                        widget.names[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppText.footnote.copyWith(color: i == target ? p.bayes.line : p.ink),
                      ),
                    ),
                    Expanded(child: _Meter(t.probabilities[i], p.bayes.line)),
                    SizedBox(
                      width: 62,
                      child: Text(fmtPct(t.probabilities[i], 2), textAlign: TextAlign.end, style: din(13, p.ink)),
                    ),
                  ],
                ),
              ),
            ),
          if (target != null) ...[
            rule(),
            key(widget.names[target], 'ID $target', p.bayes.line),
            for (final (name, values, color) in [
              ('先验', t.prior, p.neutral.line),
              ('后验', t.bayes, p.bayes.line),
              ('Flashback', t.episodic, p.memory.line),
              ('Fast', t.fast, p.bayes.line),
              ('Repeat', t.repeat, p.explore.line),
              ('Explore', t.explore, p.explore.line),
              ('ANP', t.neural, p.neural.line),
              ('融合', t.raw, p.ink2),
              if (t.components.length == 2) ...[
                ('Phase24', t.components[0], p.memory.line),
                ('Transit', t.components[1], p.explore.line),
              ],
              ('最终概率', t.probabilities, p.ink),
            ])
              if (values != null)
                SizedBox(
                  height: 24,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 80,
                        child: Text(name, style: AppText.caption.copyWith(color: p.ink2)),
                      ),
                      Expanded(child: _Meter(values[target], color)),
                      SizedBox(
                        width: 68,
                        child: Text(values[target].toStringAsFixed(6), textAlign: TextAlign.end, style: din(12, color)),
                      ),
                    ],
                  ),
                ),
          ],
          rule(),
          key('后验熵 · 冷却', '${o.posteriorEntropy.toStringAsFixed(3)} nat     /     ${t.cooldown}', p.ink),
          if (o.utilityDecision case final u?) ...[
            key('模型峰值 · 门槛', '${fmtPct(u.calibratedTopProb, 2)}    /    ${fmtPct(u.abstainThreshold)}', p.neural.line),
            key('E[U] · 选站策略', '${u.expectedUtility.toStringAsFixed(3)}    /    $decision', c.line),
          ],
          if (o.fallbackReason != null) Text(o.fallbackReason!, style: AppText.caption.copyWith(color: p.memory.line)),
        ],
      ],
    );
  }

  String _clock(int ms) => DateTime.fromMillisecondsSinceEpoch(ms).toIso8601String().substring(11, 23);
}

class _Trigger extends StatelessWidget {
  const _Trigger(this.text, this.tap, {this.selected = true});
  final String text;
  final VoidCallback tap;
  final bool selected;
  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    child: Pressable(
      onTap: tap,
      child: Container(
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        constraints: const BoxConstraints(minHeight: 40),
        child: Text(
          text,
          style: AppText.footnote.copyWith(color: selected ? context.np.neural.line : context.np.ink2, fontWeight: FontWeight.w600),
        ),
      ),
    ),
  );
}

class _Meter extends StatelessWidget {
  const _Meter(this.v, this.color);
  final double v;
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(
    height: 6,
    child: ColoredBox(
      color: context.np.gridStrong,
      child: Align(
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: v.clamp(0, 1),
          heightFactor: 1,
          child: ColoredBox(color: color),
        ),
      ),
    ),
  );
}

class _Raster extends StatelessWidget {
  const _Raster(this.rows, {required this.height, this.signed = false, this.selected, this.onSelect});
  final List<List<double>> rows;
  final double height;
  final bool signed;
  final int? selected;
  final ValueChanged<int>? onSelect;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, box) {
      void pick(Offset at) => onSelect?.call((at.dx / box.maxWidth * rows.first.length).floor().clamp(0, rows.first.length - 1));
      return GestureDetector(
        onTapDown: onSelect == null ? null : (d) => pick(d.localPosition),
        onHorizontalDragUpdate: onSelect == null ? null : (d) => pick(d.localPosition),
        child: CustomPaint(size: Size(box.maxWidth, height), painter: _Heat(context.np, rows, signed, selected)),
      );
    },
  );
}

class _Heat extends CustomPainter {
  _Heat(this.p, this.rows, this.signed, this.selected);
  final NeuralPalette p;
  final List<List<double>> rows;
  final bool signed;
  final int? selected;
  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width / rows.first.length;
    final h = (size.height - 6) / rows.length;
    final peak = rows.expand((v) => v).fold<double>(1e-12, (a, b) => math.max(a, b.abs()));
    final brush = Paint();
    for (final (i, row) in rows.indexed) {
      for (final (j, v) in row.indexed) {
        final k = signed ? v.abs() / peak : math.sqrt(v.abs());
        final c = signed ? (v < 0 ? p.memory.line : p.neural.line) : p.explore.line;
        canvas.drawRect(Rect.fromLTWH(j * w, 3 + i * h, w > 4 ? w - 1 : w, h - 1), brush..color = Color.lerp(p.well, c, k)!);
      }
    }
    if (selected != null) {
      canvas.drawRect(
        Rect.fromLTWH(selected! * w, 2, w, size.height - 5),
        brush
          ..style = PaintingStyle.stroke
          ..color = p.ink
          ..strokeWidth = 1.5,
      );
    }
  }

  @override
  bool shouldRepaint(_Heat old) => rows != old.rows || selected != old.selected || p != old.p;
}

class _Graph extends CustomPainter {
  _Graph(this.p, this.o, this.w, this.progress);
  final NeuralPalette p;
  final PredictionObservation o;
  final AmieFoundationWeights w;
  final double progress;
  @override
  void paint(Canvas canvas, Size size) {
    final t = o.trace!;
    final deep = t.neural != null;
    final memory = o.memoryLabels.length;
    final left = p.bayes.line, right = p.neural.line, gate = p.explore.line;
    final width = size.width;
    final half = (width - 16) / 2;
    final l = half / 2, r = width - l;
    final brush = Paint();
    void link(double x, double y, double u, double v, Color c, bool active) {
      final path = Path()
        ..moveTo(x, y)
        ..cubicTo(x, (y + v) / 2, u, (y + v) / 2, u, v);
      canvas.drawPath(
        path,
        brush
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3
          ..color = active ? c : p.gridStrong,
      );
      if (active && progress < 1) {
        final metric = path.computeMetrics().first;
        final pos = metric.getTangentForOffset(metric.length * ((progress * 255 - y) / (v - y)).clamp(0, 1))?.position;
        if (pos != null && progress * 255 >= y && progress * 255 <= v) {
          canvas.drawCircle(
            pos,
            3,
            brush
              ..style = PaintingStyle.fill
              ..color = c,
          );
        }
      }
    }

    void box(double x, double y, String label, String spec, Color color, bool active) {
      final c = active ? color : p.ink3;
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(center: Offset(x, y), width: half, height: 33),
        const Radius.circular(6),
      );
      canvas.drawRRect(
        rect,
        brush
          ..style = PaintingStyle.fill
          ..color = Color.alphaBlend(c.withValues(alpha: active ? .09 : .02), p.stageTop),
      );
      canvas.drawRRect(
        rect,
        brush
          ..style = PaintingStyle.stroke
          ..strokeWidth = .8
          ..color = c.withValues(alpha: active ? .5 : .18),
      );
      void draw(String text, double dy, TextStyle style) {
        final tp = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: half - 6);
        tp.paint(canvas, Offset(x - tp.width / 2, dy - tp.height / 2));
        tp.dispose();
      }

      draw(label, y - 6, AppText.caption.copyWith(color: c, fontSize: 11, fontWeight: FontWeight.w700));
      draw(spec, y + 7, din(10.5, active ? p.ink2 : p.ink3));
    }

    link(l, 19, l, 64, left, true);
    link(r, 19, r, 64, right, deep);
    link(l, 64, r, 109, gate, deep);
    link(r, 64, r, 109, right, deep);
    link(l, 64, l, 154, left, true);
    link(r, 109, r, 154, right, deep);
    link(l, 154, l, 199, left, o.bayesWeight > 0);
    link(r, 154, l, 199, gate, deep);
    link(l, 199, r, 239, gate, true);
    link(r, 199, r, 239, p.memory.line, t.phase.isNotEmpty);
    if (t.transit.isNotEmpty) {
      link(l, 239, r, 239, p.memory.line, true);
      box(
        l,
        239,
        t.transit.length == 26 ? '集合记忆与路网' : '端点记忆与路网',
        'NEW  ${fmtPct(t.transit.length == 26 ? t.transit.last : t.transit.first, 1)}',
        p.memory.line,
        true,
      );
    }
    box(l, 19, '先验 → 条件后验', 'OD   /   time   /   Markov', left, true);
    box(r, 19, '记忆 → DeepSets', deep ? '$memory × 18    →    z [${w.dModel}]' : 'BYPASS', right, deep && memory > 0);
    box(l, 64, 'Flashback · 路由', 'H ${o.posteriorEntropy.toStringAsFixed(3)}   /   N ${o.historyCount}', left, true);
    box(r, 64, '查询 · 编码', 'Q [20]   →   [${w.dModel}]', right, deep);
    box(
      r,
      109,
      deep && memory == 0 ? '仅 FFN' : '循环注意力 · FFN',
      '${w.nLoops} × ${w.nHeads} × ${w.headDim}    FF ${w.ffDim}',
      right,
      deep,
    );
    box(l, 154, 'Fast · 415', 'w = ${o.bayesWeight.toStringAsFixed(3)}', left, o.bayesWeight > 0);
    box(r, 154, 'Repeat  /  Explore', deep ? 'g = ${o.copyGate.toStringAsFixed(3)}' : 'BYPASS', right, deep);
    box(l, 199, '专家融合', '${fmtPct(o.bayesWeight)}   /   ${fmtPct(o.neuralWeight)}', gate, true);
    box(r, 199, '周期推断', t.phase.isEmpty ? '—' : '1 + ${t.phase.length - 1} phases', p.memory.line, t.phase.isNotEmpty);
    box(
      r,
      239,
      o.isOriginTask
          ? '效用裁决'
          : t.transit.isEmpty
          ? '残差校准 · 效用'
          : '校准 → 融合 → 效用',
      o.isOriginTask ? '415' : '20 → ${w.residual?.hidden ?? "—"} → 1    × 415',
      gate,
      true,
    );
  }

  @override
  bool shouldRepaint(_Graph old) => old.o != o || old.progress != progress || old.p != p || old.w != w;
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
