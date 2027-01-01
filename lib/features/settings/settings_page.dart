// 设置：外观（浅色 / 深色 / 跟随系统、强调色）、数据（备份同步）、规则与关于。
// 旧版顶部的「假电路原理图」与「方格底纹浓度」已移除。

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../data/models/models.dart';
import '../../design/glyphs.dart';
import '../../design/tokens.dart';
import '../../state/toolbox_controller.dart';
import '../../widgets/controls.dart';
import '../../widgets/core.dart';
import '../../widgets/page.dart';
import '../policy/policy_page.dart';
import 'auto_record_page.dart';
import 'learning_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _advancedOpen = false;

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final prefs = ctl.state.preferences;
    final c = context.c;
    final dur = context.reduceMotion ? Duration.zero : Motion.slow;
    return AppPage(
      title: '设置',
      showBack: true,
      children: [
        const SectionLabel('外观'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Segmented<AppColorSchemeMode>(
                segments: [for (final m in AppColorSchemeMode.values) (m, m.title)],
                value: prefs.colorScheme,
                onChanged: ctl.setColorScheme,
              ),
              const SizedBox(height: Gap.x4),
              Text('强调色', style: AppText.subhead.copyWith(color: c.label2)),
              const SizedBox(height: Gap.x2),
              LayoutBuilder(
                builder: (context, box) {
                  const cols = 3;
                  final cellW = (box.maxWidth - Gap.x2 * (cols - 1)) / cols;
                  return Wrap(
                    spacing: Gap.x2,
                    runSpacing: Gap.x3,
                    children: [
                      for (final p in RelayAccentPalette.values)
                        SizedBox(
                          width: cellW,
                          child: _Swatch(palette: p, selected: p == prefs.relayPalette, onTap: () => ctl.setPalette(p)),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        const SectionLabel('个性与习惯'),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x2),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ToggleRow(title: '触感反馈', subtitle: '按钮、滑块与打卡时的即时震动反馈', value: prefs.hapticEnabled, onChanged: ctl.setHapticEnabled),
              Container(height: 0.5, color: c.separator),
              ToggleRow(
                title: '减少动态效果',
                subtitle: MediaQuery.disableAnimationsOf(context) ? '系统已要求减少动效' : '停用位移、滚动数字和连续动画，保留操作反馈',
                value: prefs.reduceMotion,
                onChanged: ctl.setReduceMotion,
              ),
              Container(height: 0.5, color: c.separator),
              ToggleRow(
                title: '登记乘车后自动返回',
                subtitle: '提交乘车记录后自动跳回首页或票价页',
                value: prefs.autoPopAfterRideLog,
                onChanged: ctl.setAutoPopAfterRideLog,
              ),
              Container(height: 0.5, color: c.separator),
              NavRow(
                glyph: G.sparkle,
                tint: prefs.autoRecordEnabled ? c.success : c.warning,
                title: '自动记录行程（实验性）',
                subtitle: prefs.autoRecordEnabled
                    ? '已开启 · ${prefs.autoRecordMode.title}模式${prefs.autoRecordBusTransfer ? ' · 含公交换乘' : ''}'
                    : '从钱包通知或 iOS 快捷指令整理行程',
                onTap: () => pushPage(context, (_) => const AutoRecordPage()),
              ),
              Container(height: 0.5, color: c.separator),
              ToggleRow(
                title: '个性化选站',
                subtitle: '按本机行程、常用方案与近期查询调整建议。关闭后只推荐同线与热门站。',
                value: prefs.personalized,
                onChanged: (v) => ctl.setRecommendations(personalized: v),
              ),
              AnimatedSize(
                duration: dur,
                curve: Motion.standard,
                alignment: Alignment.topCenter,
                child: !prefs.personalized
                    ? const SizedBox(width: double.infinity)
                    : ToggleRow(
                        title: '本地神经网络排序',
                        subtitle: prefs.neuralRanking
                            ? (ctl.rankerReady ? '已启用 · 仅微调通过历史回放的选站建议' : '用最近 96 笔上海行程学习出发站和目的地，暂用规则')
                            : '仅按时间、频次、返程和同线规则排序',
                        value: prefs.neuralRanking,
                        onChanged: (v) => ctl.setRecommendations(neural: v),
                      ),
              ),
              Container(height: .5, color: c.separator),
              if (prefs.personalized && prefs.neuralRanking) ...[
                NavRow(
                  glyph: G.chart,
                  tint: c.accentText,
                  title: '本机学习',
                  subtitle: ctl.training ? '正在学习…' : '对比规则与模型的命中次数，管理学习记录',
                  onTap: () => pushPage(context, (_) => const LearningPage()),
                ),
                Container(height: .5, color: c.separator),
              ],
              Semantics(
                expanded: _advancedOpen,
                button: true,
                child: Pressable(
                  onTap: () => setState(() => _advancedOpen = !_advancedOpen),
                  scale: 0.99,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 52),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('更多个性化选项', style: AppText.body.copyWith(color: c.label)),
                              Text(
                                '${prefs.trainLivery.title} · 百科${prefs.showHomeTrivia ? '开' : '关'} · 月参考 ${ctl.state.monthlyRides} 次',
                                style: AppText.footnote.copyWith(color: c.label2),
                              ),
                            ],
                          ),
                        ),
                        AnimatedRotation(
                          turns: _advancedOpen ? 0.5 : 0.0,
                          duration: dur,
                          curve: Motion.standard,
                          child: GlyphIcon(G.chevronDown, size: 17, color: c.label2),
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
                child: !_advancedOpen
                    ? const SizedBox(width: double.infinity)
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Container(height: 0.5, color: c.separator),
                          const SizedBox(height: Gap.x3),
                          Text('首页列车默认涂装', style: AppText.subhead.copyWith(color: c.label2)),
                          const SizedBox(height: Gap.x2),
                          Segmented<TrainLiveryPreference>(
                            segments: [for (final l in TrainLiveryPreference.values) (l, l.title)],
                            value: prefs.trainLivery,
                            onChanged: ctl.setTrainLivery,
                          ),
                          const SizedBox(height: Gap.x2),
                          ToggleRow(
                            title: '首页展示轨交小百科',
                            subtitle: '在首页底部展示上海轨交冷知识卡片',
                            value: prefs.showHomeTrivia,
                            onChanged: ctl.setShowHomeTrivia,
                          ),
                          Container(height: 0.5, color: c.separator),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 6),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text('月度参考乘车次数', style: AppText.body.copyWith(color: c.label)),
                                      Text('同步用于票价页估算与次卡精算', style: AppText.footnote.copyWith(color: c.label2)),
                                    ],
                                  ),
                                ),
                                RollingNumber('${ctl.state.monthlyRides}', style: AppText.num(17), color: c.label),
                                Text(' 次', style: AppText.footnote.copyWith(color: c.label2)),
                                const SizedBox(width: Gap.x1),
                                Stepper(
                                  onChanged: (d) => ctl.setMonthlyRides(ctl.state.monthlyRides + d * 2),
                                  canDec: ctl.state.monthlyRides > 2,
                                  canInc: ctl.state.monthlyRides < 148,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ),
        ),
        const SectionLabel('数据与规则'),
        AppCard(
          padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x1),
          child: Column(
            children: [
              NavRow(
                glyph: G.sync,
                title: '本机备份与跨设备同步',
                subtitle: '单文件导出导入，与旧版 iOS / Android 互通',
                onTap: () => pushPage(context, (_) => const BackupPage()),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 44),
                child: Container(height: 0.5, color: c.separator),
              ),
              NavRow(glyph: G.info, tint: c.label2, title: '2026 官方票价与次卡规则', onTap: () => pushPage(context, (_) => const PolicyPage())),
              Padding(
                padding: const EdgeInsets.only(left: 44),
                child: Container(height: 0.5, color: c.separator),
              ),
              NavRow(
                glyph: G.trash,
                tint: c.danger,
                title: '清除全部数据',
                subtitle: '清空次卡、乘车、留存卡、路网与车辆打卡记录',
                onTap: () async {
                  if (!await confirmRemoval(
                        context,
                        '清除全部本机数据',
                        message: '将永久清空已购次卡、乘车日志、留存卡、全路网及车辆打卡、常用方案与查询记录（外观偏好保留），建议先导出备份。',
                        confirmLabel: '滑动清除全部数据',
                      ) ||
                      !context.mounted) {
                    return;
                  }
                  ctl.clearAllData();
                  context.toast('已清除全部本机数据', kind: ToastKind.info);
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: Gap.x6),
        Center(
          child: Text(
            '申通工具箱 2.3 · 全国 26 城离线定位 · 24 线上海全路网 · 100% 离线',
            textAlign: TextAlign.center,
            style: AppText.footnote.copyWith(color: c.label3),
          ),
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.palette, required this.selected, required this.onTap});
  final RelayAccentPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final col = Color(palette.seed);
    return Pressable(
      onTap: onTap,
      scale: 0.9,
      semanticLabel: palette.title,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 320),
              curve: Motion.standard,
              width: 44,
              height: 44,
              padding: EdgeInsets.all(selected ? 4 : 0),
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: selected ? col : const Color(0x00000000), width: 2),
              ),
              child: Container(
                decoration: BoxDecoration(
                  color: col,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.isDark ? const Color(0x38FFFFFF) : const Color(0x1A000000), width: 1),
                ),
                child: AnimatedOpacity(
                  opacity: selected ? 1 : 0,
                  duration: context.reduceMotion ? Duration.zero : Motion.base,
                  child: Center(child: GlyphIcon(G.check, size: 16, color: onLineColor(col))),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              palette.title,
              style: AppText.caption.copyWith(color: selected ? c.label : c.label2, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );
  }
}

class BackupPage extends StatefulWidget {
  const BackupPage({super.key});
  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  (MetroBackup, MetroBackupSummary)? _pending;

  Future<bool> _export() async {
    final ctl = ToolboxScope.read(context);
    final (json, summary) = ctl.encodeBackup();
    try {
      final path = await FilePicker.platform.saveFile(
        dialogTitle: '导出备份',
        fileName: MetroBackup.fileName,
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: Uint8List.fromList(utf8.encode(json)),
      );
      if (path == null) return false;
      if (mounted) context.toast('已导出 · ${summary.overviewText}');
      return true;
    } catch (e) {
      if (mounted) context.toast('导出失败：$e', kind: ToastKind.error);
      return false;
    }
  }

  Future<void> _import() async {
    final ctl = ToolboxScope.read(context);
    try {
      final r = await FilePicker.platform.pickFiles(type: FileType.custom, allowedExtensions: const ['json'], withData: true);
      final bytes = r?.files.single.bytes;
      if (bytes == null) return;
      final parsed = ctl.inspectBackup(utf8.decode(bytes));
      if (!mounted) return;
      setState(() => _pending = parsed);
    } on FormatException catch (e) {
      if (mounted) context.toast(e.message, kind: ToastKind.error);
    } catch (e) {
      if (mounted) context.toast('读取失败：$e', kind: ToastKind.error);
    }
  }

  Future<void> _importFromClipboard() async {
    final ctl = ToolboxScope.read(context);
    try {
      final clip = await Clipboard.getData(Clipboard.kTextPlain);
      final text = clip?.text?.trim();
      if (text == null || text.isEmpty) {
        if (mounted) context.toast('剪贴板为空，请先复制备份 JSON', kind: ToastKind.info);
        return;
      }
      final parsed = ctl.inspectBackup(text);
      if (!mounted) return;
      setState(() => _pending = parsed);
    } on FormatException catch (e) {
      if (mounted) context.toast(e.message, kind: ToastKind.error);
    } catch (e) {
      if (mounted) context.toast('读取失败：$e', kind: ToastKind.error);
    }
  }

  Future<bool> _copyBackup() async {
    final ctl = ToolboxScope.read(context);
    final (json, summary) = ctl.encodeBackup();
    await Clipboard.setData(ClipboardData(text: json));
    if (mounted) context.toast('已复制备份 JSON · ${summary.overviewText}');
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final c = context.c;
    final d = ctl.state;
    final fp = ctl.footprintSummary();
    final last = d.lastSavedAt == null ? null : DateTime.fromMillisecondsSinceEpoch(d.lastSavedAt!);
    return AppPage(
      title: '备份与同步',
      subtitle: '全部数据仅保存在本机，零云端上传、零账号绑定',
      showBack: true,
      children: [
        if (ctl.loadError != null) ...[
          AppCard(
            color: c.danger.withValues(alpha: 0.12),
            child: Text(ctl.loadError!, style: AppText.subhead.copyWith(color: c.danger)),
          ),
          const SizedBox(height: Gap.x3),
        ],
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('本机数据概览', style: AppText.headline.copyWith(color: c.label)),
              const SizedBox(height: Gap.x3),
              Row(
                children: [
                  Expanded(
                    child: Metric(label: '乘车记录 / 留存卡', value: '${d.rideLogs.length}', unit: '笔 · ${d.archivedPasses.length} 卡'),
                  ),
                  const SizedBox(width: Gap.x2),
                  Expanded(
                    child: Metric(label: '路网 / 车辆打卡', value: '${fp.checkedSegmentCount}', unit: '段 · ${d.trainCheckIns.length} 列'),
                  ),
                ],
              ),
              const SizedBox(height: Gap.x3),
              if (last != null)
                KeyValue(
                  '最近本机写入',
                  '${last.year}.${last.month.toString().padLeft(2, '0')}.${last.day.toString().padLeft(2, '0')} ${last.hour.toString().padLeft(2, '0')}:${last.minute.toString().padLeft(2, '0')}',
                ),
              if (ctl.storageFileSizeBytes != null) KeyValue('本机数据体积', '${(ctl.storageFileSizeBytes! / 1024).toStringAsFixed(1)} KB'),
            ],
          ),
        ),
        const SectionLabel('单文件跨平台备份'),
        AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '导出为「${MetroBackup.fileName}」，可通过微信、隔空投送或网盘在设备之间互导，与旧版 iOS / macOS / Android 完全兼容。',
                style: AppText.footnote.copyWith(color: c.label2),
              ),
              const SizedBox(height: Gap.x3),
              MorphButton(label: '导出 JSON 备份', glyph: G.export, successLabel: '已导出', onPressed: _export),
              const SizedBox(height: Gap.x2),
              MorphButton(
                label: '从 JSON 备份恢复',
                glyph: G.import_,
                tone: ButtonTone.secondary,
                onPressed: () async {
                  await _import();
                  return false;
                },
              ),
              const SizedBox(height: Gap.x2),
              Row(
                children: [
                  Expanded(
                    child: MorphButton(
                      label: '复制备份',
                      glyph: G.copy,
                      tone: ButtonTone.secondary,
                      successLabel: '已复制',
                      onPressed: _copyBackup,
                    ),
                  ),
                  const SizedBox(width: Gap.x2),
                  Expanded(
                    child: MorphButton(
                      label: '从剪贴板恢复',
                      tone: ButtonTone.secondary,
                      onPressed: () async {
                        await _importFromClipboard();
                        return false;
                      },
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        AnimatedSize(
          duration: context.reduceMotion ? Duration.zero : Motion.slow,
          curve: Motion.emphasized,
          child: _pending == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: Gap.x3),
                  child: AppCard(
                    accentBar: c.warning,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('确认用这份备份覆盖本机数据？', style: AppText.headline.copyWith(color: c.label)),
                        const SizedBox(height: Gap.x2),
                        KeyValue('次卡', _pending!.$2.purchasedPassText),
                        KeyValue('通勤路线', _pending!.$2.commuteRouteText),
                        Text(_pending!.$2.overviewText, style: AppText.footnote.copyWith(color: c.label2)),
                        const SizedBox(height: Gap.x3),
                        SlideToConfirm(
                          label: '向右滑动确认覆盖恢复',
                          glyph: G.import_,
                          onConfirmed: () {
                            ctl.restoreBackup(_pending!.$1);
                            setState(() => _pending = null);
                            context.toast('已从备份恢复');
                          },
                        ),
                        const SizedBox(height: Gap.x2),
                        MorphButton(
                          label: '取消',
                          tone: ButtonTone.secondary,
                          onPressed: () {
                            setState(() => _pending = null);
                            return false;
                          },
                        ),
                      ],
                    ),
                  ),
                ),
        ),
      ],
    );
  }
}
