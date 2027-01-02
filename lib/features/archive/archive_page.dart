// 次卡到期留存卡：把一张用完的次卡做成纪念卡（到达站点、乘坐线路、回本结果），可二次编辑。

import 'package:flutter/widgets.dart';

import '../../data/models/models.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';
import '../ride_log/ride_log_page.dart';

class ArchivePage extends StatelessWidget {
  const ArchivePage({super.key});

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final d = ctl.state;
    final canArchive = d.purchasedPass.isRegistered || d.rideLogs.any((r) => r.cityId == 'SH');
    return AppPage(
      title: '留存卡',
      showBack: true,
      children: [
        if (canArchive) ...[
          MorphButton(
            label: '生成留存卡',
            glyph: G.archive,
            onPressed: () async {
              await openSheet<void>(context, (_) => const _ArchiveSheet());
              return false;
            },
          ),
          const SizedBox(height: Gap.x3),
        ],
        if (d.archivedPasses.isEmpty)
          const AppCard(
            child: Column(
              children: [
                SceneBanner('keepsake'),
                EmptyHint(glyph: G.archive, title: '还没有留存卡', message: '次卡到期或用完后，在这里生成一张纪念卡'),
              ],
            ),
          )
        else
          for (final p in d.archivedPasses)
            Padding(
              padding: const EdgeInsets.only(bottom: Gap.x3),
              child: _PassKeepsake(pass: p),
            ),
      ],
    );
  }
}

class _PassKeepsake extends StatelessWidget {
  const _PassKeepsake({required this.pass});
  final ArchivedMetroPass pass;
  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.read(context);
    final c = context.c;
    final fm = ctl.fullMap;
    final firstLineId = pass.riddenLineNames.isEmpty ? null : fm.lineID(pass.riddenLineNames.first);
    final accent = firstLineId != null ? Color(fm.line(firstLineId)!.colorArgb) : (pass.isBrokenEven ? c.success : c.accent);
    return AppCard(
      accentBar: accent,
      padding: const EdgeInsets.fromLTRB(LayoutToken.heroInset, Gap.x4, LayoutToken.heroInset, Gap.x4),
      onTap: () => pushPage(context, (_) => _KeepsakeDetail(id: pass.id)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(pass.title, style: AppText.station.copyWith(color: c.label)),
              ),
              Text(
                pass.periodText,
                style: AppText.num(12, weight: FontWeight.w400).copyWith(color: c.label2),
              ),
            ],
          ),
          const SizedBox(height: Gap.x3),
          Row(
            children: [
              Expanded(
                child: Metric(label: '使用', value: '${pass.usedRides}', unit: '/ ${pass.totalRides} 次'),
              ),
              const SizedBox(width: Gap.x2),
              Expanded(
                child: Metric(
                  label: pass.isBrokenEven ? '已回本，净省' : '未回本，差',
                  value: formatYuan(pass.netSavingsVsPass.abs()),
                  unit: '元',
                  color: pass.isBrokenEven ? c.success : c.warning,
                ),
              ),
            ],
          ),
          const TicketFold(),
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final n in pass.riddenLineNames)
                if (fm.lineID(n) case final int id)
                  LineBadge(label: fm.line(id)!.shortName, color: Color(fm.line(id)!.colorArgb), size: LineBadgeSize.small),
              Text('  到达 ${pass.visitedStationNames.length} 站', style: AppText.footnote.copyWith(color: c.label2)),
            ],
          ),
        ],
      ),
    );
  }
}

class _KeepsakeDetail extends StatelessWidget {
  const _KeepsakeDetail({required this.id});
  final String id;
  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final c = context.c;
    final p = ctl.state.archivedPasses.where((e) => e.id == id).firstOrNull;
    if (p == null) return const SizedBox.shrink();
    return AppPage(
      title: p.title,
      subtitle: p.periodText,
      showBack: true,
      children: [
        const SceneBanner('keepsake'),
        const SizedBox(height: Gap.x3),
        AppCard(
          child: Column(
            children: [
              KeyValue('次卡价格', '¥${formatYuan(p.price)}'),
              KeyValue('公交现金支出', '¥${formatYuan(p.passBusCashCost)}'),
              KeyValue('次卡总花费', '¥${formatYuan(p.passTotalWithBus)}', strong: true),
              KeyValue('同等常规刷卡', '¥${formatYuan(p.normalTotalWithBus)}'),
              KeyValue(
                p.isBrokenEven ? '净省' : '多花',
                '¥${formatYuan(p.netSavingsVsPass.abs())}',
                vColor: p.isBrokenEven ? c.success : c.warning,
                strong: true,
              ),
            ],
          ),
        ),
        if (p.note.isNotEmpty) ...[
          const SectionLabel('备注'),
          AppCard(
            child: Text(p.note, style: AppText.body.copyWith(color: c.label)),
          ),
        ],
        SectionLabel('到达站点 ${p.visitedStationNames.length} 站'),
        AppCard(
          child: Text(
            p.visitedStationNames.join('、'),
            style: AppText.subhead.copyWith(color: c.label, fontWeight: FontWeight.w400, height: 1.6),
          ),
        ),
        SectionLabel('乘车记录 ${p.rideLogs.length} 次'),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x1),
          child: Column(children: [for (final r in p.rideLogs) RideRow(ride: r, readOnly: true)]),
        ),
        const SizedBox(height: Gap.x4),
        MorphButton(
          label: '编辑标题与备注',
          tone: ButtonTone.secondary,
          glyph: G.edit,
          onPressed: () async {
            await openSheet<void>(context, (_) => _ArchiveSheet(editing: p));
            return false;
          },
        ),
        const SizedBox(height: Gap.x2),
        MorphButton(
          label: '删除这张留存卡',
          tone: ButtonTone.danger,
          onPressed: () async {
            if (!await confirmRemoval(context, '删除这张留存卡', message: '删除后将无法找回该次卡的纪念汇总与附带行程记录。') || !context.mounted) {
              return false;
            }
            ctl.deleteArchivedPass(p.id);
            Navigator.of(context).pop();
            context.toast('已删除留存卡', kind: ToastKind.info);
            return false;
          },
        ),
      ],
    );
  }
}

class _ArchiveSheet extends StatefulWidget {
  const _ArchiveSheet({this.editing});
  final ArchivedMetroPass? editing;
  @override
  State<_ArchiveSheet> createState() => _ArchiveSheetState();
}

class _ArchiveSheetState extends State<_ArchiveSheet> {
  late final _title = TextEditingController(text: widget.editing?.title ?? '');
  late final _note = TextEditingController(text: widget.editing?.note ?? '');
  bool _reset = true;

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.read(context);
    final c = context.c;
    final editing = widget.editing;
    return SheetBody(
      title: editing == null ? '生成留存卡' : '编辑留存卡',
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gap.page, Gap.x2, Gap.page, Gap.x6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('标题', style: AppText.subhead.copyWith(color: c.label2)),
            const SizedBox(height: Gap.x2),
            InputBox(controller: _title, hint: '留空则自动命名，如「2026年12月 · 45次卡」'),
            const SizedBox(height: Gap.x3),
            Text('备注', style: AppText.subhead.copyWith(color: c.label2)),
            const SizedBox(height: Gap.x2),
            InputBox(controller: _note, hint: '这张卡陪你走过了什么？', maxLines: 3),
            if (editing == null) ...[
              const SizedBox(height: Gap.x2),
              ToggleRow(title: '同时开始一张新卡', subtitle: '归档这张卡对应的上海行程，保留其他记录', value: _reset, onChanged: (v) => setState(() => _reset = v)),
            ],
            const SizedBox(height: Gap.x4),
            MorphButton(
              label: editing == null ? '生成留存卡' : '保存',
              glyph: G.check,
              successLabel: '已保存',
              onPressed: () async {
                if (editing == null) {
                  ctl.archiveCurrentPass(customTitle: _title.text, note: _note.text, resetForNewPass: _reset);
                } else {
                  ctl.updateArchivedPass(editing.id, _title.text, _note.text);
                }

                if (context.mounted) Navigator.of(context).pop();
                return true;
              },
            ),
          ],
        ),
      ),
    );
  }
}
