// 交互控件：形变主按钮、次级按钮、步进器、线路选择条、开关 / 复选行、分段控件、站点字段。
// 所有可点控件热区 ≥ 48×48dp。

import 'dart:async';

import 'package:flutter/physics.dart';
import 'package:flutter/widgets.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

import '../design/glyphs.dart';
import '../design/tokens.dart';
import 'core.dart';

// MARK: - 形变主按钮：点击后按钮收缩成圆形对勾胶囊，再弹回原样

class MorphButton extends StatefulWidget {
  const MorphButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.glyph,
    this.successLabel,
    this.tone = ButtonTone.primary,
    this.expand = true,
  });

  final String label;
  final Glyph? glyph;
  final String? successLabel;

  /// 返回 false 表示操作未完成（不播放成功形变）。
  final FutureOr<bool?> Function()? onPressed;
  final ButtonTone tone;
  final bool expand;

  @override
  State<MorphButton> createState() => _MorphButtonState();
}

enum ButtonTone { primary, secondary, danger }

class _MorphButtonState extends State<MorphButton> with SingleTickerProviderStateMixin {
  bool _done = false;
  bool _busy = false;
  Timer? _reset;

  Future<void> _tap() async {
    if (_busy || _done) return;
    _busy = true;
    try {
      final r = await widget.onPressed?.call();
      if (!mounted || r == false) return;
    } finally {
      _busy = false;
    }
    Haptic.confirm();
    setState(() => _done = true);
    _reset?.cancel();
    _reset = Timer(const Duration(milliseconds: 1300), () {
      if (mounted) setState(() => _done = false);
    });
  }

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final (bg, fg) = switch (widget.tone) {
      ButtonTone.primary => (_done ? c.success : c.accent, _done ? onLineColor(c.success) : c.onAccent),
      ButtonTone.secondary => (_done ? c.success.withValues(alpha: 0.16) : c.elev2, _done ? c.success : c.label),
      ButtonTone.danger => (c.danger.withValues(alpha: c.isDark ? 0.18 : 0.10), c.danger),
    };
    final dur = context.reduceMotion ? Duration.zero : const Duration(milliseconds: 460);
    const curve = Motion.standard;
    final content = AnimatedSwitcher(
      duration: context.reduceMotion ? Duration.zero : Motion.base,
      switchInCurve: Motion.emphasized,
      transitionBuilder: (child, a) => FadeTransition(
        opacity: a,
        child: ScaleTransition(scale: Tween(begin: 0.6, end: 1.0).animate(a), child: child),
      ),
      child: _done
          ? Row(
              key: const ValueKey('ok'),
              mainAxisSize: MainAxisSize.min,
              children: [
                GlyphIcon(G.check, size: 20, color: fg),
                if (widget.successLabel != null) ...[
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      widget.successLabel!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.bodyStrong.copyWith(color: fg),
                    ),
                  ),
                ],
              ],
            )
          : Row(
              key: const ValueKey('idle'),
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.glyph != null) ...[GlyphIcon(widget.glyph!, size: 20, color: fg), const SizedBox(width: 8)],
                Flexible(
                  child: Text(
                    widget.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppText.bodyStrong.copyWith(color: fg),
                  ),
                ),
              ],
            ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final full = widget.expand && box.hasBoundedWidth ? box.maxWidth : null;
        final collapsed = _done && widget.successLabel == null;
        return Align(
          alignment: Alignment.center,
          child: Pressable(
            onTap: widget.onPressed == null ? null : _tap,
            child: AnimatedContainer(
              duration: dur,
              curve: curve,
              height: 52,
              width: collapsed ? 52 : full,
              padding: EdgeInsets.symmetric(horizontal: collapsed ? 0 : 12),
              decoration: ShapeDecoration(color: bg, shape: squircle(collapsed ? 26 : Radii.button) as OutlinedBorder),
              alignment: Alignment.center,
              child: content,
            ),
          ),
        );
      },
    );
  }
}

/// 紧凑胶囊按钮（行内操作，如「+1 同路线」「全选本线」）。
class PillButton extends StatelessWidget {
  const PillButton({super.key, required this.label, this.glyph, required this.onTap, this.tone = ButtonTone.secondary, this.color});
  final String label;
  final Glyph? glyph;
  final VoidCallback? onTap;
  final ButtonTone tone;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final fg = color ?? (tone == ButtonTone.danger ? c.danger : (tone == ButtonTone.primary ? c.onAccent : c.accentText));
    final bg = tone == ButtonTone.primary ? c.accent : (tone == ButtonTone.danger ? c.danger.withValues(alpha: 0.12) : c.accentSoft);
    return Pressable(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: Gap.hit),
        child: Center(
          widthFactor: 1,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: ShapeDecoration(color: bg, shape: squircle(18) as OutlinedBorder),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (glyph != null) ...[GlyphIcon(glyph!, size: 17, color: fg), const SizedBox(width: 6)],
                Text(
                  label,
                  style: AppText.subhead.copyWith(color: fg, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// MARK: - 步进器（48dp 圆形按钮，长按连发，到边界禁用并给拒绝触感）

class Stepper extends StatefulWidget {
  const Stepper({super.key, required this.onChanged, required this.canDec, required this.canInc});
  final ValueChanged<int> onChanged;
  final bool canDec;
  final bool canInc;
  @override
  State<Stepper> createState() => _StepperState();
}

class _StepperState extends State<Stepper> {
  Timer? _repeat;

  void _start(int d) {
    _repeat?.cancel();
    _repeat = Timer.periodic(const Duration(milliseconds: 140), (_) {
      if ((d < 0 && !widget.canDec) || (d > 0 && !widget.canInc)) {
        Haptic.reject();
        _repeat?.cancel();
        return;
      }
      Haptic.tap();
      widget.onChanged(d);
    });
  }

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  Widget _btn(Glyph g, int d, bool enabled, String label) {
    final c = context.c;
    return GestureDetector(
      onLongPressStart: enabled ? (_) => _start(d) : null,
      onLongPressEnd: (_) => _repeat?.cancel(),
      onLongPressCancel: () => _repeat?.cancel(),
      child: Pressable(
        onTap: enabled ? () => widget.onChanged(d) : null,
        semanticLabel: label,
        scale: 0.88,
        child: SizedBox.square(
          dimension: Gap.hit,
          child: Center(
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: c.elev2, shape: BoxShape.circle),
              child: Center(child: GlyphIcon(g, size: 18, color: c.label)),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [_btn(G.minus, -1, widget.canDec, '减少'), _btn(G.plus, 1, widget.canInc, '增加')]);
}

// MARK: - 线路选择条：横向滚动，选中项弹簧放大 + 外圈，底部细进度

class LineChipItem {
  const LineChipItem({required this.id, required this.label, required this.color, this.progress});
  final int id;
  final String label;
  final Color color;
  final double? progress;
  double get width => label.length > 2 ? 64 : 48;
}

class LineChipBar extends StatefulWidget {
  const LineChipBar({
    super.key,
    required this.items,
    required this.selected,
    required this.onTap,
    this.multi = false,
    this.padding = const EdgeInsets.symmetric(horizontal: Gap.page),
  });
  final List<LineChipItem> items;
  final Set<int> selected;
  final ValueChanged<int> onTap;
  final bool multi;
  final EdgeInsets padding;

  @override
  State<LineChipBar> createState() => _LineChipBarState();
}

class _LineChipBarState extends State<LineChipBar> {
  final _scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    _reveal(animate: false);
  }

  @override
  void didUpdateWidget(LineChipBar old) {
    super.didUpdateWidget(old);
    if (widget.selected.difference(old.selected).isNotEmpty) _reveal();
  }

  void _reveal({bool animate = true}) {
    if (widget.multi || widget.selected.isEmpty) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || widget.selected.isEmpty) return;
      double x = widget.padding.left;
      for (final item in widget.items) {
        if (widget.selected.contains(item.id)) {
          final pos = _scroll.position;
          final target = (x + item.width / 2 - pos.viewportDimension / 2).clamp(0.0, pos.maxScrollExtent);
          if (animate && !context.reduceMotion) {
            _scroll.animateTo(target, duration: Motion.slow, curve: Motion.standard);
          } else {
            _scroll.jumpTo(target);
          }
          break;
        }
        x += item.width + 2;
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    return SizedBox(
      height: items.any((e) => e.progress != null) ? 62 : 52,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        controller: _scroll,
        padding: widget.padding,
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 2),
        itemBuilder: (context, i) =>
            _LineChip(item: items[i], selected: widget.selected.contains(items[i].id), onTap: () => widget.onTap(items[i].id)),
      ),
    );
  }
}

class _LineChip extends StatelessWidget {
  const _LineChip({required this.item, required this.selected, required this.onTap});
  final LineChipItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final dur = context.reduceMotion ? Duration.zero : const Duration(milliseconds: 380);
    final curve = Motion.springCurve(Motion.bouncy);
    return Pressable(
      onTap: onTap,
      scale: 0.9,
      semanticLabel: '${int.tryParse(item.label) == null ? item.label : '${item.label}号线'}${selected ? '，已选' : ''}',
      child: SizedBox(
        width: item.width,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            AnimatedContainer(
              duration: dur,
              curve: curve,
              padding: const EdgeInsets.all(2.5),
              decoration: ShapeDecoration(
                shape: RoundedSuperellipseBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(color: selected ? item.color : const Color(0x00000000), width: 2),
                ),
              ),
              child: AnimatedScale(
                duration: dur,
                curve: curve,
                scale: selected ? 1.0 : 0.86,
                child: AnimatedOpacity(
                  duration: dur,
                  opacity: selected ? 1 : 0.94,
                  child: LineBadge(label: item.label, color: item.color, size: LineBadgeSize.large),
                ),
              ),
            ),
            if (item.progress != null) ...[
              const SizedBox(height: 5),
              SizedBox(
                width: 26,
                child: ProgressTrack(value: item.progress!, color: lineTextTone(item.color, c), height: 3),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// MARK: - 设置行：开关 / 复选 / 导航

class ToggleRow extends StatelessWidget {
  const ToggleRow({super.key, required this.title, this.subtitle, required this.value, required this.onChanged, this.glyph});
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;
  final Glyph? glyph;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Pressable(
      onTap: () => onChanged(!value),
      scale: 0.99,
      elastic: false,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(
          children: [
            if (glyph != null) ...[GlyphIcon(glyph!, size: 20, color: c.label2), const SizedBox(width: Gap.x3)],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: AppText.body.copyWith(color: c.label)),
                  if (subtitle != null) Text(subtitle!, style: AppText.footnote.copyWith(color: c.label2)),
                ],
              ),
            ),
            prism.Switch(value: value, onChanged: onChanged),
          ],
        ),
      ),
    );
  }
}

class NavRow extends StatelessWidget {
  const NavRow({super.key, required this.title, this.subtitle, required this.onTap, this.glyph, this.trailing, this.tint});
  final String title;
  final String? subtitle;
  final VoidCallback onTap;
  final Glyph? glyph;
  final Widget? trailing;
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Pressable(
      onTap: onTap,
      scale: 0.985,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Row(
          children: [
            if (glyph != null) ...[
              Container(
                width: 32,
                height: 32,
                decoration: ShapeDecoration(
                  color: (tint ?? c.accent).withValues(alpha: c.isDark ? 0.22 : 0.12),
                  shape: squircle(9) as OutlinedBorder,
                ),
                child: Center(child: GlyphIcon(glyph!, size: 18, color: tint ?? c.accentText)),
              ),
              const SizedBox(width: Gap.x3),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: AppText.body.copyWith(color: c.label)),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.footnote.copyWith(color: c.label2),
                    ),
                ],
              ),
            ),
            ?trailing,
            const SizedBox(width: Gap.x1),
            GlyphIcon(G.chevron, size: 16, color: c.label3),
          ],
        ),
      ),
    );
  }
}

class CheckRow extends StatelessWidget {
  const CheckRow({super.key, required this.label, required this.value, required this.onChanged});
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) => Pressable(
    onTap: () => onChanged(!value),
    scale: 0.98,
    elastic: false,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: Gap.hit),
      child: Row(
        children: [
          prism.Checkbox(value: value, onChanged: (v) => onChanged(v ?? false)),
          const SizedBox(width: Gap.x2),
          Expanded(
            child: Text(label, style: AppText.body.copyWith(color: context.c.label)),
          ),
        ],
      ),
    ),
  );
}

/// 单一滑块：拖动时直接追随手指，松开按速度吸附。
class Segmented<T> extends StatefulWidget {
  const Segmented({super.key, required this.segments, required this.value, required this.onChanged});
  final List<(T, String)> segments;
  final T value;
  final ValueChanged<T> onChanged;
  @override
  State<Segmented<T>> createState() => _SegmentedState<T>();
}

class _SegmentedState<T> extends State<Segmented<T>> with SingleTickerProviderStateMixin {
  int get index => widget.segments.indexWhere((v) => v.$1 == widget.value).clamp(0, widget.segments.length - 1);
  late final _position = AnimationController.unbounded(vsync: this, value: index.toDouble());
  bool dragging = false;

  void snap(int i, [double velocity = 0]) {
    if (context.reduceMotion) {
      _position.value = i.toDouble();
      return;
    }
    _position.animateWith(SpringSimulation(Motion.snappy, _position.value, i.toDouble(), velocity));
  }

  void select(int i) {
    dragging = false;
    if (index != i) {
      Haptic.tap();
      widget.onChanged(widget.segments[i].$1);
    }
    snap(i);
  }

  @override
  void didUpdateWidget(Segmented<T> old) {
    super.didUpdateWidget(old);
    if (!dragging && (widget.value != old.value || widget.segments.length != old.segments.length)) snap(index);
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final n = widget.segments.length;
    return Container(
      height: Gap.hit,
      padding: const EdgeInsets.all(4),
      decoration: ShapeDecoration(color: c.track, shape: squircle(Radii.button)),
      child: LayoutBuilder(
        builder: (_, box) {
          final w = box.maxWidth / n;
          return GestureDetector(
            onHorizontalDragStart: (_) {
              dragging = true;
              _position.stop();
            },
            onHorizontalDragUpdate: (d) => _position.value = (_position.value + d.delta.dx / w).clamp(0.0, n - 1.0),
            onHorizontalDragCancel: () {
              dragging = false;
              snap(index);
            },
            onHorizontalDragEnd: (d) => select((_position.value + (d.primaryVelocity ?? 0) / w * .08).round().clamp(0, n - 1)),
            child: Stack(
              fit: StackFit.expand,
              children: [
                AnimatedBuilder(
                  animation: _position,
                  builder: (_, child) =>
                      Positioned(left: w * _position.value.clamp(0.0, n - 1.0), top: 0, bottom: 0, width: w, child: child!),
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: c.selectedSurface,
                      shape: squircle(Radii.chip),
                      shadows: [BoxShadow(color: c.shadow, offset: const Offset(0, 2), blurRadius: 6)],
                    ),
                  ),
                ),
                Row(
                  children: [
                    for (final (i, item) in widget.segments.indexed)
                      Expanded(
                        child: Semantics(
                          selected: i == index,
                          child: Pressable(
                            onTap: () => select(i),
                            elastic: false,
                            haptic: false,
                            child: Center(
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 4),
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: Text(item.$2, style: AppText.bodyStrong.copyWith(color: i == index ? c.label : c.label2)),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

// MARK: - 起止站字段 + 交换按钮（交换时站名交叉滑动）

class StationPair extends StatelessWidget {
  const StationPair({
    super.key,
    required this.origin,
    required this.dest,
    required this.onPickOrigin,
    required this.onPickDest,
    required this.onSwap,
  });
  final String origin;
  final String dest;
  final VoidCallback onPickOrigin;
  final VoidCallback onPickDest;
  final VoidCallback onSwap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    Widget field(String caption, String name, VoidCallback onTap, Color dot) => Pressable(
      onTap: onTap,
      semanticLabel: caption,
      scale: 0.985,
      child: Container(
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.fromLTRB(Gap.x3, Gap.x2, 60, Gap.x2),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: Gap.x3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  AnimatedSwitcher(
                    duration: context.reduceMotion ? Duration.zero : const Duration(milliseconds: 320),
                    switchInCurve: Motion.emphasized,
                    transitionBuilder: (child, a) => FadeTransition(
                      opacity: a,
                      child: SlideTransition(
                        position: Tween(begin: Offset(0, caption == '出发站' ? .55 : -.55), end: Offset.zero).animate(a),
                        child: child,
                      ),
                    ),
                    layoutBuilder: (cur, prev) => Stack(alignment: Alignment.centerLeft, children: [...prev, ?cur]),
                    child: Text(
                      name,
                      key: ValueKey(name),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppText.station.copyWith(color: c.label),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    return AppCard(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: Stack(
        alignment: Alignment.centerRight,
        children: [
          Positioned(left: 15, top: 26, bottom: 26, width: 2, child: ColoredBox(color: c.separator)),
          Column(
            children: [
              field('出发站', origin, onPickOrigin, c.success),
              Padding(
                padding: const EdgeInsets.only(left: 32, right: 64),
                child: Container(height: 0.5, color: c.separator),
              ),
              field('到达站', dest, onPickDest, c.danger),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: Gap.x2),
            child: _SwapButton(onTap: onSwap),
          ),
        ],
      ),
    );
  }
}

class _SwapButton extends StatefulWidget {
  const _SwapButton({required this.onTap});
  final VoidCallback onTap;
  @override
  State<_SwapButton> createState() => _SwapButtonState();
}

class _SwapButtonState extends State<_SwapButton> with SingleTickerProviderStateMixin {
  late final AnimationController _r = AnimationController.unbounded(vsync: this);
  double _turns = 0;

  @override
  void dispose() {
    _r.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Pressable(
      semanticLabel: '交换起止站',
      scale: 0.86,
      onTap: () {
        _turns += 0.5;
        if (context.reduceMotion) {
          _r.value = _turns;
        } else {
          _r.animateWith(SpringSimulation(Motion.bouncy, _r.value, _turns, 0));
        }
        widget.onTap();
      },
      child: SizedBox.square(
        dimension: Gap.hit,
        child: Center(
          child: Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: c.elev1,
              shape: BoxShape.circle,
              boxShadow: [BoxShadow(color: c.shadow, blurRadius: 6, offset: const Offset(0, 2))],
            ),
            child: AnimatedBuilder(
              animation: _r,
              builder: (_, child) => Transform.rotate(angle: _r.value * 3.14159265, child: child),
              child: Center(child: GlyphIcon(G.swap, size: 18, color: c.accentText)),
            ),
          ),
        ),
      ),
    );
  }
}

/// 单行文本输入（prism TextField，置于 elev2 底板）。
class InputBox extends StatelessWidget {
  const InputBox({super.key, required this.controller, this.hint, this.keyboardType, this.onChanged, this.maxLines = 1});
  final TextEditingController controller;
  final String? hint;
  final TextInputType? keyboardType;
  final ValueChanged<String>? onChanged;
  final int maxLines;

  @override
  Widget build(BuildContext context) => Inset(
    padding: const EdgeInsets.symmetric(horizontal: Gap.x3, vertical: Gap.x1),
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: Gap.hit),
      child: Center(
        child: prism.TextField(
          controller: controller,
          keyboardType: keyboardType,
          onChanged: onChanged,
          maxLines: maxLines,
          style: AppText.body.copyWith(color: context.c.label),
          decoration: prism.InputDecoration(hintText: hint),
        ),
      ),
    ),
  );
}
