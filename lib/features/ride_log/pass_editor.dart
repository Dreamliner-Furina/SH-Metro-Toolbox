// 登记 / 修改电子计次票抽屉。

import 'package:flutter/widgets.dart';

import '../../data/models/models.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';

Future<void> openPassEditor(BuildContext context, {int? initialRides}) =>
    openSheet<void>(context, (_) => _PassEditor(initialRides: initialRides));

class _PassEditor extends StatefulWidget {
  const _PassEditor({this.initialRides});
  final int? initialRides;
  @override
  State<_PassEditor> createState() => _PassEditorState();
}

class _PassEditorState extends State<_PassEditor> {
  late int _rides;
  late double _price;
  late DateTime _act;
  late int _days;
  bool _startFresh = false;
  late bool _resetPrePassLogs;

  @override
  void initState() {
    super.initState();
    final state = ToolboxScope.read(context).state;
    final p = state.purchasedPass;
    final preset = !p.isRegistered ? widget.initialRides : null;
    _rides = preset ?? p.totalRides;
    _price = preset != null ? PurchasedMetroPass.suggestedPrice(preset) : p.price;
    _act = p.isRegistered ? p.activationLocalDate : DateTime.now();
    _days = p.validDays;
    // 无卡期间已有里程碑记录时，默认新卡从 0 开始重新计次，后续新登记自动计入次卡。
    _resetPrePassLogs = !p.isRegistered && state.rideLogs.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.read(context);
    final registered = ctl.state.purchasedPass.isRegistered;
    final c = context.c;
    const tiers = [35, 45, 60, 90];
    return SheetBody(
      title: registered ? '修改电子计次票' : '登记电子计次票',
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(Gap.page, Gap.x2, Gap.page, Gap.x6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('次卡档位', style: AppText.subhead.copyWith(color: c.label2)),
            const SizedBox(height: Gap.x2),
            Segmented<int>(
              segments: [for (final t in tiers) (t, '$t 次')],
              value: tiers.contains(_rides) ? _rides : 45,
              onChanged: (v) => setState(() {
                _rides = v;
                _price = PurchasedMetroPass.suggestedPrice(v);
              }),
            ),
            const SizedBox(height: Gap.x4),
            Inset(
              child: Column(
                children: [
                  _Row(
                    label: '总次数',
                    value: '$_rides 次',
                    onStep: (d) => setState(() => _rides = (_rides + d).clamp(1, 300)),
                    canDec: _rides > 1,
                    canInc: _rides < 300,
                  ),
                  _Row(
                    label: '购买价格',
                    value: '¥${formatYuan(_price)}',
                    onStep: (d) => setState(() => _price = (_price + d * 5).clamp(0, 2000)),
                    canDec: _price > 0,
                    canInc: true,
                  ),
                  _Row(
                    label: '激活日期',
                    value: '${_act.year}.${_act.month.toString().padLeft(2, '0')}.${_act.day.toString().padLeft(2, '0')}',
                    onStep: (d) => setState(() => _act = DateTime(_act.year, _act.month, _act.day + d)),
                    canDec: true,
                    canInc: true,
                  ),
                  Padding(
                    padding: const EdgeInsets.only(bottom: Gap.x1),
                    child: Row(
                      children: [
                        for (final (i, item) in [
                          ('今天', DateTime.now()),
                          ('昨天', DateTime.now().subtract(const Duration(days: 1))),
                          ('本月1日', DateTime(DateTime.now().year, DateTime.now().month, 1)),
                          ('-7天', _act.subtract(const Duration(days: 7))),
                        ].indexed) ...[
                          if (i > 0) const SizedBox(width: 6),
                          Expanded(
                            child: Pressable(
                              onTap: () => setState(() => _act = DateTime(item.$2.year, item.$2.month, item.$2.day)),
                              child: Container(
                                height: 30,
                                alignment: Alignment.center,
                                decoration: ShapeDecoration(color: c.elev1, shape: squircle(10) as OutlinedBorder),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 4),
                                    child: Text(item.$1, style: AppText.caption.copyWith(color: c.label2)),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  _Row(
                    label: '有效天数',
                    value: '$_days 天',
                    onStep: (d) => setState(() => _days = (_days + d).clamp(1, 365)),
                    canDec: _days > 1,
                    canInc: _days < 365,
                  ),
                ],
              ),
            ),
            if (registered) ...[
              const SizedBox(height: Gap.x3),
              ToggleRow(
                title: '这是一张新卡',
                subtitle: '旧卡自动生成留存卡，并清空当前乘车记录',
                value: _startFresh,
                onChanged: (v) => setState(() => _startFresh = v),
              ),
            ] else if (ctl.state.rideLogs.isNotEmpty) ...[
              const SizedBox(height: Gap.x3),
              ToggleRow(
                title: '从新卡开始重新计次',
                subtitle: '清空无卡期间的 ${ctl.state.rideLogs.length} 笔记录（已点亮路网足迹保留），后续新乘车将同步计入此卡',
                value: _resetPrePassLogs,
                onChanged: (v) => setState(() => _resetPrePassLogs = v),
              ),
            ],
            const SizedBox(height: Gap.x4),
            MorphButton(
              label: registered ? '保存修改' : '登记次卡',
              glyph: G.check,
              successLabel: '已保存',
              onPressed: () async {
                ctl.updatePurchasedPass(
                  totalRides: _rides,
                  price: _price,
                  activationDateMillis: _act.millisecondsSinceEpoch,
                  validDays: _days,
                  resetRideLogs: registered ? _startFresh : _resetPrePassLogs,
                  archivePreviousFirst: registered && _startFresh,
                );
                await Future<void>.delayed(const Duration(milliseconds: 520));
                if (context.mounted) Navigator.of(context).pop();
                return true;
              },
            ),
            if (registered) ...[
              const SizedBox(height: Gap.x2),
              MorphButton(
                label: '清除当前次卡与乘车记录',
                tone: ButtonTone.danger,
                onPressed: () async {
                  if (!await confirmRemoval(
                        context,
                        '清除次卡及乘车记录',
                        message: '当前次卡与未归档的乘车日志将被清空，建议先在「次卡留存」保存纪念卡。',
                      ) ||
                      !context.mounted) {
                    return false;
                  }
                  ctl.resetPurchasedPass();
                  Navigator.of(context).pop();
                  return false;
                },
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.label, required this.value, required this.onStep, required this.canDec, required this.canInc});
  final String label;
  final String value;
  final ValueChanged<int> onStep;
  final bool canDec;
  final bool canInc;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Row(
      children: [
        Expanded(
          child: Text(label, style: AppText.body.copyWith(color: c.label2)),
        ),
        AnimatedSwitcher(
          duration: context.reduceMotion ? Duration.zero : Motion.fast,
          child: Text(
            value,
            key: ValueKey(value),
            style: AppText.num(17).copyWith(color: c.label),
          ),
        ),
        const SizedBox(width: Gap.x2),
        Stepper(onChanged: onStep, canDec: canDec, canInc: canInc),
      ],
    );
  }
}
