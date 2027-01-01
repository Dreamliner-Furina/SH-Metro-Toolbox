// 应用外壳：PrismApp（液态玻璃 ultra 档）+ 设计令牌 + 底部 Toast + 液态玻璃导航坞。
// 切换时只绘制当前页，旧页暂停时钟并保留滚动位置。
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
                    child: Toaster(
                      bottomOffset: NavigationDock.insetOf(context) - MediaQuery.paddingOf(context).bottom,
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

class _ShellState extends State<_Shell> with SingleTickerProviderStateMixin {
  late final _arrival = AnimationController(vsync: this, duration: Motion.slow, value: 1);
  double _direction = 1;

  @override
  void dispose() {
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

  void _select(int i) {
    if (i == _tab) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _direction = i > _tab ? 1 : -1;
    if (context.reduceMotion) {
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
    final dockInset = NavigationDock.insetOf(context) - MediaQuery.paddingOf(context).bottom;
    Widget page(int i) => switch (i) {
      0 => HomePage(bottomInset: dockInset, onJumpToMap: () => _select(2)),
      1 => FarePage(bottomInset: dockInset),
      2 => MapPage(bottomInset: dockInset),
      _ => FleetPage(bottomInset: dockInset),
    };
    final reduce = context.reduceMotion;
    return SafeArea(
      top: false,
      bottom: false,
      child: ColoredBox(
        color: context.c.canvas,
        child: LiquidGlassHost(
          enabled: !reduce,
          child: Stack(
            children: [
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _arrival,
                  builder: (_, child) {
                    final t = reduce ? 1.0 : Motion.standard.transform(_arrival.value);
                    return Opacity(
                      opacity: 0.55 + 0.45 * t,
                      child: Transform.translate(offset: Offset(16 * _direction * (1 - t), 0), child: child),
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
                ),
              ),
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
