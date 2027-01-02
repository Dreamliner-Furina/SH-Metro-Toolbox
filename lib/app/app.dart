// 应用外壳：PrismApp（液态玻璃 ultra 档）+ 设计令牌 + 底部 Toast + 液态玻璃导航坞。
// 切换时只绘制当前页，旧页暂停时钟并保留滚动位置。
// 四个根页保持存活（各自滚动位置不丢）。

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../data/models/models.dart';
import '../data/engine/interaction_session.dart';
import '../data/fleet/city_fleets.dart';
import '../data/fleet/fleet_database.dart';
import '../design/glyphs.dart';
import '../design/tokens.dart';
import '../features/fare/fare_page.dart';
import '../features/fleet/fleet_page.dart';
import '../features/home/home_page.dart';
import '../features/map/map_page.dart';
import '../state/toolbox_controller.dart';
import '../widgets/core.dart';
import '../widgets/page.dart';
import 'l10n.dart';

class ToolboxApp extends StatelessWidget {
  const ToolboxApp({super.key, required this.controller});
  final ToolboxController controller;

  @override
  Widget build(BuildContext context) {
    return ToolboxScope(
      controller: controller,
      child: ListenableBuilder(
        listenable: controller.appearance,
        builder: (context, _) {
          final prefs = controller.state.preferences;
          final seed = Color(prefs.relayPalette.seed);
          final mode = switch (prefs.colorScheme) {
            AppColorSchemeMode.light => ThemeMode.light,
            AppColorSchemeMode.dark => ThemeMode.dark,
            AppColorSchemeMode.system => ThemeMode.system,
          };
          ThemeData theme(Brightness b) => ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: seed, brightness: b, style: ColorStyle.soft),
            fontFamily: AppFonts.fallback.first,
            fontFamilyFallback: AppFonts.fallback,
            scaffoldBackgroundColor: b == Brightness.dark ? AppColors.dark(seed).canvas : AppColors.light(seed).canvas,
          );
          return PrismApp(
            title: '上海地铁工具箱',
            debugShowCheckedModeBanner: false,
            theme: theme(Brightness.light),
            darkTheme: theme(Brightness.dark),
            themeMode: mode,
            liquidGlass: LiquidGlassQuality.ultra,
            locale: const Locale('zh', 'CN'),
            supportedLocales: const [Locale('zh', 'CN')],
            localizationsDelegates: const [ZhUiLocalizationsDelegate()],
            builder: (context, child) {
              final size = MediaQuery.sizeOf(context);
              final platformDark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
              final dark = switch (prefs.colorScheme) {
                AppColorSchemeMode.light => false,
                AppColorSchemeMode.dark => true,
                AppColorSchemeMode.system => platformDark,
              };
              final wide = size.width >= 840;
              return ViewScope(
                size: size,
                isMobile: size.width < 600,
                child: AppTheme(
                  colors: dark ? AppColors.dark(seed) : AppColors.light(seed),
                  reduceMotion: prefs.reduceMotion || MediaQuery.disableAnimationsOf(context),
                  child: DefaultTextStyle.merge(
                    style: AppText.body.copyWith(
                      color: (dark ? AppColors.dark(seed) : AppColors.light(seed)).label,
                      decoration: TextDecoration.none,
                    ),
                    child: Toaster(
                      bottomOffset: wide ? 0 : NavigationDock.insetOf(context) - MediaQuery.paddingOf(context).bottom,
                      child: child!,
                    ),
                  ),
                ),
              );
            },
            home: const _Shell(),
          );
        },
      ),
    );
  }
}

class _Shell extends StatefulWidget {
  const _Shell();
  @override
  State<_Shell> createState() => _ShellState();
}

class _ShellState extends State<_Shell> with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _arrival = AnimationController(vsync: this, duration: Motion.base, value: 1);
  double _direction = 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncAutoCaptures();
      if (mounted) {
        ToolboxScope.read(context).refreshCompositeLocation();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden || state == AppLifecycleState.paused || state == AppLifecycleState.detached) {
      _prefetchEpoch++;
      ToolboxScope.read(context).clearSession();
    }
    if (state == AppLifecycleState.resumed) {
      _syncAutoCaptures();
      if (mounted) {
        ToolboxScope.read(context).refreshCompositeLocation();
      }
    }
  }

  Future<void> _syncAutoCaptures() async {
    if (!mounted) return;
    final ctl = ToolboxScope.read(context);
    final res = await ctl.syncNativeAutoCaptures();
    if (!mounted || !res.hasVisibleChange) return;
    if (res.autoLogged.length == 1) {
      final r = res.autoLogged.first;
      context.toast(
        '已自动记账 ${r.originName} → ${r.destName}',
        action: res.undoLogged == null ? null : ToastAction(label: '撤销', onTap: res.undoLogged!),
      );
    } else if (res.autoLogged.length > 1) {
      context.toast(
        '已自动同步 ${res.autoLogged.length} 笔乘车记录',
        action: res.undoLogged == null ? null : ToastAction(label: '撤销', onTap: res.undoLogged!),
      );
    } else if (res.busTransferLinked > 0) {
      context.toast('已自动联动 120 分钟公交换乘优惠 −¥1');
    } else if (res.addedPending > 0) {
      context.toast('自动捕获到 ${res.addedPending} 笔新行程，请在首页确认', kind: ToastKind.info);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _arrival.dispose();
    super.dispose();
  }

  int _tab = 0;
  final _visited = <int>{0};

  static const _tabs = [
    NavigationDockDestination(glyph: G.home, label: '首页'),
    NavigationDockDestination(glyph: G.fare, label: '票价'),
    NavigationDockDestination(glyph: G.map, label: '线路'),
    NavigationDockDestination(glyph: G.train, label: '车辆'),
  ];

  int _prefetchEpoch = 0;
  void _anticipate(int i) {
    final ctl = ToolboxScope.read(context);
    final epoch = ++_prefetchEpoch;
    if (!ctl.learningEnabled) return;
    ctl.observe([Interaction.home, Interaction.fare, Interaction.map, Interaction.fleet][i]);
    final generation = ctl.session.generation;
    final next = ctl.navigation.visit(_tab, i);
    if (next != 1 && next != 3) return;
    SchedulerBinding.instance.scheduleTask(
      () async {
        bool valid() =>
            mounted &&
            epoch == _prefetchEpoch &&
            generation == ctl.session.generation &&
            ctl.learningEnabled &&
            WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
            (ModalRoute.of(context)?.isCurrent ?? true);
        if (!valid()) return;
        if (next == 1) {
          final route = ctl.calcRoute();
          if (route != null) ctl.network.fewestTransfersRoute(route.originID, route.destinationID);
        } else {
          final city = ctl.fleetCity ?? ctl.detectedCityId;
          final line = ctl.fleetLine ?? CityFleetDatabase.lineNamesForCity(city).firstOrNull;
          if (line == null) return;
          for (final s in CityFleetDatabase.seriesByLine(city, line).take(2)) {
            if (!mounted || !valid()) return;
            final path = MetroFleetDatabase.headAssetPath(s.headAssetName);
            if (path != null) await precacheImage(AssetImage(path), context, onError: (_, _) {});
          }
        }
      },
      Priority.idle,
      debugLabel: 'Metro prefetch',
    );
  }

  void _select(int i) {
    if (i == _tab) return;
    _anticipate(i);
    FocusManager.instance.primaryFocus?.unfocus();
    _direction = i > _tab ? 1 : -1;
    if (context.reduceMotion || _visited.contains(i)) {
      _arrival.value = 1;
    } else {
      _arrival.forward(from: 0);
    }
    setState(() {
      _tab = i;
      _visited.add(i);
    });
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final wide = size.width >= 840;
    final dockInset = wide ? 0.0 : NavigationDock.insetOf(context) - MediaQuery.paddingOf(context).bottom;
    Widget page(int i) => switch (i) {
      0 => HomePage(bottomInset: dockInset, onJumpToMap: () => _select(2), onOpenFare: () => _select(1)),
      1 => FarePage(bottomInset: dockInset),
      2 => MapPage(bottomInset: dockInset, onOpenFare: () => _select(1)),
      _ => FleetPage(bottomInset: dockInset),
    };
    final reduce = context.reduceMotion;
    final content = AnimatedBuilder(
      animation: _arrival,
      builder: (_, child) {
        final t = reduce ? 1.0 : Motion.standard.transform(_arrival.value);
        return Opacity(
          opacity: 0.86 + 0.14 * t,
          child: Transform.translate(offset: Offset(7 * _direction * (1 - t), 0), child: child),
        );
      },
      child: IndexedStack(
        index: _tab,
        sizing: StackFit.expand,
        children: [
          for (var i = 0; i < 4; i++)
            TickerMode(
              enabled: i == _tab,
              child: ExcludeFocus(
                excluding: i != _tab,
                child: _visited.contains(i)
                    ? ToolboxScope(controller: ToolboxScope.read(context), active: i == _tab, child: page(i))
                    : const SizedBox.shrink(),
              ),
            ),
        ],
      ),
    );
    return SafeArea(
      top: false,
      bottom: false,
      child: ColoredBox(
        color: context.c.canvas,
        child: LiquidGlassHost(
          enabled: !reduce,
          child: wide
              ? Row(
                  children: [
                    _SideNavRail(destinations: _tabs, selectedIndex: _tab, onSelected: _select),
                    Expanded(child: content),
                  ],
                )
              : Stack(
                  children: [
                    Positioned.fill(child: content),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: reduce
                          ? ColoredBox(
                              color: context.c.elev1,
                              child: SafeArea(
                                top: false,
                                child: SizedBox(
                                  height: NavigationDock.heightOf(context),
                                  child: Row(
                                    children: [
                                      for (final (i, d) in _tabs.indexed)
                                        Expanded(
                                          child: Semantics(
                                            selected: _tab == i,
                                            button: true,
                                            child: GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onTap: () => _select(i),
                                              child: Column(
                                                mainAxisAlignment: MainAxisAlignment.center,
                                                children: [
                                                  GlyphIcon(d.glyph, size: 24, color: _tab == i ? context.c.accentText : context.c.label2),
                                                  Text(
                                                    d.label,
                                                    style: AppText.footnote.copyWith(
                                                      color: _tab == i ? context.c.accentText : context.c.label2,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            )
                          : NavigationDock(destinations: _tabs, selectedIndex: _tab, onSelected: _select),
                    ),
                  ],
                ),
        ),
      ),
    );
  }
}

/// 平板 / 折叠屏展开 / 桌面端左侧玻璃导航轨，与手机底部 NavigationDock 共享同一套语义与状态。
class _SideNavRail extends StatelessWidget {
  const _SideNavRail({required this.destinations, required this.selectedIndex, required this.onSelected});
  final List<NavigationDockDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Container(
      width: 92,
      decoration: BoxDecoration(
        color: c.elev1,
        border: Border(right: BorderSide(color: c.separator, width: 0.5)),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (final (i, d) in destinations.indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 10),
                child: Semantics(
                  selected: selectedIndex == i,
                  button: true,
                  child: Pressable(
                    onTap: () => onSelected(i),
                    scale: 0.94,
                    child: AnimatedContainer(
                      duration: context.reduceMotion ? Duration.zero : Motion.base,
                      width: 72,
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      decoration: ShapeDecoration(
                        color: selectedIndex == i ? c.accentSoft : const Color(0x00000000),
                        shape: squircle(16) as OutlinedBorder,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          GlyphIcon(d.glyph, size: 22, color: selectedIndex == i ? c.accentText : c.label2),
                          const SizedBox(height: 4),
                          Text(
                            d.label,
                            style: AppText.footnote.copyWith(
                              color: selectedIndex == i ? c.accentText : c.label2,
                              fontWeight: selectedIndex == i ? FontWeight.w600 : FontWeight.w400,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
