"""生成 D-DIN 等宽数字衍生字体（SIL OFL 1.1 要求衍生字体改名）。
把 0-9 的字宽统一为原字体中最宽的数字，并把字形水平居中，让票价/里程/车号在滚动变化时不抖动。
用法：python3 tool/make_tabular_din.py
"""
from fontTools.ttLib import TTFont
from fontTools.pens.recordingPen import DecomposingRecordingPen
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.pens.transformPen import TransformPen

SRC = [("assets/fonts/d_din.ttf", "assets/fonts/d_din_tabular.ttf", "D-DIN Tabular", "Regular"),
       ("assets/fonts/d_din_bold.ttf", "assets/fonts/d_din_tabular_bold.ttf", "D-DIN Tabular", "Bold")]

for src, dst, family, style in SRC:
    f = TTFont(src)
    cmap = f.getBestCmap(); hmtx = f["hmtx"]; glyf = f["glyf"]
    names = [cmap[ord(c)] for c in "0123456789"]
    width = max(hmtx[n][0] for n in names)
    for n in names:
        adv, lsb = hmtx[n]
        shift = (width - adv) // 2
        if shift:
            rec = DecomposingRecordingPen(f.getGlyphSet()); f.getGlyphSet()[n].draw(rec)
            pen = TTGlyphPen(f.getGlyphSet()); rec.replay(TransformPen(pen, (1, 0, 0, 1, shift, 0)))
            glyf[n] = pen.glyph(); glyf[n].recalcBounds(glyf)
        hmtx[n] = (width, glyf[n].xMin if hasattr(glyf[n], "xMin") else lsb + shift)
    for rec in f["name"].names:
        if rec.nameID in (1, 16): rec.string = family
        elif rec.nameID == 4: rec.string = f"{family} {style}"
        elif rec.nameID == 6: rec.string = f"DDINTabular-{style}"
    f.save(dst)
    print(dst, "digits ->", width)
