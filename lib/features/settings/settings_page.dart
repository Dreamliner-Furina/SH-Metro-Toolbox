// 设置：外观（浅色 / 深色 / 跟随系统、强调色）、数据（备份同步）、规则与关于。
// 旧版顶部的「假电路原理图」与「方格底纹浓度」已移除。

import 'dart:convert';

import 'package:prism_ui/prism_ui.dart' as prism;

import 'prism_settings.dart';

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
import '../common/saved_places_sheet.dart';
import '../policy/policy_page.dart';
import 'auto_record_page.dart';
import 'intelligence/intelligence_page.dart';
import 'permissions_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _advancedOpen = false;
  bool _appearanceOpen = false;
  bool _dataOpen = false;
  bool _loadingCities = false;

  Future<void> _switchCities(ToolboxController ctl) async {
    if (_loadingCities) return;
    setState(() => _loadingCities = true);
    final ok = await ctl.setMultiCity(!ctl.multiCity);
    if (!mounted) return;
    setState(() => _loadingCities = false);
    if (!ok) context.toast('未能切换城市数据，请稍后重试');
  }

  Future<void> _clear(ToolboxController ctl) async {
    final approved = await confirmRemoval(
      context,
      '清除全部本机数据',
      message: '将清空所有城市的次卡、行程、留存卡、路网与车辆打卡。外观偏好会保留。建议先导出备份。',
      confirmLabel: '滑动清除全部数据',
    );
    if (!mounted || !approved) return;
    ctl.clearAllData();
    context.toast('已清除全部本机数据', kind: ToastKind.info);
  }

  @override
  Widget build(BuildContext context) {
    final ctl = ToolboxScope.of(context);
    final prefs = ctl.state.preferences;
    final c = context.c;
    final duration = context.reduceMotion ? Duration.zero : Motion.base;
    Widget arrow(bool expanded) => AnimatedRotation(
      turns: expanded ? 0.5 : 0,
      duration: duration,
      child: GlyphIcon(G.chevronDown, size: 16, color: c.label2),
    );
    Widget disclosure(bool open, Widget Function() build) => AnimatedSize(
      duration: duration,
      curve: Motion.standard,
      alignment: Alignment.topCenter,
      child: open ? Padding(padding: const EdgeInsets.only(top: 8), child: build()) : const SizedBox(width: double.infinity),
    );
    final systemReduced = MediaQuery.disableAnimationsOf(context);
    final rides = ctl.state.monthlyRides;
    final info = !prefs.personalized
        ? '个性化选站已关闭'
        : !prefs.neuralRanking
        ? '仅使用选站规则'
        : ctl.learningPaused
        ? '本机学习已暂停'
        : ctl.training
        ? '正在适应最新行程'
        : ctl.amieWeights == null
        ? '使用本机规则'
        : '离线推荐与推理观测';
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: context.reduceMotion),
      child: AppPage(
        title: '设置',
        showBack: true,
        children: [
          PreferenceGroup('出行', [
            Preference(
              G.sparkle,
              IntelligencePage.title,
              () => pushPage(context, (_) => const IntelligencePage()),
              subtitle: info,
              tone: prism.GlyphTone.connection,
            ),
            Preference(
              G.home,
              '常去地点',
              () => openSavedPlacesSheet(context),
              subtitle: ctl.state.savedPlaces.isEmpty ? '选站时优先推荐' : '已设定 ${ctl.state.savedPlaces.length} 个地点',
              tone: prism.GlyphTone.connection,
            ),
            Preference(
              G.fare,
              '自动记账',
              () => pushPage(context, (_) => const AutoRecordPage()),
              subtitle: prefs.autoRecordEnabled ? '已开启 · ${prefs.autoRecordMode.title}' : '已关闭 · 点此配置',
              tone: prism.GlyphTone.data,
            ),
            Preference(
              G.info,
              '权限管理',
              () => pushPage(context, (_) => const PermissionsPage()),
              subtitle: '定位、通知与离线推荐',
              tone: prism.GlyphTone.system,
            ),
          ], first: true),
          PreferenceGroup('个性化', [
            Preference(
              G.gear,
              '外观与交互',
              () => setState(() => _appearanceOpen = !_appearanceOpen),
              subtitle: '${prefs.colorScheme.title} · ${prefs.relayPalette.title}',
              trailing: arrow(_appearanceOpen),
            ),
          ]),
          disclosure(
            _appearanceOpen,
            () => Column(
              children: [
                SettingsSurface(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      prism.SegmentedControl<AppColorSchemeMode>(
                        segments: [for (final m in AppColorSchemeMode.values) (m, m.title)],
                        value: prefs.colorScheme,
                        onChanged: ctl.setColorScheme,
                      ),
                      const SizedBox(height: Gap.x4),
                      Row(
                        children: [
                          Expanded(
                            child: Text('强调色', style: AppText.body.copyWith(color: c.label)),
                          ),
                          Text(prefs.relayPalette.title, style: AppText.footnote.copyWith(color: c.accentText)),
                        ],
                      ),
                      const SizedBox(height: Gap.x1),
                      LayoutBuilder(
                        builder: (context, box) {
                          final cols = box.maxWidth >= 6 * Gap.hit ? 6 : 3;
                          return Wrap(
                            runSpacing: Gap.x1,
                            children: [
                              for (final p in RelayAccentPalette.values)
                                SizedBox(
                                  width: box.maxWidth / cols,
                                  height: Gap.hit,
                                  child: _Swatch(palette: p, selected: p == prefs.relayPalette, onTap: () => ctl.setPalette(p)),
                                ),
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                ),
                PreferenceGroup('交互', [
                  Preference(G.dot, '触感反馈', () => ctl.setHapticEnabled(!prefs.hapticEnabled), value: prefs.hapticEnabled),
                  Preference(
                    G.expand,
                    '减少动态效果',
                    () => ctl.setReduceMotion(!prefs.reduceMotion),
                    subtitle: systemReduced ? '系统已开启减弱动效' : null,
                    value: prefs.reduceMotion,
                  ),
                  Preference(
                    G.repeat,
                    '登记后自动返回',
                    () => ctl.setAutoPopAfterRideLog(!prefs.autoPopAfterRideLog),
                    value: prefs.autoPopAfterRideLog,
                  ),
                ]),
              ],
            ),
          ),
          PreferenceGroup('出行偏好', [
            Preference(
              G.home,
              '首页与月度估算',
              () => setState(() => _advancedOpen = !_advancedOpen),
              subtitle: '${prefs.trainLivery.title} · 每月 $rides 次',
              trailing: arrow(_advancedOpen),
            ),
          ]),
          disclosure(
            _advancedOpen,
            () => SettingsSurface(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('首页列车涂装', style: AppText.subhead.copyWith(color: c.label2)),
                  const SizedBox(height: Gap.x2),
                  prism.SegmentedControl<TrainLiveryPreference>(
                    segments: [for (final l in TrainLiveryPreference.values) (l, l.title)],
                    value: prefs.trainLivery,
                    onChanged: ctl.setTrainLivery,
                  ),
                  ToggleRow(title: '首页展示轨交小百科', value: prefs.showHomeTrivia, onChanged: ctl.setShowHomeTrivia),
                  prism.ListRow(
                    padding: EdgeInsets.zero,
                    title: Text('月度参考乘车次数', style: AppText.body.copyWith(color: c.label)),
                    subtitle: Text('用于票价和次卡精算', style: AppText.footnote.copyWith(color: c.label2)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('$rides 次', style: AppText.num(16).copyWith(color: c.label)),
                        const SizedBox(width: 4),
                        Stepper(
                          onChanged: (d) => ctl.setMonthlyRides(ctl.state.monthlyRides + d * 2),
                          canDec: rides > 2,
                          canInc: rides < 148,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          PreferenceGroup('更多', [
            Preference(G.info, '票价与次卡规则', () => pushPage(context, (_) => const PolicyPage()), tone: prism.GlyphTone.system),
            Preference(
              G.sync,
              '数据与实验功能',
              () => setState(() => _dataOpen = !_dataOpen),
              subtitle: '备份、导出、多城市与重置',
              trailing: arrow(_dataOpen),
            ),
          ]),
          disclosure(
            _dataOpen,
            () => Column(
              children: [
                PreferenceGroup('实验功能', [
                  Preference(
                    G.map,
                    '多城市',
                    () => _switchCities(ctl),
                    value: ctl.multiCity,
                    busy: _loadingCities,
                    tone: prism.GlyphTone.connection,
                    subtitle: _loadingCities
                        ? '正在切换本机站点数据…'
                        : ctl.multiCity
                        ? '已加载 ${ctl.cityAtlas.cities.length} 城，车辆页可切换。计价和预测仅限上海。'
                        : '跨城识站与车辆打卡。关闭后保留外地记录。',
                  ),
                ]),
                PreferenceGroup('数据管理', [
                  Preference(
                    G.sync,
                    '本机备份与跨设备同步',
                    () => pushPage(context, (_) => const BackupPage()),
                    subtitle: '手动导入或导出 JSON 文件',
                    tone: prism.GlyphTone.data,
                  ),
                ]),
                PreferenceGroup('重置', [Preference(G.trash, '清除全部数据', () => _clear(ctl), danger: true, tone: prism.GlyphTone.system)]),
              ],
            ),
          ),
          const SizedBox(height: Gap.x6),
          Text(
            '申通工具箱  ·  2.9.0',
            textAlign: TextAlign.center,
            style: AppText.footnote.copyWith(color: c.label3),
          ),
        ],
      ),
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
    return Semantics(
      selected: selected,
      child: Pressable(
        onTap: onTap,
        scale: .94,
        semanticLabel: palette.title,
        child: Center(
          child: AnimatedContainer(
            duration: context.reduceMotion ? Duration.zero : Motion.base,
            width: 38,
            height: 38,
            padding: EdgeInsets.all(selected ? 3 : 2),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: selected ? col : const Color(0x00000000), width: 2),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: col,
                shape: BoxShape.circle,
                border: Border.all(color: c.separator, width: 0),
              ),
              child: selected ? Center(child: GlyphIcon(G.check, size: 16, color: onLineColor(col))) : null,
            ),
          ),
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
  bool _datasetIncludeArchived = true;
  bool _datasetAnonymizeDates = false;

  Future<bool> _exportTrainingDataset() async {
    final ctl = ToolboxScope.read(context);
    final ds = ctl.encodeModelTrainingDataset(includeArchivedPasses: _datasetIncludeArchived, anonymizeDates: _datasetAnonymizeDates);
    if (ds.tripCount == 0) {
      if (mounted) context.toast('当前还没有可导出的行程记录', kind: ToastKind.info);
      return false;
    }
    try {
      final path = await FilePicker.platform.saveFile(
        dialogTitle: '导出模型优化行程数据集',
        fileName: ds.suggestedFileName,
        type: FileType.custom,
        allowedExtensions: const ['json'],
        bytes: Uint8List.fromList(utf8.encode(ds.json)),
      );
      if (path == null) return false;
      if (mounted) context.toast('已导出 ${ds.tripCount} 笔脱敏行程（${ds.uniqueStations} 站）');
      return true;
    } catch (e) {
      if (mounted) context.toast('导出失败：$e', kind: ToastKind.error);
      return false;
    }
  }

  Future<bool> _copyTrainingDataset() async {
    final ctl = ToolboxScope.read(context);
    final ds = ctl.encodeModelTrainingDataset(includeArchivedPasses: _datasetIncludeArchived, anonymizeDates: _datasetAnonymizeDates);
    if (ds.tripCount == 0) {
      if (mounted) context.toast('当前还没有可导出的行程记录', kind: ToastKind.info);
      return false;
    }
    await Clipboard.setData(ClipboardData(text: ds.json));
    if (mounted) context.toast('已复制 ${ds.tripCount} 笔脱敏行程数据集 JSON');
    return true;
  }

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
      subtitle: '手动备份包含所有城市的记录，请妥善保管',
      showBack: true,
      children: [
        if (ctl.loadError != null) ...[
          prism.Card(
            inert: true,
            isError: true,
            padding: const EdgeInsets.all(Gap.x4),
            child: Text(ctl.loadError!, style: AppText.subhead.copyWith(color: c.danger)),
          ),
          const SizedBox(height: Gap.x3),
        ],
        SettingsSurface(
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
                    child: Metric(
                      label: '路网 / 单站 / 车辆',
                      value: '${fp.checkedSegmentCount}',
                      unit: '段 · ${fp.manualStationIDs.length} 站 · ${d.trainCheckIns.length} 列',
                    ),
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
        SettingsSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('导出为「${MetroBackup.fileName}」，可在其他设备上手动恢复。恢复前会显示数据摘要。', style: AppText.footnote.copyWith(color: c.label2)),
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
        const SectionLabel('助力 AMIE 模型优化（脱敏行程导出）'),
        SettingsSurface(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '自愿导出您的脱敏行程起讫站与时刻序列文件（不含金额、备注、次卡信息、通知原文或任何设备隐私），方便发给开发者用于真实分布评测与下一代 AMIE 离线模型优化。',
                style: AppText.footnote.copyWith(color: c.label2, height: 1.45),
              ),
              const SizedBox(height: Gap.x2),
              ToggleRow(
                title: '包含留存卡历史行程',
                subtitle: '合并过往已归档次卡中的全部历史乘车记录',
                value: _datasetIncludeArchived,
                onChanged: (v) => setState(() => _datasetIncludeArchived = v),
              ),
              Container(height: 0.5, color: c.separator),
              ToggleRow(
                title: '匿名化具体日期',
                subtitle: '按整周平移年份与日期，完整保留星期、时刻与间隔规律',
                value: _datasetAnonymizeDates,
                onChanged: (v) => setState(() => _datasetAnonymizeDates = v),
              ),
              const SizedBox(height: Gap.x3),
              MorphButton(label: '导出模型优化行程文件 (.json)', glyph: G.export, successLabel: '已导出数据集', onPressed: _exportTrainingDataset),
              const SizedBox(height: Gap.x2),
              MorphButton(
                label: '复制脱敏行程数据集 JSON',
                glyph: G.copy,
                tone: ButtonTone.secondary,
                successLabel: '已复制',
                onPressed: _copyTrainingDataset,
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
                  child: SettingsSurface(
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
