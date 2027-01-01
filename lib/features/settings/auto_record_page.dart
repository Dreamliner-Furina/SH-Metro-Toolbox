// 实验性功能：零后台耗电自动记账设置页。
// - Android：独立 `:capture` 纯原生进程监听系统 NFC / 钱包 / 焦点通知，不启动 Flutter 引擎、不锁后台；
// - iOS：原生 AppIntents + 快捷指令「交易」自动化（刷 Apple Pay 交通卡静默触发）+ shmetro://auto-log 深链；
// - 支持「全自动记账 / 半自动确认」自由切换、120 分钟公交双向换乘联动、本地解析测试与诊断日志。

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../data/auto_record/transit_notification_parser.dart';
import '../../data/models/models.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../services/auto_record_bridge.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';

class AutoRecordPage extends StatefulWidget {
  const AutoRecordPage({super.key});
  @override
  State<AutoRecordPage> createState() => _AutoRecordPageState();
}

class _AutoRecordPageState extends State<AutoRecordPage> with WidgetsBindingObserver {
  bool _notifGranted = false;
  bool _guideOpen = false;
  bool _diagOpen = false;
  List<AutoCaptureRawEvent> _diagLog = const [];
  final _simController = TextEditingController();
  String? _simResult;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshNativeState();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _simController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshNativeState();
    }
  }

  Future<void> _refreshNativeState() async {
    final granted = await AutoRecordBridge.isNotificationAccessGranted();
    final diag = await AutoRecordBridge.readDiagnosticLog();
    if (!mounted) return;
    setState(() {
      _notifGranted = granted;
      _diagLog = diag;
    });
  }

  void _runSimulation(String rawText) {
    final text = rawText.trim();
    if (text.isEmpty) return;
    final ctl = ToolboxScope.read(context);
    final ev = AutoCaptureRawEvent(
      timestamp: DateTime.now().millisecondsSinceEpoch,
      packageName: 'local.simulator',
      text: text,
    );
    final parsed = ctl.transitParser.parse(ev);
    final sync = ctl.ingestAutoCaptureEvents([ev]);
    final desc = switch (parsed.kind) {
      ParsedTransitKind.metroEntry =>
        '识别为「地铁进站/行程进行中」${parsed.originName == null ? '（已记录进站时刻）' : '（进站：${parsed.originName}）'}',
      ParsedTransitKind.busRide =>
        '识别为「公交车刷卡 ¥${formatYuan(parsed.deductedAmount ?? 2)}」${sync.busTransferLinked > 0 ? ' · 已联动 120 分钟换乘优惠' : ' · 已缓存 120 分钟换乘窗口'}',
      ParsedTransitKind.metroExit => () {
        final pair = (parsed.originName != null && parsed.destName != null)
            ? '${parsed.originName} → ${parsed.destName}'
            : (parsed.destName ?? '待补站名');
        final action = sync.autoLogged.isNotEmpty
            ? '已全自动入账并点亮路网'
            : (sync.addedPending > 0 ? '已加入首页待确认栏' : '3 分钟内重复行程已去重');
        return '识别为「地铁出站 $pair」${parsed.deductedAmount != null ? '（实扣 ¥${formatYuan(parsed.deductedAmount!)}）' : ''} · $action';
      }(),
      ParsedTransitKind.ignored => '未识别为上海轨交/公交事件（已安全忽略）',
    };
    setState(() => _simResult = desc);
    if (sync.autoLogged.isNotEmpty) {
      final r = sync.autoLogged.first;
      context.toast(
        '已自动记账 ${r.originName} → ${r.destName}',
        action: ToastAction(label: '撤销', onTap: () => ctl.deleteRideRecord(r.id)),
      );
    } else if (sync.addedPending > 0) {
      context.toast('已放入首页待确认栏', kind: ToastKind.info);
    } else if (sync.busTransferLinked > 0) {
      context.toast('已自动关联 120 分钟公交换乘 −¥1');
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final prefs = ctl.state.preferences;
    final c = context.c;
    final dur = context.reduceMotion ? Duration.zero : Motion.slow;
    final isAndroid = AutoRecordBridge.isAndroid;
    final isIOS = AutoRecordBridge.isIOS;

    return AppPage(
      title: '自动记录',
      subtitle: '实验性功能 · 100% 本地离线解析，零后台定位、零云端上传',
      showBack: true,
      children: [
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: ShapeDecoration(color: c.warning.withValues(alpha: 0.16), shape: squircle(8) as OutlinedBorder),
                    child: Text('实验性 Beta', style: AppText.caption.copyWith(color: c.warning, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: Gap.x2),
                  Expanded(
                    child: Text(
                      isIOS ? 'iOS 快捷指令静默触发' : '独立 :capture 超轻进程监听',
                      style: AppText.footnote.copyWith(color: c.label2),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Gap.x2),
              ToggleRow(
                title: '开启自动统计记录',
                subtitle: isIOS ? '配合 iPhone 快捷指令「交易」自动化静默入库' : '捕获手机 NFC / 钱包通知，不锁后台、不唤醒界面引擎',
                value: prefs.autoRecordEnabled,
                onChanged: ctl.setAutoRecordEnabled,
              ),
              Container(height: 0.5, color: c.separator),
              const SizedBox(height: Gap.x3),
              Text('记账方式', style: AppText.subhead.copyWith(color: c.label2)),
              const SizedBox(height: Gap.x2),
              Segmented<AutoRecordMode>(
                segments: const [(AutoRecordMode.auto, '全自动记账'), (AutoRecordMode.semiAuto, '半自动确认')],
                value: prefs.autoRecordMode,
                onChanged: ctl.setAutoRecordMode,
              ),
              const SizedBox(height: Gap.x2),
              Text(
                prefs.autoRecordMode == AutoRecordMode.auto
                    ? '捕获到完整起讫站时直接记账、扣次卡并点亮全路网（进 App 弹带「撤销」提示）；缺站名时自动降级进待确认栏。'
                    : '所有捕获行程先进入首页顶部「待确认栏」，由你点一下确认后再入账，适合想把关每笔记录的场景。',
                style: AppText.footnote.copyWith(color: c.label2, height: 1.45),
              ),
              const SizedBox(height: Gap.x2),
              Container(height: 0.5, color: c.separator),
              ToggleRow(
                title: '自动联动公交换乘优惠（−¥1）',
                subtitle: '捕获「公交车 1/2 元」通知后，自动关联前后 120 分钟内的地铁行程',
                value: prefs.autoRecordBusTransfer,
                onChanged: ctl.setAutoRecordBusTransfer,
              ),
            ],
          ),
        ),
        SectionLabel(isIOS ? 'iPhone 零后台配置指南' : 'Android 授权与澎湃 OS 指南'),
        if (isAndroid || !isIOS)
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(color: _notifGranted ? c.success : c.warning, shape: BoxShape.circle),
                    ),
                    const SizedBox(width: Gap.x2),
                    Expanded(
                      child: Text(
                        _notifGranted ? '系统通知使用权已开启' : '尚未开启「通知使用权」',
                        style: AppText.bodyStrong.copyWith(color: c.label),
                      ),
                    ),
                    PillButton(
                      label: _notifGranted ? '去检查' : '去开启',
                      tone: _notifGranted ? ButtonTone.secondary : ButtonTone.primary,
                      onTap: () async {
                        await AutoRecordBridge.openNotificationAccessSettings();
                      },
                    ),
                  ],
                ),
                const SizedBox(height: Gap.x2),
                Text(
                  '原生监听运行在独立的 `:capture` 轻量进程，仅在收到钱包 / NFC / 焦点通知时毫秒级写入本地文件，平时 0% CPU，无需在多任务中锁后台。',
                  style: AppText.footnote.copyWith(color: c.label2, height: 1.45),
                ),
                const SizedBox(height: Gap.x2),
                Container(height: 0.5, color: c.separator),
                Semantics(
                  expanded: _guideOpen,
                  button: true,
                  child: Pressable(
                    onTap: () => setState(() => _guideOpen = !_guideOpen),
                    scale: 0.99,
                    child: SizedBox(
                      height: 48,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text('小米澎湃 OS / Android 13+ 防失效说明', style: AppText.subhead.copyWith(color: c.label)),
                          ),
                          AnimatedRotation(
                            turns: _guideOpen ? 0.5 : 0.0,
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
                  child: !_guideOpen
                      ? const SizedBox(width: double.infinity)
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              '1. 兼容小米澎湃 OS 智能卡（com.miui.tsmclient）、小米钱包、原生 NFC 及焦点通知（miui.focus.param），同时兼容华为/OPPO/vivo/三星钱包与大都会。\n'
                              '2. 若系统「通知使用权」开关呈灰色（Android 13+ 侧载受限设置）：点下方按钮打开应用信息 → 右上角「⋮」→ 允许受限设置后再开启。\n'
                              '3. 若澎湃 OS 长时间休眠后解绑监听：在应用信息中开启「允许自启动」并将省电策略设为「无限制」即可（不锁后台、同样不耗电）。',
                              style: AppText.footnote.copyWith(color: c.label2, height: 1.55),
                            ),
                            const SizedBox(height: Gap.x3),
                            MorphButton(
                              label: '打开本应用系统信息',
                              tone: ButtonTone.secondary,
                              onPressed: () async {
                                await AutoRecordBridge.openAppBatterySettings();
                                return false;
                              },
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        if (isIOS)
          AppCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('iPhone 刷 Apple Pay 交通卡无感触发（iOS 17+）', style: AppText.bodyStrong.copyWith(color: c.label)),
                const SizedBox(height: Gap.x2),
                Text(
                  '1. 打开系统「快捷指令」→ 底部「自动化」→ 右上角「+」→ 选择「交易」。\n'
                  '2. 仅勾选你的「上海交通卡 / 交通联合卡」，选择「立即运行」。\n'
                  '3. 新建空白自动化 → 搜索动作「记录上海轨交/公交行程」（申通工具箱原生 AppIntent），将「金额」绑定为「交易 → 金额」，「原文」绑定为「交易 → 商户名称」。\n'
                  '4. 刷卡时 iOS 会后台静默写入本地队列，完全不打开 App、零后台耗电；若 Apple Pay 未返回站名，打开 App 时会自动按同票价推荐你的常用路线一键入账。',
                  style: AppText.footnote.copyWith(color: c.label2, height: 1.55),
                ),
                const SizedBox(height: Gap.x3),
                MorphButton(
                  label: '复制 URL Scheme 模板',
                  glyph: G.copy,
                  tone: ButtonTone.secondary,
                  successLabel: '已复制',
                  onPressed: () async {
                    await Clipboard.setData(
                      const ClipboardData(text: 'shmetro://auto-log?origin=人民广场&dest=世纪大道&amount=4'),
                    );
                    if (context.mounted) context.toast('已复制 shmetro://auto-log 模板');
                    return true;
                  },
                ),
              ],
            ),
          ),
        const SectionLabel('测试与诊断'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('一键模拟澎湃 OS 通知', style: AppText.subhead.copyWith(color: c.label2)),
              const SizedBox(height: Gap.x2),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  PillButton(label: '进站：行程进行中', onTap: () => _runSimulation('上海公共交通卡 · 行程进行中')),
                  PillButton(label: '公交车 ¥2', onTap: () => _runSimulation('上海公共交通卡 · 公交车 扣款 2.00元')),
                  PillButton(label: '出站：人民广场→世纪大道', onTap: () => _runSimulation('上海公共交通卡 · 人民广场-世纪大道 扣款 ¥3.00 余额 42.50元')),
                ],
              ),
              const SizedBox(height: Gap.x3),
              InputBox(controller: _simController, hint: '或粘贴手机真实弹出的通知正文测试解析'),
              const SizedBox(height: Gap.x2),
              MorphButton(
                label: '解析并测试入账',
                tone: ButtonTone.secondary,
                onPressed: () {
                  _runSimulation(_simController.text);
                  return false;
                },
              ),
              if (_simResult != null) ...[
                const SizedBox(height: Gap.x2),
                Container(
                  padding: const EdgeInsets.all(Gap.x3),
                  decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(12) as OutlinedBorder),
                  child: Text(_simResult!, style: AppText.footnote.copyWith(color: c.accentText, height: 1.45)),
                ),
              ],
              const SizedBox(height: Gap.x3),
              Container(height: 0.5, color: c.separator),
              Semantics(
                expanded: _diagOpen,
                button: true,
                child: Pressable(
                  onTap: () async {
                    setState(() => _diagOpen = !_diagOpen);
                    if (_diagOpen) await _refreshNativeState();
                  },
                  scale: 0.99,
                  child: SizedBox(
                    height: 48,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('最近捕获日志（仅本机 · ${_diagLog.length} 条）', style: AppText.subhead.copyWith(color: c.label)),
                        ),
                        AnimatedRotation(
                          turns: _diagOpen ? 0.5 : 0.0,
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
                child: !_diagOpen
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              PillButton(label: '立即同步队列', glyph: G.sync, onTap: () async {
                                final res = await ctl.syncNativeAutoCaptures();
                                await _refreshNativeState();
                                if (!context.mounted) return;
                                context.toast(
                                  res.hasVisibleChange ? '同步完成' : '队列为空，暂无新捕获记录',
                                  kind: res.hasVisibleChange ? ToastKind.success : ToastKind.info,
                                );
                              }),
                              const SizedBox(width: Gap.x2),
                              if (_diagLog.isNotEmpty)
                                PillButton(
                                  label: '清空日志',
                                  tone: ButtonTone.danger,
                                  onTap: () async {
                                    await AutoRecordBridge.clearDiagnosticLog();
                                    await _refreshNativeState();
                                  },
                                ),
                            ],
                          ),
                          const SizedBox(height: Gap.x2),
                          if (_diagLog.isEmpty)
                            Text(
                              '还没有捕获到真实通知。开启「通知使用权」后，下次刷地铁/公交时这里会记录真实包名与提取文本，便于验证适配。',
                              style: AppText.footnote.copyWith(color: c.label2, height: 1.45),
                            )
                          else
                            for (final item in _diagLog.take(8))
                              Container(
                                margin: const EdgeInsets.only(bottom: Gap.x2),
                                padding: const EdgeInsets.all(Gap.x2 + 2),
                                decoration: ShapeDecoration(color: c.elev2, shape: squircle(10) as OutlinedBorder),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${item.packageName} · ${_fmtTs(item.timestamp)}',
                                      style: AppText.caption.copyWith(color: c.label2),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(item.text, style: AppText.footnote.copyWith(color: c.label, height: 1.4)),
                                  ],
                                ),
                              ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _fmtTs(int ms) {
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    String two(int v) => v.toString().padLeft(2, '0');
    return '${two(dt.month)}.${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }
}
