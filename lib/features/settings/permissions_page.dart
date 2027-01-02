// 统一权限管理中心：一站式查看与授权定位、通知监听、电池白名单、自动记录与离线 AI 状态。
// 所有权限均遵循“最小按需授权、100% 本机离线处理、绝不上传云端”原则。

import 'package:flutter/widgets.dart';

import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../services/auto_record_bridge.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';
import 'auto_record_page.dart';
import 'intelligence/intelligence_page.dart';
import 'prism_settings.dart';
import 'settings_page.dart' show BackupPage;

class PermissionsPage extends StatefulWidget {
  const PermissionsPage({super.key});

  @override
  State<PermissionsPage> createState() => _PermissionsPageState();
}

class _PermissionsPageState extends State<PermissionsPage> with WidgetsBindingObserver {
  bool _notifGranted = false;
  NativeLocationStatus _locStatus = const NativeLocationStatus(foregroundGranted: false, backgroundGranted: false);
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    if (_refreshing) return;
    setState(() => _refreshing = true);
    final notif = await AutoRecordBridge.isNotificationAccessGranted();
    final loc = await AutoRecordBridge.getLocationStatus();
    if (!mounted) return;
    setState(() {
      _notifGranted = notif;
      _locStatus = loc;
      _refreshing = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final prefs = ctl.state.preferences;
    final c = context.c;
    final isAndroid = AutoRecordBridge.isAndroid;
    final isIOS = AutoRecordBridge.isIOS;
    final aiOn = prefs.personalized && prefs.neuralRanking;

    final grantedCount = (_locStatus.foregroundGranted ? 1 : 0) +
        (_locStatus.backgroundGranted ? 1 : 0) +
        (isAndroid && _notifGranted ? 1 : 0);
    final totalSysPerms = isAndroid ? 3 : 2;

    return AppPage(
      title: '权限管理',
      subtitle: '所有权限均为可选 · 100% 本机离线处理',
      showBack: true,
      children: [
        SettingsSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('系统权限总览', style: AppText.headline.copyWith(color: c.label)),
                        const SizedBox(height: 2),
                        Text(
                          '已开启 $grantedCount / $totalSysPerms 项系统授权 · 端侧 AI ${aiOn ? '运行中' : '已关闭'}',
                          style: AppText.footnote.copyWith(color: c.label2),
                        ),
                      ],
                    ),
                  ),
                  PillButton(
                    label: _refreshing ? '刷新中…' : '刷新状态',
                    glyph: G.sync,
                    onTap: _refreshing ? null : _refresh,
                  ),
                ],
              ),
              const SizedBox(height: Gap.x3),
              ProgressTrack(value: totalSysPerms == 0 ? 1 : grantedCount / totalSysPerms, color: c.success),
              const SizedBox(height: Gap.x2),
              Text(
                '端侧 AI 模型（AMIE-Apex）无需任何系统权限且默认直接开启；自动记录与定位属于可选增强功能，由您随时按需自行开关。',
                style: AppText.footnote.copyWith(color: c.label2, height: 1.45),
              ),
            ],
          ),
        ),
        const SectionLabel('核心能力（无需系统权限）'),
        SettingsSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PermHeader(
                title: '端侧离线 AI 模型（AMIE-Apex）',
                badge: aiOn ? '默认已开启' : '已关闭',
                badgeColor: aiOn ? c.success : c.label3,
                description: '纯本机 Dart AOT 推理，结合时间、法定调休与路网拓扑预测目的地。不联网、不上传任何行程。',
              ),
              const SizedBox(height: Gap.x2),
              Row(
                children: [
                  PillButton(
                    label: aiOn ? '查看 AI 观测台' : '立即开启',
                    glyph: G.sparkle,
                    tone: aiOn ? ButtonTone.secondary : ButtonTone.primary,
                    onTap: () {
                      if (!aiOn) {
                        ctl.setRecommendations(personalized: true, neural: true);
                        context.toast('已开启端侧 AI 模型（AMIE-Apex）');
                      } else {
                        pushPage(context, (_) => const IntelligencePage());
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: Gap.x3),
              Container(height: 0.5, color: c.separator),
              const SizedBox(height: Gap.x3),
              _PermHeader(
                title: '本机备份与脱敏数据集导出',
                badge: '按需授权',
                badgeColor: c.accentText,
                description: '通过系统文件选择器临时读写您指定的 JSON 文件，不申请常驻相册或全部存储权限。',
              ),
              const SizedBox(height: Gap.x2),
              Row(
                children: [
                  PillButton(
                    label: '备份与导出数据',
                    glyph: G.export,
                    onTap: () => pushPage(context, (_) => const BackupPage()),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SectionLabel('定位权限（附近车站与隧道补站）'),
        SettingsSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _PermHeader(
                title: '使用期间定位（前台）',
                badge: _locStatus.foregroundGranted ? '已授权' : '未授权',
                badgeColor: _locStatus.foregroundGranted ? c.success : c.warning,
                description: '打开首页时自动匹配 1.2 km 内最近的地铁站，并在自动记录缺站名时单次补全站名。',
              ),
              const SizedBox(height: Gap.x2),
              Row(
                children: [
                  PillButton(
                    label: _locStatus.foregroundGranted ? '重新定位测试' : '去授权定位',
                    glyph: G.map,
                    tone: _locStatus.foregroundGranted ? ButtonTone.secondary : ButtonTone.primary,
                    onTap: () async {
                      if (!_locStatus.foregroundGranted) {
                        final ok = await AutoRecordBridge.requestForegroundLocation();
                        await _refresh();
                        if (!context.mounted) return;
                        context.toast(ok ? '已获得前台定位权限' : '未获得定位授权，可在系统设置中开启', kind: ok ? ToastKind.success : ToastKind.info);
                      } else {
                        final res = await ctl.refreshCompositeLocation(requestPermissionIfNeeded: false);
                        if (!context.mounted) return;
                        context.toast(res != null ? '当前匹配：${res.shortLabel}' : '暂未获取到位置', kind: res != null ? ToastKind.success : ToastKind.info);
                      }
                    },
                  ),
                ],
              ),
              const SizedBox(height: Gap.x3),
              Container(height: 0.5, color: c.separator),
              const SizedBox(height: Gap.x3),
              _PermHeader(
                title: isIOS ? '始终允许定位（显著变化）' : '后台低频定位（防隧道失星）',
                badge: _locStatus.backgroundGranted ? '已授权' : '未授权',
                badgeColor: _locStatus.backgroundGranted ? c.success : c.label3,
                description: '仅在开启「自动记录」且需防地下隧道失星时才建议授权，平时完全不开启也不影响正常使用。',
              ),
              const SizedBox(height: Gap.x2),
              Row(
                children: [
                  PillButton(
                    label: _locStatus.backgroundGranted ? '去系统检查' : '打开系统设置',
                    onTap: () async {
                      await AutoRecordBridge.openAppBatterySettings();
                    },
                  ),
                  const SizedBox(width: Gap.x2),
                  PillButton(
                    label: prefs.passiveLocationSensing ? '关闭后台感知' : '开启后台感知',
                    tone: ButtonTone.secondary,
                    onTap: () {
                      final next = !prefs.passiveLocationSensing;
                      ctl.setPassiveLocationSensing(next);
                      context.toast(next ? '已开启后台低频感知（需系统设为始终允许）' : '已关闭后台低频感知', kind: ToastKind.info);
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        SectionLabel(isIOS ? '自动记录权限（iOS 快捷指令）' : '自动记录权限（通知与后台保活）'),
        SettingsSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ToggleRow(
                title: '自动记录行程总开关',
                subtitle: prefs.autoRecordEnabled ? '已开启 · ${prefs.autoRecordMode.title}模式' : '默认关闭，需手动开启',
                value: prefs.autoRecordEnabled,
                onChanged: (v) {
                  ctl.setAutoRecordEnabled(v);
                  if (v && isAndroid && !_notifGranted && context.mounted) {
                    context.toast('请继续在下方开启「系统通知使用权」以接收刷码出站事件', kind: ToastKind.info);
                  }
                },
              ),
              Container(height: 0.5, color: c.separator),
              const SizedBox(height: Gap.x3),
              if (isAndroid || !isIOS) ...[
                _PermHeader(
                  title: '系统通知使用权',
                  badge: _notifGranted ? '已开启' : '未开启',
                  badgeColor: _notifGranted ? c.success : c.warning,
                  description: '由独立 :capture 轻量进程在本地解析 NFC / 钱包 / 乘车码出站通知，不读取聊天或无关通知，不启动主界面。',
                ),
                const SizedBox(height: Gap.x2),
                Wrap(
                  spacing: Gap.x2,
                  runSpacing: Gap.x2,
                  children: [
                    PillButton(
                      label: _notifGranted ? '检查通知权限' : '去开启通知使用权',
                      tone: _notifGranted ? ButtonTone.secondary : ButtonTone.primary,
                      onTap: () async => AutoRecordBridge.openNotificationAccessSettings(),
                    ),
                    PillButton(
                      label: '电池优化 / 应用设置',
                      onTap: () async => AutoRecordBridge.openAppBatterySettings(),
                    ),
                    PillButton(
                      label: '自动记录详细配置 ›',
                      onTap: () => pushPage(context, (_) => const AutoRecordPage()),
                    ),
                  ],
                ),
              ] else ...[
                _PermHeader(
                  title: '快捷指令交易自动化',
                  badge: prefs.autoRecordEnabled ? '待快捷指令触发' : '未开启',
                  badgeColor: prefs.autoRecordEnabled ? c.accentText : c.label3,
                  description: '在 iPhone「快捷指令」中绑定 Apple Pay 交通卡刷卡触发，通过本机 AppIntents / shmetro:// 静默入账。',
                ),
                const SizedBox(height: Gap.x2),
                Row(
                  children: [
                    PillButton(
                      label: '查看 iOS 配置指南 ›',
                      tone: ButtonTone.primary,
                      onTap: () => pushPage(context, (_) => const AutoRecordPage()),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: Gap.x4),
        Text(
          '本应用不含任何广告 SDK、云端埋点或联网同步模块，您可随时在系统设置中撤回任意授权。',
          textAlign: TextAlign.center,
          style: AppText.caption.copyWith(color: c.label3, height: 1.5),
        ),
      ],
    );
  }
}

class _PermHeader extends StatelessWidget {
  const _PermHeader({required this.title, required this.badge, required this.badgeColor, required this.description});

  final String title;
  final String badge;
  final Color badgeColor;
  final String description;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(title, style: AppText.bodyStrong.copyWith(color: c.label)),
            ),
            const SizedBox(width: Gap.x2),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: ShapeDecoration(
                color: badgeColor.withValues(alpha: c.isDark ? 0.22 : 0.13),
                shape: squircle(8) as OutlinedBorder,
              ),
              child: Text(badge, style: AppText.caption.copyWith(color: badgeColor, fontWeight: FontWeight.w600)),
            ),
          ],
        ),
        const SizedBox(height: 5),
        Text(description, style: AppText.footnote.copyWith(color: c.label2, height: 1.45)),
      ],
    );
  }
}
