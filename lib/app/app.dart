// 应用外壳：PrismApp（液态玻璃 ultra 档）+ 设计令牌 + 底部 Toast + 液态玻璃导航坞。
// Tab 切换采用 fade-through（旧页 90ms 淡出 → 新页 200ms 淡入并微放大），页面实色背景，根治叠影；
// 四个根页保持存活（各自滚动位置不丢）。

import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart';

import '../data/models/models.dart';
import '../design/glyphs.dart';
import '../design/tokens.dart';
import '../features/fare/fare_page.dart';
import '../features/fleet/fleet_page.dart';
import '../features/home/home_page.dart';
import '../features/map/map_page.dart';
import '../state/toolbox_controller.dart';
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
        listenable: controller,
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
                fontFamilyFallback: AppFonts.fallback,
                scaffoldBackgroundColor: b == Brightness.dark ? AppColors.dark(seed).canvas : AppColors.light(seed).canvas,
              );
          return PrismApp(
            title: '申通工具箱',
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
              return ViewScope(
                size: size,
                isMobile: size.width < 600,
                child: AppTheme(
                  colors: dark ? AppColors.dark(seed) : AppColors.light(seed),
                  reduceMotion: MediaQuery.disableAnimationsOf(context),
                  child: DefaultTextStyle.merge(
                    style: AppText.body.copyWith(
                      color: (dark ? AppColors.dark(seed) : AppColors.light(seed)).label,
                      decoration: TextDecoration.none,
                    ),
                    child: child!,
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

class _ShellState extends State<_Shell> {
  int _tab = 0;
  final _visited = <int>{0};

  static const _tabs = [
    NavigationDockDestination(glyph: G.home, label: '首页'),
    NavigationDockDestination(glyph: G.fare, label: '票价'),
    NavigationDockDestination(glyph: G.map, label: '线路'),
    NavigationDockDestination(glyph: G.train, label: '车辆'),
  ];

  void _select(int i) {
    if (i == _tab) return;
    setState(() {
      _tab = i;
      _visited.add(i);
    });
  }

  @override
  Widget build(BuildContext context) {
    final dockInset = NavigationDock.insetOf(context) - MediaQuery.paddingOf(context).bottom;
    Widget page(int i) => switch (i) {
          0 => HomePage(bottomInset: dockInset, onJumpToMap: () => _select(2)),
          1 => FarePage(bottomInset: dockInset),
          2 => MapPage(bottomInset: dockInset),
          _ => FleetPage(bottomInset: dockInset),
        };
    final reduce = context.reduceMotion;
    return ColoredBox(
      color: context.c.canvas,
      child: Toaster(
        bottomOffset: dockInset,
        child: LiquidGlassHost(
          enabled: true,
          child: Stack(children: [
            for (var i = 0; i < 4; i++)
              if (_visited.contains(i))
                Positioned.fill(
                  child: IgnorePointer(
                    ignoring: i != _tab,
                    child: TickerMode(
                      enabled: i == _tab,
                      child: AnimatedOpacity(
                        opacity: i == _tab ? 1 : 0,
                        duration: reduce ? const Duration(milliseconds: 100) : (i == _tab ? Motion.base : const Duration(milliseconds: 90)),
                        curve: i == _tab ? const Interval(0.35, 1, curve: Motion.standard) : Motion.exit,
                        child: AnimatedScale(
                          scale: i == _tab || reduce ? 1 : 0.985,
                          duration: Motion.slow,
                          curve: Motion.emphasized,
                          child: page(i),
                        ),
                      ),
                    ),
                  ),
                ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: NavigationDock(destinations: _tabs, selectedIndex: _tab, onSelected: _select),
            ),
          ]),
        ),
      ),
    );
  }
}
