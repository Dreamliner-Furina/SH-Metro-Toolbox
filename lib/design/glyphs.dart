// 图标：基于 prism_ui 的描边字形引擎（24×24 画板，1.8 线宽），与组件内置图标同一笔触。
// 每个图标语义唯一，跨页面不「变脸」。

import 'package:prism_ui/icons/glyph.dart';

export 'package:prism_ui/icons/glyph.dart' show Glyph;
export 'package:prism_ui/icons/glyph_icon.dart' show GlyphIcon;

abstract final class G {
  static const home = Glyph([
    GlyphPath('M4 10.5 L12 4 L20 10.5 V19 a1.5 1.5 0 0 1 -1.5 1.5 H5.5 A1.5 1.5 0 0 1 4 19 Z'),
    GlyphPath('M9.5 20.5 V14.5 H14.5 V20.5', role: GlyphRole.detail),
  ]);
  static const fare = Glyph([
    GlyphBox(3.5, 6, 20.5, 18, 3),
    GlyphPath('M9 9 L12 12.2 L15 9 M12 12.2 V15.5 M9.6 12.6 H14.4', role: GlyphRole.detail),
  ]);
  static const map = Glyph([
    GlyphPath('M4 6.5 L9 4.5 L15 6.5 L20 4.5 V17.5 L15 19.5 L9 17.5 L4 19.5 Z'),
    GlyphPath('M9 4.5 V17.5 M15 6.5 V19.5', role: GlyphRole.detail),
  ]);
  static const train = Glyph([
    GlyphBox(6, 3.5, 18, 17, 4),
    GlyphPath('M6 10.5 H18 M9.5 14 H9.6 M14.4 14 H14.5', role: GlyphRole.detail),
    GlyphPath('M9 17 L7 20.5 M15 17 L17 20.5', role: GlyphRole.line),
  ]);
  static const gear = Glyph([
    GlyphCircle(12, 12, 3),
    GlyphPath(
        'M12 3.5 L13.6 5.6 L16.2 5 L16.8 7.6 L19.3 8.6 L18.4 11.1 L20 13.2 L17.9 14.8 L18 17.5 L15.3 17.6 L14 20 L12 18.4 L10 20 L8.7 17.6 L6 17.5 L6.1 14.8 L4 13.2 L5.6 11.1 L4.7 8.6 L7.2 7.6 L7.8 5 L10.4 5.6 Z'),
  ]);
  static const swap = Glyph([
    GlyphPath('M7 4.5 V19.5 M3.8 7.7 L7 4.5 L10.2 7.7', role: GlyphRole.line),
    GlyphPath('M17 19.5 V4.5 M13.8 16.3 L17 19.5 L20.2 16.3', role: GlyphRole.line),
  ]);
  static const plus = Glyph([GlyphPath('M12 5 V19 M5 12 H19', role: GlyphRole.line)]);
  static const minus = Glyph([GlyphPath('M5 12 H19', role: GlyphRole.line)]);
  static const check = Glyph([GlyphPath('M5 12.5 L10 17.5 L19 7', role: GlyphRole.line)]);
  static const close = Glyph([GlyphPath('M6 6 L18 18 M18 6 L6 18', role: GlyphRole.line)]);
  static const chevron = Glyph([GlyphPath('M9 5.5 L15.5 12 L9 18.5', role: GlyphRole.line)], matchTextDirection: true);
  static const back = Glyph([GlyphPath('M15 5.5 L8.5 12 L15 18.5', role: GlyphRole.line)], matchTextDirection: true);
  static const chevronDown = Glyph([GlyphPath('M5.5 9 L12 15.5 L18.5 9', role: GlyphRole.line)]);
  static const search = Glyph([GlyphCircle(10.5, 10.5, 6), GlyphPath('M15 15 L20 20', role: GlyphRole.line)]);
  static const info = Glyph([GlyphCircle(12, 12, 8.5), GlyphPath('M12 11 V16.5 M12 7.6 V7.7', role: GlyphRole.detail)]);
  static const edit = Glyph([
    GlyphPath('M5 19 L5.8 15.4 L15.6 5.6 a1.9 1.9 0 0 1 2.8 2.8 L8.6 18.2 Z'),
    GlyphPath('M13.8 7.4 L16.6 10.2', role: GlyphRole.detail),
  ]);
  static const trash = Glyph([
    GlyphPath('M4.5 7 H19.5 M9.5 7 V4.8 H14.5 V7'),
    GlyphPath('M6.5 7 L7.4 19.2 a1.5 1.5 0 0 0 1.5 1.3 H15.1 a1.5 1.5 0 0 0 1.5 -1.3 L17.5 7'),
  ]);
  static const export = Glyph([
    GlyphPath('M12 15 V3.8 M7.8 8 L12 3.8 L16.2 8', role: GlyphRole.line),
    GlyphPath('M5 12.5 V18.5 a2 2 0 0 0 2 2 H17 a2 2 0 0 0 2 -2 V12.5'),
  ]);
  static const import_ = Glyph([
    GlyphPath('M12 3.8 V15 M7.8 10.8 L12 15 L16.2 10.8', role: GlyphRole.line),
    GlyphPath('M5 12.5 V18.5 a2 2 0 0 0 2 2 H17 a2 2 0 0 0 2 -2 V12.5'),
  ]);
  static const bus = Glyph([
    GlyphBox(5, 4, 19, 17.5, 3),
    GlyphPath('M5 12 H19 M8.5 15 H8.6 M15.4 15 H15.5', role: GlyphRole.detail),
    GlyphPath('M8 17.5 V20 M16 17.5 V20', role: GlyphRole.line),
  ]);
  static const chart = Glyph([
    GlyphPath('M5 20 V12 M10 20 V6 M15 20 V10 M20 20 V4', role: GlyphRole.line),
  ]);
  static const archive = Glyph([
    GlyphBox(4, 4.5, 20, 9, 2),
    GlyphPath('M5.5 9 V18 a2 2 0 0 0 2 2 H16.5 a2 2 0 0 0 2 -2 V9 M10 13 H14', role: GlyphRole.detail),
  ]);
  static const calendar = Glyph([
    GlyphBox(4, 5.5, 20, 20, 3),
    GlyphPath('M4 10 H20 M8.5 3.5 V7 M15.5 3.5 V7', role: GlyphRole.detail),
  ]);
  static const route = Glyph([
    GlyphCircle(6.5, 6.5, 2.5),
    GlyphCircle(17.5, 17.5, 2.5),
    GlyphPath('M9 6.5 H15 a3 3 0 0 1 0 6 H9 a3 3 0 0 0 0 6 H15', role: GlyphRole.detail),
  ]);
  static const sync = Glyph([
    GlyphPath('M19 11 A7 7 0 0 0 6.4 7.2 M5 4.5 V8 H8.5', role: GlyphRole.line),
    GlyphPath('M5 13 A7 7 0 0 0 17.6 16.8 M19 19.5 V16 H15.5', role: GlyphRole.line),
  ]);
  static const sparkle = Glyph([
    GlyphPath('M12 3.5 L13.8 10.2 L20.5 12 L13.8 13.8 L12 20.5 L10.2 13.8 L3.5 12 L10.2 10.2 Z'),
  ]);
  static const repeat = Glyph([
    GlyphPath('M4.5 12 V10 a3 3 0 0 1 3 -3 H18 M15 4 L18 7 L15 10', role: GlyphRole.line),
    GlyphPath('M19.5 12 V14 a3 3 0 0 1 -3 3 H6 M9 20 L6 17 L9 14', role: GlyphRole.line),
  ]);
  static const flag = Glyph([GlyphPath('M6 20.5 V4 M6 4.5 H17 L14.5 8.5 L17 12.5 H6', role: GlyphRole.line)]);
  static const circle = Glyph([GlyphCircle(12, 12, 7)]);
  static const dot = Glyph([GlyphCircle(12, 12, 4, solid: true)]);
  static const expand = Glyph([
    GlyphPath('M15 4.5 H19.5 V9 M9 19.5 H4.5 V15', role: GlyphRole.line),
    GlyphPath('M19.5 4.5 L14 10 M4.5 19.5 L10 14', role: GlyphRole.line),
  ]);
  static const arrowRight = Glyph([GlyphPath('M5 12 H19 M13.5 6.5 L19 12 L13.5 17.5', role: GlyphRole.line)], matchTextDirection: true);
  static const copy = Glyph([
    GlyphBox(8.5, 8.5, 19.5, 19.5, 2.5),
    GlyphPath('M15.5 8.5 V6.5 a2 2 0 0 0 -2 -2 H6.5 a2 2 0 0 0 -2 2 V13.5 a2 2 0 0 0 2 2 H8.5', role: GlyphRole.detail),
  ]);
}
