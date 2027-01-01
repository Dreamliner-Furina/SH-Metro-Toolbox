// 自动记录与复合定位设置页（支持全国 26 城离线定位 + 澎湃 OS 焦点通知 + 微信/支付宝乘车码 + iOS 快捷指令）：
// - Android：独立 `:capture` 纯原生进程监听系统 NFC / 钱包 / 焦点通知，不启动 Flutter 引擎、不锁后台；
// - iOS：原生 AppIntents + 快捷指令「交易」自动化（刷 Apple Pay 交通卡静默触发）+ shmetro://auto-log 深链；
// - 复合定位：GPS 精准定位 + IP 城市兜底 + 刷卡瞬间单次网络补站 + 可选后台被动/显著变化定位（防隧道失星）。

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../data/auto_record/transit_notification_parser.dart';
import '../../data/models/models.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../services/auto_record_bridge.dart';
import '../../services/composite_location_service.dart';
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
  NativeLocationStatus _locStatus = const NativeLocationStatus(foregroundGranted: false, backgroundGranted: false);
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
    final locStatus = await AutoRecordBridge.getLocationStatus();
    final diag = await AutoRecordBridge.readDiagnosticLog();
    if (!mounted) return;
    setState(() {
      _notifGranted = granted;
      _locStatus = locStatus;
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
    final cityName = ctl.cityAtlas.cityName(parsed.cityId);
    final desc = switch (parsed.kind) {
      ParsedTransitKind.metroEntry =>
        '[$cityName] 识别为「地铁进站/行程进行中」${parsed.originName == null ? '（已记录进站时刻）' : '（进站：${parsed.originName}）'}',
      ParsedTransitKind.busRide =>
        '[$cityName] 识别为「公交车刷卡 ¥${formatYuan(parsed.deductedAmount ?? 2)}」${sync.busTransferLinked > 0 ? ' · 已联动 120 分钟换乘优惠' : ' · 已缓存 120 分钟换乘窗口'}',
      ParsedTransitKind.metroExit => () {
        final pair = (parsed.originName != null && parsed.destName != null)
            ? '${parsed.originName} → ${parsed.destName}'
            : (parsed.destName ?? '待补站名');
        final action = sync.autoLogged.isNotEmpty
            ? '已全自动入账${parsed.cityId == 'SH' ? '并点亮路网' : '（跨城不扣上海次卡）'}'
            : (sync.addedPending > 0 ? '已加入首页待确认栏' : '3 分钟内重复行程已去重');
        return '[$cityName] 识别为「地铁出站 $pair」${parsed.deductedAmount != null ? '（实扣 ¥${formatYuan(parsed.deductedAmount!)}）' : ''} · $action';
      }(),
      ParsedTransitKind.locationPing => '[$cityName] 定位到达 ${parsed.originName ?? ''}',
      ParsedTransitKind.ignored => '未识别为轨交/公交事件（已安全忽略）',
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
    final liveLoc = ctl.liveLocation;
    final natFp = ctl.nationalFootprintSummary();
    final c = context.c;
    final dur = context.reduceMotion ? Duration.zero : Motion.slow;
    final isAndroid = AutoRecordBridge.isAndroid;
    final isIOS = AutoRecordBridge.isIOS;

    return AppPage(
      title: '自动记录与定位',
      subtitle: '全国 ${ctl.cityAtlas.cities.length} 城 · ${ctl.cityAtlas.totalStationCount} 站离线坐标 · 极低功耗',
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
                    decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(8) as OutlinedBorder),
                    child: Text('实验性引擎', style: AppText.caption.copyWith(color: c.accentText, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: Gap.x2),
                  Expanded(
                    child: Text(
                      isIOS ? 'iOS 快捷指令 + 显著位置变化' : '独立 :capture 轻量进程 · 不锁后台',
                      style: AppText.footnote.copyWith(color: c.label2),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Gap.x2),
              ToggleRow(
                title: '开启自动统计记录',
                subtitle: isIOS ? '配合 iPhone 快捷指令「交易」自动化静默入库' : '捕获手机 NFC / 焦点通知及微信支付宝乘车码，不唤醒界面引擎',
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
                    ? '捕获到完整起讫站时直接记账并点亮路网（进 App 弹带「撤销」提示）；跨城行程不误扣上海次卡；缺站名时自动降级进待确认栏。'
                    : '所有捕获行程先进入首页顶部「待确认栏」，点一下即可确认入账或微调站点。',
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
        const SectionLabel('GPS + IP 复合定位（防隧道失星）'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: liveLoc == null ? c.label3 : (liveLoc.precision == LocationPrecision.gps ? c.success : c.accent),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: Gap.x2),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          liveLoc?.shortLabel ?? '尚未定位 · 仅在需要时单次定位',
                          style: AppText.bodyStrong.copyWith(color: c.label),
                        ),
                        Text(
                          _locStatus.foregroundGranted
                              ? (_locStatus.backgroundGranted ? '已授权始终定位（支持隧道低频感知）' : '已授权使用期间定位（支持就近默认选站）')
                              : '未授权 GPS 时自动用轻量匿名 IP 识别所在城市',
                          style: AppText.caption.copyWith(color: c.label2),
                        ),
                      ],
                    ),
                  ),
                  PillButton(
                    label: ctl.isLocating ? '定位中…' : '立即定位',
                    onTap: ctl.isLocating
                        ? null
                        : () async {
                            final res = await ctl.refreshCompositeLocation(requestPermissionIfNeeded: true, allowIpFallback: true);
                            await _refreshNativeState();
                            if (!context.mounted) return;
                            context.toast(
                              res != null ? '已定位：${res.shortLabel}' : '暂未获取到位置，请检查定位权限',
                              kind: res != null ? ToastKind.success : ToastKind.info,
                            );
                          },
                  ),
                ],
              ),
              const SizedBox(height: Gap.x2),
              Container(height: 0.5, color: c.separator),
              ToggleRow(
                title: '刷卡瞬间自动单次定位补站',
                subtitle: '仅在进站「行程进行中」或微信/支付宝无站名扣款瞬间做 1 次 3 秒网络定位，几乎零耗电',
                value: prefs.autoLocationAssist,
                onChanged: (v) async {
                  if (v && !_locStatus.foregroundGranted) {
                    await AutoRecordBridge.requestForegroundLocation();
                    await _refreshNativeState();
                  }
                  ctl.setAutoLocationAssist(v);
                },
              ),
              Container(height: 0.5, color: c.separator),
              ToggleRow(
                title: '后台低频 / 被动定位感知（防隧道失星）',
                subtitle: isIOS
                    ? '采用 iOS 系统显著位置变化（零常驻耗电），隧道失星复星后生成「定位推测」待确认卡'
                    : '蹭系统 PASSIVE 定位 + 6 分钟/380m 低频网络点，隧道失星复星后仅生成待确认卡（需在系统设置开「始终允许」）',
                value: prefs.passiveLocationSensing,
                onChanged: (v) async {
                  ctl.setPassiveLocationSensing(v);
                  if (v && !_locStatus.backgroundGranted && context.mounted) {
                    context.toast('请在系统应用设置中将位置权限设为「始终允许」', kind: ToastKind.info);
                  }
                },
              ),
            ],
          ),
        ),
        SectionLabel(isIOS ? 'iPhone 快捷指令零后台配置' : 'Android 授权与澎湃 OS 指南'),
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
                      onTap: () async => AutoRecordBridge.openNotificationAccessSettings(),
                    ),
                  ],
                ),
                const SizedBox(height: Gap.x2),
                Text(
                  '原生监听运行在独立的 `:capture` 轻量进程，绝不唤醒 Flutter 引擎，不锁后台；对微信/支付宝仅放行含明确「乘车码/地铁/公交」词的支付凭证，绝不读取聊天与普通购物。',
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
                              '1. 原生兼容小米澎湃 OS 智能卡（com.miui.tsmclient）、小米钱包、NFC 与焦点通知（miui.focus.param），并兼容华为/OPPO/vivo/三星钱包、大都会与微信/支付宝乘车码。\n'
                              '2. 若「通知使用权」开关灰显（Android 13+ 受限设置）：点下方打开应用信息 → 右上角「⋮」→ 允许受限设置。\n'
                              '3. 如长时间休眠后被解绑：在应用信息中开启「允许自启动」并将省电策略设为「无限制」（不锁后台、平时 0% CPU）。',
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
                  '1. 打开「快捷指令」→「自动化」→「+」→「交易」，仅勾选你的交通卡并设为「立即运行」。\n'
                  '2. 新建空白自动化 → 可选先加「获取当前位置」→ 再搜索动作「记录轨交/公交行程」（原生 AppIntent），绑定交易金额、商户与经纬度。\n'
                  '3. 刷卡瞬间后台静默写入本地队列，零后台耗电；缺站名时自动按同票价推荐历史常用路线。',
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
        SectionLabel('全国 ${ctl.cityAtlas.cities.length} 城离线坐标支持'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                natFp.visitedCityIds.isEmpty
                    ? '已内置上海、贵阳、北京、广州、深圳、杭州等 ${ctl.cityAtlas.cities.length} 城共 ${ctl.cityAtlas.totalStationCount} 站离线 WGS-84 坐标，跨城刷交通联合卡同样自动识别。'
                    : '已点亮 ${natFp.visitedCityIds.length} 座城市 · 跨城记录 ${natFp.nonShanghaiRideCount} 笔（不扣上海次卡）',
                style: AppText.footnote.copyWith(color: c.label2, height: 1.45),
              ),
              const SizedBox(height: Gap.x2),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final city in ctl.cityAtlas.cities)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: ShapeDecoration(
                        color: natFp.visitedCityIds.contains(city.id) ? c.accentSoft : c.elev2,
                        shape: squircle(8) as OutlinedBorder,
                      ),
                      child: Text(
                        '${city.name} ${city.stations.length}站',
                        style: AppText.caption.copyWith(
                          color: natFp.visitedCityIds.contains(city.id) ? c.accentText : c.label2,
                          fontSize: 11,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SectionLabel('本地测试与诊断'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('一键模拟多渠道 / 多城市通知', style: AppText.subhead.copyWith(color: c.label2)),
              const SizedBox(height: Gap.x2),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  PillButton(label: '进站：行程进行中', onTap: () => _runSimulation('上海公共交通卡 · 行程进行中')),
                  PillButton(label: '公交车 ¥2', onTap: () => _runSimulation('上海公共交通卡 · 公交车 扣款 2.00元')),
                  PillButton(label: '沪：人民广场→世纪大道', onTap: () => _runSimulation('上海公共交通卡 · 人民广场-世纪大道 扣款 ¥3.00 余额 42.50元')),
                  PillButton(label: '筑：贵阳喷水池→林城西路', onTap: () => _runSimulation('贵阳轨道交通 · 喷水池-林城西路 扣款 ¥4.00')),
                  PillButton(label: '微信乘车码 ¥4', onTap: () => _runSimulation('微信支付凭证：上海地铁乘车码 付款4.00元')),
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
                              PillButton(
                                label: '立即同步队列',
                                glyph: G.sync,
                                onTap: () async {
                                  final res = await ctl.syncNativeAutoCaptures();
                                  await _refreshNativeState();
                                  if (!context.mounted) return;
                                  context.toast(
                                    res.hasVisibleChange ? '同步完成' : '队列为空，暂无新捕获记录',
                                    kind: res.hasVisibleChange ? ToastKind.success : ToastKind.info,
                                  );
                                },
                              ),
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
                              '还没有捕获到真实通知。开启「通知使用权」后，下次刷地铁/公交时这里会记录真实包名、定位与提取文本。',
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
                                      '${item.packageName} · ${_fmtTs(item.timestamp)}${item.lat != null ? ' · 含定位' : ''}',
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
