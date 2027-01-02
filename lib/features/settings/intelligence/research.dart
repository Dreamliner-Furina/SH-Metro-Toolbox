import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../design/tokens.dart';
import '../../../widgets/core.dart';
import 'neural_theme.dart';

class ResearchView extends StatefulWidget {
  const ResearchView({super.key});
  @override
  State<ResearchView> createState() => _ResearchState();
}

class _ResearchState extends State<ResearchView> {
  late final _report = rootBundle.loadString('assets/data/amie_research.json').then((v) => jsonDecode(v) as Map<String, dynamic>);
  String? inspect;
  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _report,
    builder: (context, snapshot) {
      final p = context.np;
      final report = snapshot.data;
      if (report == null) return Text(snapshot.hasError ? '实验记录不可用' : '读取实验记录…', style: AppText.caption.copyWith(color: p.ink2));
      final runs = (report['runs'] as List).cast<Map<String, dynamic>>();
      final current = inspect ?? report['selected'];
      final focus = runs.firstWhere((row) => row['name'] == current);
      Widget line(List<String> columns, {Color? color}) => SizedBox(
        height: 30,
        child: Row(
          children: [
            for (final (i, col) in columns.indexed)
              Expanded(
                flex: i == 0 ? 16 : 10,
                child: Text(
                  col,
                  textAlign: i == 0 ? TextAlign.start : TextAlign.end,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: din(12, color ?? p.ink, weight: i == 0 ? FontWeight.w700 : FontWeight.w500),
                ),
              ),
          ],
        ),
      );
      Widget title(String s) => Padding(
        padding: const EdgeInsets.only(top: 14, bottom: 5),
        child: Text(s, style: AppText.headline.copyWith(color: p.ink)),
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (report['context'] case final Map results) ...[
            title('集合记忆  /  合成用户 · Dart AOT'),
            Text('每组 120 人，逐笔先预测再学习。表中为规则保护前的概率指标，不能代表真实乘客。', style: AppText.caption.copyWith(color: p.ink2)),
            for (final (split, group) in [('audit', '常规留出'), ('shift3', '行为迁移'), ('perturb2', '站点置换')]) ...[
              line([group, '上版', '本版', '样本'], color: p.ink2),
              for (final (metric, label) in [('top1', 'Top‑1'), ('unseen5', '未见 Top‑5'), ('nll', 'NLL ↓'), ('ece', 'ECE‑5 ↓')])
                line([
                  label,
                  for (final model in ['transit', 'current'])
                    metric == 'top1' || metric == 'unseen5'
                        ? fmtPct(results[split][model][metric], 2)
                        : results[split][model][metric].toStringAsFixed(4),
                  results[split]['current'][metric == 'unseen5' ? 'unseenN' : 'n'].toString(),
                ]),
            ],
            title('联合训练  /  验证集 NLL'),
            Text('亮线为集合编码，灰线为独立端点、路径检索和变点检测。取各自最低验证损失的权重。', style: AppText.caption.copyWith(color: p.ink2)),
            SizedBox(
              height: 132,
              child: CustomPaint(
                painter: _TrainingPlot(p, [
                  for (final model in ['collective', 'unpooled', 'path', 'regime']) {'name': model, 'nll': report['curves'][model]},
                ], 'collective'),
              ),
            ),
          ],
          if (report['transit'] case final Map transit) ...[
            title('历史对照  /  Phase24 与 Transit'),
            for (final split in ['final', 'shift2', 'perturb']) ...[
              line([
                split == 'final'
                    ? '新用户'
                    : split == 'shift2'
                    ? '压力用户'
                    : '站名置换',
                'Phase24',
                'Transit',
                '样本',
              ], color: p.ink2),
              for (final (metric, label) in [('top1', 'Top‑1'), ('unseen5', '未见 Top‑5'), ('nll', 'NLL ↓'), ('ece', 'ECE‑5 ↓')])
                line([
                  label,
                  for (final model in ['phase', 'current'])
                    metric == 'top1' || metric == 'unseen5'
                        ? fmtPct(transit[split][model][metric], 2)
                        : transit[split][model][metric].toStringAsFixed(4),
                  transit[split]['current'][metric == 'unseen5' ? 'unseenN' : 'n'].toString(),
                ]),
            ],
            title('端点记忆  /  验证集 NLL'),
            Text('合成训练 1,160 人 · 验证 112 人 · 亮线为 48 维，灰线为 8 维', style: AppText.caption.copyWith(color: p.ink2)),
            SizedBox(
              height: 132,
              child: CustomPaint(
                painter: _TrainingPlot(p, [
                  for (final model in ['memory', 'small']) {'name': model, 'nll': report['training'][model]},
                ], 'memory'),
              ),
            ),
          ],
          title('历史训练  /  Phase 验证集 NLL'),
          line([current, 'H ${focus["hidden"]}', 'η ${focus["lr"]}', '${focus["loss"].toStringAsFixed(4)}'], color: p.explore.line),
          SizedBox(height: 132, child: CustomPaint(painter: _TrainingPlot(p, runs, current))),
          line(['架构竞争', 'NLL ↓', 'Top‑1', 'ECE ↓', 'KiB'], color: p.ink2),
          for (final r in runs)
            Pressable(
              onTap: () => setState(() => inspect = r['name']),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: r['name'] == current ? p.explore.soft(p) : null,
                  border: Border(bottom: BorderSide(width: .6, color: p.gridStrong)),
                ),
                child: line([
                  r['name'],
                  r['loss'].toStringAsFixed(3),
                  fmtPct(r['top1'], 1),
                  r['ece'].toStringAsFixed(3),
                  (r['bytes'] / 1024).toStringAsFixed(1),
                ], color: r['name'] == current ? p.explore.line : p.ink),
              ),
            ),
          const SizedBox(height: 10),
          Text('上代  ·  ${report["selected"]}      训练 480 人   /   验证 80 人', style: AppText.caption.copyWith(color: p.ink2)),
          for (final split in ['locked', 'fresh'])
            if (report[split] case final List pair) ...[
              title(split == 'locked' ? '锁定集  /  Dart AOT' : '新留出集  /  Dart AOT'),
              line(['合成 · ${pair[0]["n"]}', '0835f92', 'Phase24', 'Δ'], color: p.ink2),
              for (final (k, label) in [
                ('top1', 'Top‑1'),
                ('ui1', '重排 Top‑1'),
                ('unseen5', '未见 Top‑5'),
                ('few', '1–5 笔'),
                ('drift', '迁移人群'),
                ('nll', 'NLL ↓'),
                ('ece', 'ECE‑5 ↓'),
              ])
                Builder(
                  builder: (_) {
                    final lower = k == 'nll' || k == 'ece';
                    final delta = pair[1][k] - pair[0][k];
                    String fmt(double v) => lower ? v.toStringAsFixed(4) : fmtPct(v, 2);
                    return line([
                      label,
                      fmt(pair[0][k]),
                      fmt(pair[1][k]),
                      '${delta > 0 ? "+" : ""}${fmt(delta)}',
                    ], color: (delta < 0) == lower ? p.bayes.line : p.memory.line);
                  },
                ),
            ],
          title('演进记录'),
          for (final entry in report['milestones'] ?? [])
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(entry, style: AppText.footnote.copyWith(color: p.ink2)),
            ),
        ],
      );
    },
  );
}

class _TrainingPlot extends CustomPainter {
  _TrainingPlot(this.p, this.runs, this.current);
  final NeuralPalette p;
  final List<Map<String, dynamic>> runs;
  final String current;
  @override
  void paint(Canvas canvas, Size size) {
    final all = runs.expand((r) => (r['nll'] as List).cast<double>());
    final lo = all.reduce(math.min), hi = all.reduce(math.max);
    final pen = Paint()..style = PaintingStyle.stroke;
    void text(String s, double x, double y) {
      final tp = TextPainter(
        text: TextSpan(text: s, style: din(10, p.ink2)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x, y));
      tp.dispose();
    }

    final height = size.height - 28;
    for (var i = 0; i < 4; i++) {
      final y = height * i / 3;
      canvas.drawLine(
        Offset(40, y + 8),
        Offset(size.width, y + 8),
        pen
          ..color = p.gridStrong
          ..strokeWidth = .7,
      );
      text((hi - i * (hi - lo) / 3).toStringAsFixed(3), 0, y);
    }
    final epochs = runs.map((r) => (r['nll'] as List).length).reduce(math.max);
    for (var i = 0; i < epochs; i += epochs > 11 ? 5 : 2) {
      text(
        epochs > 11
            ? 'E${i + 1}'
            : i == 0
            ? 'PRE'
            : 'E$i',
        38 + i * (size.width - 58) / (epochs - 1),
        size.height - 14,
      );
    }
    for (final active in [false, true]) {
      for (final r in runs.where((r) => (r['name'] == current) == active)) {
        final values = (r['nll'] as List).cast<double>();
        final path = Path();
        for (final (i, v) in values.indexed) {
          final x = 41 + (i + epochs - values.length) * (size.width - 58) / (epochs - 1);
          final y = 8 + height * (hi - v) / (hi - lo);
          if (i == 0) {
            path.moveTo(x, y);
          } else {
            path.lineTo(x, y);
          }
          if (active) canvas.drawCircle(Offset(x, y), 2.5, Paint()..color = p.explore.line);
        }
        canvas.drawPath(
          path,
          pen
            ..strokeWidth = active ? 2 : 1
            ..color = active ? p.explore.line : p.neutral.line.withValues(alpha: .35),
        );
      }
    }
  }

  @override
  bool shouldRepaint(_TrainingPlot old) => p != old.p || current != old.current || runs != old.runs;
}
