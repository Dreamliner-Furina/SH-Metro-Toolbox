// 页面骨架：大标题随滚动错峰收拢进毛玻璃顶栏；右上角统一为「设置」玻璃按钮；子页左上统一返回。
// 紧凑确认弹窗（含向右滑动确认）与底部智能 Toast（自动避让抽屉与底栏，支持撤销动作）。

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
    this.floatingBottom,
    this.revealKey,
    this.maxWidth = LayoutToken.maxPage,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;
  final List<Widget> actions;
  final bool showBack;
  final double bottomInset;
  final Widget? header; // 标题下方的固定区域（如线路选择条）
  final Widget? floatingBottom; // 悬浮于底栏上方的操作条（如批量打卡状态条）
  final Object? revealKey;
  final double maxWidth;

  @override
  State<AppPage> createState() => _AppPageState();
}

class _AppPageState extends State<AppPage> {
  final _scroll = ScrollController();
  final _collapse = ValueNotifier<double>(0);
  bool _entering = true;

  // Recycled slivers should be visible immediately when scrolling back.
  Widget _item(int i) => Entrance(index: _entering ? i : 5, child: widget.children[i]);

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.offset.abs() > 16) _entering = false;
      _collapse.value = (_scroll.offset / 56).clamp(0.0, 1.0);
    });
  }

  @override
  void didUpdateWidget(AppPage old) {
    super.didUpdateWidget(old);
    if (widget.revealKey == null || old.revealKey == widget.revealKey) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _scroll.offset <= 0) return;
      if (context.reduceMotion || _scroll.offset > MediaQuery.sizeOf(context).height * 1.5) {
        _scroll.jumpTo(0);
      } else {
        _scroll.animateTo(0, duration: Motion.slow, curve: Motion.emphasized);
      }
    });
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
    final bottom = math.max(MediaQuery.paddingOf(context).bottom + widget.bottomInset, MediaQuery.viewInsetsOf(context).bottom);
    final barH = top + 56;
    final side = math.max(0.0, (MediaQuery.sizeOf(context).width - widget.maxWidth) / 2);
    return ColoredBox(
      color: c.canvas,
      child: Stack(
        children: [
          CustomScrollView(
            controller: _scroll,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
            slivers: [
              SliverToBoxAdapter(child: SizedBox(height: widget.showBack ? barH : top + 8)),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side + Gap.page, Gap.x1, side + (widget.showBack ? Gap.page : 68), Gap.x4),
                sliver: SliverToBoxAdapter(
                  child: ValueListenableBuilder<double>(
                    valueListenable: _collapse,
                    builder: (_, t, child) {
                      // 大标题在前 55% 滚动内淡出，避免与居中收拢标题同时出现重影。
                      final largeOpacity = (1 - t / 0.55).clamp(0.0, 1.0);
                      return Opacity(
                        opacity: largeOpacity,
                        child: Transform.scale(
                          alignment: Alignment.centerLeft,
                          scale: context.reduceMotion ? 1 : 1 - 0.05 * t,
                          child: child,
                        ),
                      );
                    },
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
                sliver: SliverList.list(children: [for (var i = 0; i < widget.children.length; i++) _item(i)]),
              ),
            ],
          ),
          // 顶栏：柔和无边渐隐遮罩 + 错峰收拢标题（无生硬横线、无硬切阴影，避免下方内容撞字）。
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: barH + 18,
            child: ValueListenableBuilder<double>(
              valueListenable: _collapse,
              builder: (_, t, _) {
                final smallOpacity = ((t - 0.52) / 0.48).clamp(0.0, 1.0);
                final scrimOpacity = (t * 1.1).clamp(0.0, 1.0);
                return Stack(
                  children: [
                    if (scrimOpacity > 0.01)
                      IgnorePointer(
                        child: Opacity(
                          opacity: scrimOpacity,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [c.canvas, c.canvas.withValues(alpha: 0.94), c.canvas.withValues(alpha: 0)],
                                stops: const [0, 0.72, 1],
                              ),
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),
                      ),
                    Positioned(
                      left: side + Gap.page - 2,
                      right: side + Gap.page - 2,
                      top: top + 4,
                      height: 48,
                      child: Row(
                        children: [
                          if (widget.showBack)
                            GlassIconButton(glyph: G.back, label: '返回', onTap: () => Navigator.of(context).maybePop())
                          else
                            const SizedBox(width: Gap.hit),
                          Expanded(
                            child: IgnorePointer(
                              ignoring: smallOpacity < 0.8,
                              child: GestureDetector(
                                onTap: () => context.reduceMotion
                                    ? _scroll.jumpTo(0)
                                    : _scroll.animateTo(0, duration: Motion.slow, curve: Motion.standard),
                                child: Opacity(
                                  opacity: smallOpacity,
                                  child: Transform.translate(
                                    offset: Offset(0, context.reduceMotion ? 0 : 6 * (1 - smallOpacity)),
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
                );
              },
            ),
          ),
          if (widget.floatingBottom != null)
            Positioned(left: side + Gap.page, right: side + Gap.page, bottom: bottom + Gap.x2, child: widget.floatingBottom!),
        ],
      ),
    );
  }
}

/// 子页面推入：prism 的卡片路由（iOS 式视差推入 + 边缘手势返回）。
Future<T?> pushPage<T>(BuildContext context, WidgetBuilder builder) {
  final toaster = Toaster.maybeOf(context);
  toaster?.pushOverlay(isModal: false);
  return Navigator.of(context)
      .push<T>(
        context.reduceMotion
            ? PageRouteBuilder<T>(
                transitionDuration: Duration.zero,
                reverseTransitionDuration: Duration.zero,
                pageBuilder: (context, _, _) => builder(context),
              )
            : CardPageRoute<T>(builder: builder),
      )
      .whenComplete(() => toaster?.popOverlay(isModal: false));
}

/// 底部抽屉（prism：吸附、拖拽跟手、速度阈值关闭），自动收起旧 Toast 防止穿模遮挡。
Future<T?> openSheet<T>(BuildContext context, WidgetBuilder builder) {
  final toaster = Toaster.maybeOf(context);
  toaster?.pushOverlay(isModal: true);
  final Future<T?> fut;
  if (!context.reduceMotion) {
    fut = showSheet<T>(context: context, builder: builder);
  } else {
    fut = showGeneralDialog<T>(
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
  return fut.whenComplete(() => toaster?.popOverlay(isModal: true));
}

/// 紧凑悬浮确认弹窗：按内容自适应高度，不再撑满半屏；采用「向右滑动确认」防误触。
Future<bool> confirmRemoval(BuildContext context, String action, {String? message, String confirmLabel = '滑动确认清除'}) async {
  final toaster = Toaster.maybeOf(context);
  toaster?.pushOverlay(isModal: true);
  final reduce = context.reduceMotion;
  final result = await showGeneralDialog<bool>(
    context: context,
    barrierDismissible: true,
    barrierLabel: '关闭',
    barrierColor: const Color(0x73000000),
    transitionDuration: reduce ? Duration.zero : const Duration(milliseconds: 260),
    transitionBuilder: (ctx, anim, _, child) {
      if (reduce) return child;
      final curved = CurvedAnimation(parent: anim, curve: Motion.emphasized, reverseCurve: Motion.exit);
      return FadeTransition(
        opacity: curved,
        child: SlideTransition(
          position: Tween<Offset>(begin: const Offset(0, 0.14), end: Offset.zero).animate(curved),
          child: child,
        ),
      );
    },
    pageBuilder: (ctx, _, _) {
      final c = ctx.c;
      return SafeArea(
        child: Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(Gap.x3, Gap.x4, Gap.x3, Gap.x3),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: DecoratedBox(
                decoration: ShapeDecoration(
                  color: c.elev1,
                  shape: squircle(Radii.sheet) as OutlinedBorder,
                  shadows: [
                    BoxShadow(
                      color: c.isDark ? const Color(0x77000000) : const Color(0x220E2238),
                      blurRadius: 28,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: ClipRSuperellipse(
                  borderRadius: BorderRadius.circular(Radii.sheet),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(Gap.x5, Gap.x4, Gap.x4, Gap.x4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Container(
                              width: 34,
                              height: 34,
                              decoration: ShapeDecoration(
                                color: c.danger.withValues(alpha: c.isDark ? 0.20 : 0.11),
                                shape: squircle(11) as OutlinedBorder,
                              ),
                              child: Center(child: GlyphIcon(G.trash, size: 18, color: c.danger)),
                            ),
                            const SizedBox(width: Gap.x3),
                            Expanded(
                              child: Text(
                                '$action？',
                                style: AppText.headline.copyWith(color: c.label),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Pressable(
                              onTap: () => Navigator.of(ctx).pop(false),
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
                        if (message != null && message.isNotEmpty) ...[
                          const SizedBox(height: Gap.x1),
                          Padding(
                            padding: const EdgeInsets.only(right: Gap.x2),
                            child: Text(message, style: AppText.footnote.copyWith(color: c.label2, height: 1.45)),
                          ),
                        ],
                        const SizedBox(height: Gap.x4),
                        SlideToConfirm(label: confirmLabel, onConfirmed: () => Navigator.of(ctx).pop(true)),
                        const SizedBox(height: Gap.x2),
                        MorphButton(
                          label: '取消',
                          tone: ButtonTone.secondary,
                          onPressed: () {
                            Navigator.of(ctx).pop(false);
                            return false;
                          },
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  ).whenComplete(() => toaster?.popOverlay(isModal: true));
  return result ?? false;
}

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

class ToastAction {
  const ToastAction({required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;
}

class _Toast {
  _Toast(this.id, this.text, this.kind, this.action);
  final int id;
  final String text;
  final ToastKind kind;
  final ToastAction? action;
}

class Toaster extends StatefulWidget {
  const Toaster({super.key, required this.child, this.bottomOffset = 0});
  final Widget child;
  final double bottomOffset; // 底栏高度，Toast 在其上方 12dp 弹出

  static ToasterState of(BuildContext context) => context.findAncestorStateOfType<ToasterState>()!;
  static ToasterState? maybeOf(BuildContext context) => context.findAncestorStateOfType<ToasterState>();

  @override
  State<Toaster> createState() => ToasterState();
}

class ToasterState extends State<Toaster> {
  final _toasts = <_Toast>[];
  final _leaving = <int>{};
  final _timers = <int, Timer>{};
  var _seq = 0;
  int _modalDepth = 0;
  int _subpageDepth = 0;

  void pushOverlay({required bool isModal}) {
    if (!mounted) return;
    if (isModal) {
      dismissAll();
      setState(() => _modalDepth++);
    } else {
      setState(() => _subpageDepth++);
    }
  }

  void popOverlay({required bool isModal}) {
    if (!mounted) return;
    setState(() {
      if (isModal) {
        _modalDepth = math.max(0, _modalDepth - 1);
      } else {
        _subpageDepth = math.max(0, _subpageDepth - 1);
      }
    });
  }

  void dismissAll() {
    if (!mounted || _toasts.isEmpty) return;
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    _leaving.clear();
    setState(_toasts.clear);
  }

  void show(String text, {ToastKind kind = ToastKind.success, ToastAction? action, Duration? duration}) {
    if (text.isEmpty) return;
    kind == ToastKind.error ? Haptic.reject() : Haptic.light();
    final t = _Toast(_seq++, text, kind, action);
    setState(() {
      _toasts.insert(0, t);
      while (_toasts.length > 3) {
        final id = _toasts.removeLast().id;
        _leaving.remove(id);
        _timers.remove(id)?.cancel();
      }
    });
    final ms = duration ?? (action != null ? const Duration(milliseconds: 4000) : const Duration(milliseconds: 2600));
    _timers[t.id] = Timer(ms, () => dismiss(t.id));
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
    final media = MediaQuery.of(context);
    final side = math.max(Gap.page, (media.size.width - LayoutToken.maxPage) / 2 + Gap.page);
    final useTop = _modalDepth > 0;
    final effectiveDock = _subpageDepth > 0 ? 0.0 : widget.bottomOffset;
    final bottom = math.max(media.viewInsets.bottom, media.padding.bottom + effectiveDock) + Gap.x3;
    final top = media.padding.top + Gap.x2;

    return Stack(
      children: [
        widget.child,
        Positioned(
          left: side,
          right: side,
          top: useTop ? top : null,
          bottom: useTop ? null : bottom,
          child: IgnorePointer(
            ignoring: _toasts.isEmpty,
            child: SizedBox(
              height: 64 + 2 * 10,
              child: Stack(
                clipBehavior: Clip.none,
                alignment: useTop ? Alignment.topCenter : Alignment.bottomCenter,
                children: [
                  for (var i = _toasts.length - 1; i >= 0; i--)
                    AnimatedSlide(
                      key: ValueKey(_toasts[i].id),
                      duration: Motion.base,
                      curve: Motion.exit,
                      offset: _leaving.contains(_toasts[i].id) ? Offset(0, useTop ? -.45 : .45) : Offset.zero,
                      child: AnimatedOpacity(
                        opacity: _leaving.contains(_toasts[i].id) ? 0 : 1,
                        duration: Motion.fast,
                        child: _ToastCard(toast: _toasts[i], depth: i, fromTop: useTop, onDismiss: () => dismiss(_toasts[i].id)),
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
  const _ToastCard({required this.toast, required this.depth, required this.fromTop, required this.onDismiss});
  final _Toast toast;
  final int depth;
  final bool fromTop;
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
    final action = widget.toast.action;
    final dir = widget.fromTop ? -1.0 : 1.0;
    return AnimatedBuilder(
      animation: Listenable.merge([_in, _depth]),
      builder: (_, child) {
        final d = _depth.value;
        final appear = _in.value;
        final dragDelta = widget.fromTop ? math.min(0.0, _drag) : math.max(0.0, _drag);
        return Transform.translate(
          offset: Offset(0, dir * ((1 - appear) * 72 - d * 10) + dragDelta),
          child: Transform.scale(
            scale: (1 - d * 0.05) * (0.92 + 0.08 * appear.clamp(0.0, 1.2)),
            alignment: widget.fromTop ? Alignment.bottomCenter : Alignment.topCenter,
            child: Opacity(opacity: (appear.clamp(0.0, 1.0) * (1 - d * 0.28)).clamp(0.0, 1.0), child: child),
          ),
        );
      },
      child: Semantics(
        liveRegion: true,
        child: GestureDetector(
          onVerticalDragUpdate: (e) => setState(() => _drag += e.delta.dy),
          onVerticalDragEnd: (e) {
            final v = e.primaryVelocity ?? 0;
            final dismissed = widget.fromTop ? (_drag < -32 || v < -360) : (_drag > 36 || v > 400);
            if (dismissed) {
              widget.onDismiss();
            } else {
              setState(() => _drag = 0);
            }
          },
          child: Glass(
            radius: 22,
            child: Container(
              constraints: const BoxConstraints(minHeight: 52),
              padding: const EdgeInsets.symmetric(horizontal: Gap.x4, vertical: Gap.x2),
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
                  if (action != null) ...[
                    const SizedBox(width: Gap.x2),
                    Pressable(
                      onTap: () {
                        action.onTap();
                        widget.onDismiss();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                        decoration: ShapeDecoration(color: c.accentSoft, shape: squircle(14) as OutlinedBorder),
                        child: Text(
                          action.label,
                          style: AppText.subhead.copyWith(color: c.accentText, fontWeight: FontWeight.w600),
                        ),
                      ),
                    ),
                  ],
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
  void toast(String text, {ToastKind kind = ToastKind.success, ToastAction? action, Duration? duration}) =>
      Toaster.of(this).show(text, kind: kind, action: action, duration: duration);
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
            style: AppText.num(strong ? 17 : 15, weight: strong ? FontWeight.w700 : FontWeight.w400).copyWith(color: vColor ?? c.label),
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
