// 页面骨架：大标题随滚动收拢进液态玻璃顶栏；右上角统一为「设置」玻璃按钮；子页左上统一返回。
// 底部 Toast（Sonner 风格）：在底栏与安全区上方弹出、最多堆叠 3 条、可下滑关闭，永不遮挡顶部导航。

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' show CardPageRoute, showSheet;

import '../design/glyphs.dart';
import '../design/tokens.dart';
import 'core.dart';
import 'controls.dart';

class AppPage extends StatefulWidget {
  const AppPage({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
    this.actions = const [],
    this.showBack = false,
    this.bottomInset = 0,
    this.header,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;
  final List<Widget> actions;
  final bool showBack;
  final double bottomInset;
  final Widget? header; // 标题下方的固定区域（如线路选择条）

  @override
  State<AppPage> createState() => _AppPageState();
}

class _AppPageState extends State<AppPage> {
  final _scroll = ScrollController();
  final _collapse = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() => _collapse.value = (_scroll.offset / 56).clamp(0.0, 1.0));
  }

  @override
  void dispose() {
    _scroll.dispose();
    _collapse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final top = MediaQuery.paddingOf(context).top;
    final bottom = MediaQuery.paddingOf(context).bottom + widget.bottomInset;
    final barH = top + 56;
    final side = math.max(0.0, (MediaQuery.sizeOf(context).width - LayoutToken.maxPage) / 2);
    return ColoredBox(
      color: c.canvas,
      child: Stack(
        children: [
          CustomScrollView(
            controller: _scroll,
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            slivers: [
              SliverToBoxAdapter(child: SizedBox(height: widget.showBack ? barH : top + 8)),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side + Gap.page + 4, Gap.x1, side + (widget.showBack ? Gap.page : 68), Gap.x4),
                sliver: SliverToBoxAdapter(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _collapse,
                    builder: (_, t, child) => Opacity(
                      opacity: 1 - t,
                      child: Transform.scale(
                        alignment: Alignment.centerLeft,
                        scale: context.reduceMotion ? 1 : 1 - 0.06 * t,
                        child: child,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(widget.title, style: AppText.largeTitle.copyWith(color: c.label)),
                        ),
                        if (widget.subtitle != null) ...[
                          const SizedBox(height: 2),
                          Text(widget.subtitle!, style: AppText.footnote.copyWith(color: c.label2)),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              if (widget.header != null) SliverToBoxAdapter(child: widget.header!),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side + Gap.page, 0, side + Gap.page, bottom + Gap.x8),
                sliver: SliverList.list(
                  children: [for (var i = 0; i < widget.children.length; i++) Entrance(index: i, child: widget.children[i])],
                ),
              ),
            ],
          ),
          // 顶栏：滚动后浮现液态玻璃 + 收拢标题
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: barH,
            child: ValueListenableBuilder<double>(
              valueListenable: _collapse,
              builder: (_, t, _) => Stack(
                children: [
                  IgnorePointer(
                    child: Opacity(
                      opacity: t,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [c.canvas, c.canvas.withValues(alpha: 0.92), c.canvas.withValues(alpha: 0)],
                            stops: const [0, 0.7, 1],
                          ),
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                  Positioned(
                    left: side + Gap.x2,
                    right: side + Gap.x2,
                    bottom: 4,
                    height: 48,
                    child: Row(
                      children: [
                        if (widget.showBack)
                          GlassIconButton(glyph: G.back, label: '返回', onTap: () => Navigator.of(context).maybePop())
                        else
                          const SizedBox(width: Gap.x2),
                        Expanded(
                          child: IgnorePointer(
                            ignoring: t < .9,
                            child: GestureDetector(
                              onTap: () => context.reduceMotion
                                  ? _scroll.jumpTo(0)
                                  : _scroll.animateTo(0, duration: Motion.slow, curve: Motion.standard),
                              child: Opacity(
                                opacity: t,
                                child: Transform.translate(
                                  offset: Offset(0, context.reduceMotion ? 0 : 6 * (1 - t)),
                                  child: Center(
                                    child: Text(
                                      widget.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: AppText.headline.copyWith(color: c.label),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        ...widget.actions,
                        if (widget.actions.isEmpty) const SizedBox(width: Gap.hit),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 子页面推入：prism 的卡片路由（iOS 式视差推入 + 边缘手势返回）。
Future<T?> pushPage<T>(BuildContext context, WidgetBuilder builder) => Navigator.of(context).push<T>(
  context.reduceMotion
      ? PageRouteBuilder<T>(
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (context, _, _) => builder(context),
        )
      : CardPageRoute<T>(builder: builder),
);

/// 底部抽屉（prism：吸附、拖拽跟手、速度阈值关闭）。
Future<T?> openSheet<T>(BuildContext context, WidgetBuilder builder) {
  if (!context.reduceMotion) return showSheet<T>(context: context, builder: builder);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭',
    transitionDuration: Duration.zero,
    pageBuilder: (ctx, _, _) => SafeArea(
      bottom: false,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
        child: Align(
          alignment: Alignment.bottomCenter,
          child: ClipRSuperellipse(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.sheet)),
            child: builder(ctx),
          ),
        ),
      ),
    ),
  );
}

Future<bool> confirmRemoval(BuildContext context, String action) async =>
    await openSheet<bool>(
      context,
      (ctx) => SheetBody(
        title: '$action？',
        child: Padding(
          padding: const EdgeInsets.all(Gap.x4),
          child: Row(
            children: [
              Expanded(
                child: MorphButton(
                  label: '取消',
                  tone: ButtonTone.secondary,
                  onPressed: () {
                    Navigator.of(ctx).pop(false);
                    return false;
                  },
                ),
              ),
              const SizedBox(width: Gap.x3),
              Expanded(
                child: MorphButton(
                  label: '确认清除',
                  glyph: G.trash,
                  tone: ButtonTone.danger,
                  onPressed: () {
                    Navigator.of(ctx).pop(true);
                    return false;
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    ) ??
    false;

/// 抽屉内容的统一外框：标题 + 关闭 + 内容。
class SheetBody extends StatelessWidget {
  const SheetBody({super.key, required this.title, required this.child, this.trailing});
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return ColoredBox(
      color: c.elev1,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(Gap.x5, Gap.x3, Gap.x2, Gap.x1),
              child: Row(
                children: [
                  Expanded(
                    child: Text(title, style: AppText.title.copyWith(color: c.label)),
                  ),
                  ?trailing,
                  Pressable(
                    onTap: () => Navigator.of(context).maybePop(),
                    semanticLabel: '关闭',
                    child: SizedBox.square(
                      dimension: Gap.hit,
                      child: Center(
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(color: c.elev2, shape: BoxShape.circle),
                          child: Center(child: GlyphIcon(G.close, size: 14, color: c.label2)),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Flexible(child: child),
          ],
        ),
      ),
    );
  }
}

// MARK: - Toaster

enum ToastKind { success, info, error }

class _Toast {
  _Toast(this.id, this.text, this.kind);
  final int id;
  final String text;
  final ToastKind kind;
}

class Toaster extends StatefulWidget {
  const Toaster({super.key, required this.child, this.bottomOffset = 0});
  final Widget child;
  final double bottomOffset; // 底栏高度，Toast 在其上方 12dp 弹出

  static ToasterState of(BuildContext context) => context.findAncestorStateOfType<ToasterState>()!;

  @override
  State<Toaster> createState() => ToasterState();
}

class ToasterState extends State<Toaster> {
  final _toasts = <_Toast>[];
  final _leaving = <int>{};
  final _timers = <int, Timer>{};
  var _seq = 0;

  void show(String text, {ToastKind kind = ToastKind.success}) {
    if (text.isEmpty) return;
    kind == ToastKind.error ? Haptic.reject() : Haptic.light();
    final t = _Toast(_seq++, text, kind);
    setState(() {
      _toasts.insert(0, t);
      while (_toasts.length > 3) {
        final id = _toasts.removeLast().id;
        _leaving.remove(id);
        _timers.remove(id)?.cancel();
      }
    });
    _timers[t.id] = Timer(const Duration(milliseconds: 2600), () => dismiss(t.id));
  }

  void dismiss(int id) {
    if (!mounted) return;
    _timers.remove(id)?.cancel();
    void remove() {
      if (!mounted) return;
      _timers.remove(id);
      _leaving.remove(id);
      setState(() => _toasts.removeWhere((e) => e.id == id));
    }

    if (context.reduceMotion || _leaving.contains(id)) {
      remove();
      return;
    }
    setState(() => _leaving.add(id));
    _timers[id] = Timer(Motion.base, remove);
  }

  @override
  void dispose() {
    for (final t in _timers.values) {
      t.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom =
        math.max(MediaQuery.viewInsetsOf(context).bottom, MediaQuery.paddingOf(context).bottom + widget.bottomOffset) + Gap.x3;
    return Stack(
      children: [
        widget.child,
        Positioned(
          left: Gap.page,
          right: Gap.page,
          bottom: bottom,
          child: IgnorePointer(
            ignoring: _toasts.isEmpty,
            child: SizedBox(
              height: 64 + 2 * 10,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: Alignment.bottomCenter,
                children: [
                  for (var i = _toasts.length - 1; i >= 0; i--)
                    AnimatedSlide(
                      key: ValueKey(_toasts[i].id),
                      duration: Motion.base,
                      curve: Motion.exit,
                      offset: _leaving.contains(_toasts[i].id) ? const Offset(0, .45) : Offset.zero,
                      child: AnimatedOpacity(
                        opacity: _leaving.contains(_toasts[i].id) ? 0 : 1,
                        duration: Motion.fast,
                        child: _ToastCard(toast: _toasts[i], depth: i, onDismiss: () => dismiss(_toasts[i].id)),
                      ),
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

class _ToastCard extends StatefulWidget {
  const _ToastCard({required this.toast, required this.depth, required this.onDismiss});
  final _Toast toast;
  final int depth;
  final VoidCallback onDismiss;
  @override
  State<_ToastCard> createState() => _ToastCardState();
}

class _ToastCardState extends State<_ToastCard> with TickerProviderStateMixin {
  late final AnimationController _in = AnimationController.unbounded(vsync: this, value: 0);
  late final AnimationController _depth = AnimationController.unbounded(vsync: this, value: 0);
  double _drag = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (context.reduceMotion) {
        _in.value = 1;
      } else {
        _in.animateWith(SpringSimulation(Motion.gentle, 0, 1, 0));
      }
    });
  }

  @override
  void didUpdateWidget(_ToastCard old) {
    super.didUpdateWidget(old);
    if (old.depth != widget.depth) {
      if (context.reduceMotion) {
        _depth.value = widget.depth.toDouble();
        return;
      }
      _depth.animateWith(SpringSimulation(Motion.smooth, _depth.value, widget.depth.toDouble(), 0));
    }
  }

  @override
  void dispose() {
    _in.dispose();
    _depth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (glyph, tint) = switch (widget.toast.kind) {
      ToastKind.success => (G.check, c.success),
      ToastKind.info => (G.info, c.accentText),
      ToastKind.error => (G.close, c.danger),
    };
    return AnimatedBuilder(
      animation: Listenable.merge([_in, _depth]),
      builder: (_, child) {
        final d = _depth.value;
        final appear = _in.value;
        return Transform.translate(
          offset: Offset(0, (1 - appear) * 80 - d * 10 + math.max(0, _drag)),
          child: Transform.scale(
            scale: (1 - d * 0.05) * (0.92 + 0.08 * appear.clamp(0.0, 1.2)),
            alignment: Alignment.topCenter,
            child: Opacity(opacity: (appear.clamp(0.0, 1.0) * (1 - d * 0.28)).clamp(0.0, 1.0), child: child),
          ),
        );
      },
      child: Semantics(
        liveRegion: true,
        child: GestureDetector(
          onVerticalDragUpdate: (e) => setState(() => _drag += e.delta.dy),
          onVerticalDragEnd: (e) {
            if (_drag > 36 || (e.primaryVelocity ?? 0) > 400) {
              widget.onDismiss();
            } else {
              setState(() => _drag = 0);
            }
          },
          child: Glass(
            radius: 22,
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x3),
              child: Row(
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    decoration: BoxDecoration(color: tint.withValues(alpha: 0.16), shape: BoxShape.circle),
                    child: Center(child: GlyphIcon(glyph, size: 15, color: tint)),
                  ),
                  const SizedBox(width: Gap.x3),
                  Expanded(
                    child: Text(
                      widget.toast.text,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.subhead.copyWith(color: c.label),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

extension ToastX on BuildContext {
  void toast(String text, {ToastKind kind = ToastKind.success}) => Toaster.of(this).show(text, kind: kind);
}

/// 设置齿轮：四个根页同一位置、同一图标、同一语义。
class SettingsAction extends StatelessWidget {
  const SettingsAction({super.key, required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => GlassIconButton(glyph: G.gear, label: '设置', onTap: onTap);
}

/// 键值行（说明文字左、数字右）。
class KeyValue extends StatelessWidget {
  const KeyValue(this.k, this.v, {super.key, this.vColor, this.strong = false});
  final String k;
  final String v;
  final Color? vColor;
  final bool strong;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Expanded(
            child: Text(
              k,
              style: AppText.subhead.copyWith(color: c.label2, fontWeight: FontWeight.w400),
            ),
          ),
          Text(
            v,
            style: AppText.num(
              strong ? 17 : 15,
              weight: strong ? FontWeight.w700 : FontWeight.w400,
            ).copyWith(color: vColor ?? c.label),
          ),
        ],
      ),
    );
  }
}

/// 大号金额：¥ 符号小一号，数字滚动。
class Money extends StatelessWidget {
  const Money(this.value, {super.key, this.size = 44, this.color, this.decimals});
  final double value;
  final double size;
  final Color? color;
  final int? decimals;
  @override
  Widget build(BuildContext context) {
    final col = color ?? context.c.label;
    final text = decimals != null ? value.toStringAsFixed(decimals!) : _fmt(value);
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Text(
          '¥',
          style: AppText.num(size * 0.52, weight: FontWeight.w600).copyWith(color: col),
        ),
        const SizedBox(width: 2),
        RollingNumber(text, style: AppText.num(size), color: col),
      ],
    );
  }

  static String _fmt(double v) => (v.roundToDouble() - v).abs() < 0.001 ? v.toStringAsFixed(0) : v.toStringAsFixed(1);
}

/// 指标块：标题 + 滚动数字 + 说明。
class Metric extends StatelessWidget {
  const Metric({super.key, required this.label, required this.value, this.unit, this.caption, this.color, this.glyph});
  final String label;
  final String value;
  final String? unit;
  final String? caption;
  final Color? color;
  final Glyph? glyph;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Inset(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (glyph != null) ...[GlyphIcon(glyph!, size: 14, color: c.label2), const SizedBox(width: 4)],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppText.caption.copyWith(color: c.label2),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                RollingNumber(value, style: AppText.num(24), color: color ?? c.label),
                if (unit != null) ...[const SizedBox(width: 3), Text(unit!, style: AppText.footnote.copyWith(color: c.label2))],
              ],
            ),
          ),
          if (caption != null) ...[
            const SizedBox(height: 2),
            Text(
              caption!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppText.footnote.copyWith(color: c.label3),
            ),
          ],
        ],
      ),
    );
  }
}
