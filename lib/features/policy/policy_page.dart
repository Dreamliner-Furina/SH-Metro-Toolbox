// 2026 官方票价与次卡规则（内容沿用旧版，排版重做）。

import 'package:flutter/widgets.dart';

import '../../data/models/models.dart';
import '../../design/tokens.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';

class PolicyPage extends StatelessWidget {
  const PolicyPage({super.key});

  static const _fares = [
    ('0–4 km', '3'), ('4–8 km', '4'), ('8–12 km', '5'), ('12–16 km', '6'), ('16–23 km', '7'),
    ('23–30 km', '8'), ('30–40 km', '9'), ('40–50 km', '10'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget para(String t) => Padding(padding: const EdgeInsets.only(top: Gap.x2), child: Text(t, style: AppText.subhead.copyWith(color: c.label2, fontWeight: FontWeight.w400, height: 1.55)));
    Widget head(String t) => Text(t, style: AppText.headline.copyWith(color: c.label));
    return AppPage(
      title: '票价与规则',
      subtitle: '2026.12.01 起执行',
      showBack: true,
      children: [
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            head('分段里程票价'),
            const SizedBox(height: Gap.x2),
            for (final (k, v) in _fares)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Expanded(child: Text(k, style: AppText.num(15, weight: FontWeight.w400).copyWith(color: c.label2))),
                  Text('¥$v', style: AppText.num(17).copyWith(color: c.label)),
                ]),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(children: [
                Expanded(child: Text('50 km 以上', style: AppText.subhead.copyWith(color: c.label2, fontWeight: FontWeight.w400))),
                Text('每 15 km +¥1', style: AppText.num(15).copyWith(color: c.label)),
              ]),
            ),
            para('适用于全市常规轨道交通（1–18 号线及浦江线）；不含磁浮线、金山铁路、市域机场线及后续开通市域线。调价前旧规为 0–6 km 3 元、超 6 km 每 10 km 加 1 元。'),
          ]),
        ),
        const SectionLabel('电子计次票'),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final t in MetroPassTier.values)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(children: [
                  Container(width: 8, height: 8, decoration: BoxDecoration(color: Color(t.tint), shape: BoxShape.circle)),
                  const SizedBox(width: Gap.x2),
                  Expanded(child: Text(t.displayName, style: AppText.body.copyWith(color: c.label))),
                  Text('¥${t.price.toInt()}', style: AppText.num(17).copyWith(color: c.label)),
                  SizedBox(width: 96, child: Text('满用 ¥${t.fullUnitPrice.toStringAsFixed(2)}/次', textAlign: TextAlign.right, style: AppText.caption.copyWith(color: c.label2))),
                ]),
              ),
            para('购票后 7 个自然日内手动激活，激活当日及之后 30 个自然日内有效（可跨自然月灵活启卡）。'),
            para('适用范围内进出站扣 1 次；5 座虚拟换乘站（上海火车站、南京西路、虹桥2号航站楼、长清路、曹杨路）30 分钟内出站换乘仅扣 1 次。'),
            para('本人实名限持 1 份，用完可立即复购；有效期内未用完可退票，按已乘单程原价扣费后退差额（每自然年限退 3 次）。'),
          ]),
        ),
        const SectionLabel('满 90 元 9 折与公交换乘优惠'),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            head('自然月满 90 元 9 折（全渠道）'),
            para('同一支付渠道当月累计消费满 90 元后，超出 90 元部分自动享 9 折（取代原满 70 元 9 折）。'),
            const SizedBox(height: Gap.x4),
            head('120 分钟公交↔地铁换乘立减 1 元'),
            para('持同一张上海交通卡或同一账号随申码，120 分钟内公交转地铁或地铁转公交后一段立减 1 元；公交→地铁→公交可连减 2 次共 2 元。'),
            para('地铁计次票不与满 90 元 9 折及公交换乘 1 元优惠同享；高频公交接驳场景下常规刷卡往往更省钱。'),
            para('同步调整为一日票 24 元（24 小时）、三日票 60 元（72 小时）。'),
          ]),
        ),
        const SectionLabel('离线与隐私'),
        AppCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            para('全网 24 线轨交路网、在役车型数据库与 2026 票价次卡算法全部内置本地，地铁隧道内无信号也可秒算。'),
            para('支持导出「申通工具箱备份.json」，与旧版 iOS / macOS / Android 完全兼容。'),
          ]),
        ),
      ],
    );
  }
}
