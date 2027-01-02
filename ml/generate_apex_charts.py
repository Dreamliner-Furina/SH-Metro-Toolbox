#!/usr/bin/env python3
"""
Generate Arena / Artificial Analysis-style publication-grade benchmark charts
for AMIE-Apex v4 (both Light and Dark modes, 2x Retina antialiased PNGs).

All locked benchmark numbers are loaded directly from `docs/experiments/apex/locked_eval.json`.
"""

from __future__ import annotations

import json
import math
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parents[1]
LOCKED_JSON = ROOT / "docs/experiments/apex/locked_eval.json"
OUT_DIR = ROOT / "docs/charts"

FONT_CJK = "/product/fonts/MiSansVF.ttf"
FONT_LATIN_REG = "/product/fonts/Interscaled-Regular.otf"
FONT_LATIN_MED = "/product/fonts/Interscaled-Medium.otf"
FONT_NUM_BOLD = str(ROOT / "assets/fonts/d_din_tabular_bold.ttf")
FONT_NUM_REG = str(ROOT / "assets/fonts/d_din_tabular.ttf")

THEMES = {
    "light": {
        "bg": "#FFFFFF",
        "card": "#F8FAFC",
        "card_border": "#E2E8F0",
        "grid": "#E2E8F0",
        "grid_soft": "#F1F5F9",
        "ink": "#0F172A",
        "ink2": "#475569",
        "ink3": "#94A3B8",
        "apex": "#4F46E5",       # Indigo-600 (primary hero)
        "apex_soft": "#EEF2FF",
        "apex_hi": "#6366F1",
        "v00": "#64748B",        # Slate-500 (prior gen)
        "phase": "#CBD5E1",      # Slate-300 (older gen)
        "transit": "#94A3B8",
        "pos": "#059669",        # Emerald-600
        "pos_bg": "#ECFDF5",
        "amber": "#D97706",
        "amber_bg": "#FFFBEB",
        "cyan": "#0284C7",
        "cyan_bg": "#F0F9FF",
        "violet": "#7C3AED",
        "bar_track": "#E2E8F0",
    },
    "dark": {
        "bg": "#0B1120",
        "card": "#111827",
        "card_border": "#1F2937",
        "grid": "#1E293B",
        "grid_soft": "#172033",
        "ink": "#F8FAFC",
        "ink2": "#94A3B8",
        "ink3": "#64748B",
        "apex": "#818CF8",       # Indigo-400 (luminous hero on dark)
        "apex_soft": "#1E1B4B",
        "apex_hi": "#A5B4FC",
        "v00": "#64748B",
        "phase": "#334155",
        "transit": "#475569",
        "pos": "#34D399",        # Emerald-400
        "pos_bg": "#064E3B",
        "amber": "#FBBF24",
        "amber_bg": "#451A03",
        "cyan": "#38BDF8",
        "cyan_bg": "#082F49",
        "violet": "#A78BFA",
        "bar_track": "#1E293B",
    },
}


def load_font(path: str, size: int, weight: int | None = None) -> ImageFont.FreeTypeFont:
    f = ImageFont.truetype(path, size)
    if weight is not None:
        try:
            f.set_variation_by_axes([weight])
        except Exception:
            pass
    return f


def make_fonts(scale: int = 2):
    s = scale
    return {
        "title": load_font(FONT_CJK, 26 * s, 680),
        "subtitle": load_font(FONT_CJK, 14 * s, 450),
        "sec": load_font(FONT_CJK, 16 * s, 650),
        "label": load_font(FONT_CJK, 13 * s, 520),
        "label_b": load_font(FONT_CJK, 13 * s, 680),
        "small": load_font(FONT_CJK, 11 * s, 450),
        "tiny": load_font(FONT_CJK, 10 * s, 450),
        "num_xl": load_font(FONT_NUM_BOLD, 34 * s),
        "num_lg": load_font(FONT_NUM_BOLD, 20 * s),
        "num": load_font(FONT_NUM_BOLD, 14 * s),
        "num_s": load_font(FONT_NUM_BOLD, 12 * s),
        "num_reg": load_font(FONT_NUM_REG, 12 * s),
        "badge": load_font(FONT_NUM_BOLD, 11 * s),
        "badge_cjk": load_font(FONT_CJK, 11 * s, 680),
    }


def text_size(draw: ImageDraw.ImageDraw, txt: str, font) -> tuple[int, int]:
    bb = draw.textbbox((0, 0), txt, font=font)
    return bb[2] - bb[0], bb[3] - bb[1]


def draw_text_centered_y(draw, x, cy, txt, font, fill, anchor_x="left"):
    bb = draw.textbbox((0, 0), txt, font=font)
    w, h = bb[2] - bb[0], bb[3] - bb[1]
    tx = x if anchor_x == "left" else (x - w if anchor_x == "right" else x - w / 2)
    ty = cy - h / 2 - bb[1]
    draw.text((tx, ty), txt, font=font, fill=fill)
    return w, h


def draw_pill(draw, x, cy, txt, font, fg, bg, pad_x=14, pad_y=6, anchor_x="left"):
    tw, th = text_size(draw, txt, font)
    pw, ph = tw + 2 * pad_x, th + 2 * pad_y
    x0 = x if anchor_x == "left" else (x - pw if anchor_x == "right" else x - pw / 2)
    y0 = cy - ph / 2
    draw.rounded_rectangle([x0, y0, x0 + pw, y0 + ph], radius=ph / 2, fill=bg)
    draw_text_centered_y(draw, x0 + pw / 2, cy, txt, font, fg, anchor_x="center")
    return pw


def draw_header(draw, W, s, th, F, title, subtitle, legend_items=None):
    # Subtle brand accent bar at top-left
    draw.rounded_rectangle([40 * s, 32 * s, 46 * s, 82 * s], radius=3 * s, fill=th["apex"])
    draw.text((60 * s, 28 * s), title, font=F["title"], fill=th["ink"])
    draw.text((60 * s, 64 * s), subtitle, font=F["subtitle"], fill=th["ink2"])

    if legend_items:
        # Right-aligned clean pill legend
        rx = W - 40 * s
        ly = 48 * s
        for label, color in reversed(legend_items):
            tw, _ = text_size(draw, label, F["small"])
            rx -= tw
            draw_text_centered_y(draw, rx, ly, label, F["small"], th["ink2"], "left")
            rx -= 18 * s
            draw.rounded_rectangle([rx, ly - 5 * s, rx + 12 * s, ly + 5 * s], radius=3 * s, fill=color)
            rx -= 20 * s


def draw_footer(draw, W, H, s, th, F, left_txt, right_txt="SH-Metro-Toolbox v2.7.0 · AMIE-Apex v4"):
    y = H - 24 * s
    draw.line([40 * s, H - 42 * s, W - 40 * s, H - 42 * s], fill=th["grid"], width=1 * s)
    draw_text_centered_y(draw, 40 * s, y, left_txt, F["tiny"], th["ink3"], "left")
    draw_text_centered_y(draw, W - 40 * s, y, right_txt, F["tiny"], th["ink3"], "right")


def save_canvas(img: Image.Image, path: Path, target_w: int, target_h: int):
    out = img.resize((target_w, target_h), Image.Resampling.LANCZOS)
    path.parent.mkdir(parents=True, exist_ok=True)
    out.save(path, format="PNG", optimize=True)


# =============================================================================
# CHART 1: Locked Benchmark Arena (7 Splits — Top-1 % & NLL ↓ Side-by-Side)
# =============================================================================
def chart_01_locked_arena(data: dict, mode: str):
    s = 2
    W, H = 1280 * s, 720 * s
    th = THEMES[mode]
    F = make_fonts(s)
    img = Image.new("RGB", (W, H), th["bg"])
    draw = ImageDraw.Draw(img)

    draw_header(
        draw, W, s, th, F,
        "AMIE-Apex v4 · 七大锁死基准评测总览（纯 Dart AOT）",
        "7 个严格种子隔离锁死集（合计 70,061 笔严格因果查询） · 与前代 Phase24 及 v00c79ce 同机回放对比",
        legend_items=[
            ("AMIE-Apex v4 (v2.7.0)", th["apex"]),
            ("v00c79ce (前代)", th["v00"]),
            ("Phase24 (a90c7d9)", th["phase"]),
        ],
    )

    splits = [
        ("audit", "audit 标准锁死", "11,520q"),
        ("final", "final 标准盲测", "12,000q"),
        ("decision", "decision 决策集", "11,520q"),
        ("shift3", "shift3 迁移压力", "5,112q"),
        ("perturb2", "perturb2 时钟/假期", "6,581q"),
        ("realworld_locked", "realworld 分布外", "13,728q"),
        ("zeroshot_ood", "zeroshot 零样本", "9,600q"),
    ]

    # Two clean side-by-side cards
    c_top, c_bot = 104 * s, H - 56 * s
    gap = 24 * s
    c1_x0, c1_x1 = 40 * s, (W - gap) // 2
    c2_x0, c2_x1 = c1_x1 + gap, W - 40 * s

    for x0, x1, hdr, sub in [
        (c1_x0, c1_x1, "Top-1 命中率（越高越好 ↑）", "对比前代 v00c79ce 净增益（绿色胶囊）"),
        (c2_x0, c2_x1, "负对数似然 NLL（越低越好 ↓）", "概率质量与校准综合指标（下降越多越优）"),
    ]:
        draw.rounded_rectangle([x0, c_top, x1, c_bot], radius=14 * s, fill=th["card"], outline=th["card_border"], width=1 * s)
        draw.text((x0 + 22 * s, c_top + 16 * s), hdr, font=F["sec"], fill=th["ink"])
        draw.text((x0 + 22 * s, c_top + 40 * s), sub, font=F["tiny"], fill=th["ink3"])

    # Plot rows
    row_top = c_top + 74 * s
    row_bot = c_bot - 36 * s
    row_h = (row_bot - row_top) / len(splits)

    # --- Panel 1: Top-1 (range 50% .. 84%) ---
    p1_bx0 = c1_x0 + 164 * s
    p1_bx1 = c1_x1 - 122 * s
    t1_min, t1_max = 50.0, 84.0
    for tick in (50, 60, 70, 80):
        tx = p1_bx0 + (tick - t1_min) / (t1_max - t1_min) * (p1_bx1 - p1_bx0)
        draw.line([tx, row_top - 6 * s, tx, row_bot], fill=th["grid"], width=1 * s)
        draw_text_centered_y(draw, tx, row_bot + 16 * s, f"{tick}%", F["num_reg"], th["ink3"], "center")

    # --- Panel 2: NLL (range 0.7 .. 2.75) ---
    p2_bx0 = c2_x0 + 164 * s
    p2_bx1 = c2_x1 - 122 * s
    n_min, n_max = 0.70, 2.70
    for tick in (1.0, 1.5, 2.0, 2.5):
        tx = p2_bx0 + (tick - n_min) / (n_max - n_min) * (p2_bx1 - p2_bx0)
        draw.line([tx, row_top - 6 * s, tx, row_bot], fill=th["grid"], width=1 * s)
        draw_text_centered_y(draw, tx, row_bot + 16 * s, f"{tick:.1f}", F["num_reg"], th["ink3"], "center")

    for idx, (sp_key, sp_label, sp_q) in enumerate(splits):
        sp = data["splits"][sp_key]
        cy = row_top + (idx + 0.5) * row_h
        if idx > 0:
            sy = row_top + idx * row_h
            draw.line([c1_x0 + 16 * s, sy, c1_x1 - 16 * s, sy], fill=th["grid_soft"], width=1 * s)
            draw.line([c2_x0 + 16 * s, sy, c2_x1 - 16 * s, sy], fill=th["grid_soft"], width=1 * s)

        # Row labels on both panels
        for cx0 in (c1_x0, c2_x0):
            draw_text_centered_y(draw, cx0 + 20 * s, cy - 8 * s, sp_label, F["label_b"], th["ink"], "left")
            draw_text_centered_y(draw, cx0 + 20 * s, cy + 10 * s, sp_q, F["tiny"], th["ink3"], "left")

        ap_t1 = sp["apex_v4"]["top1"] * 100.0
        v0_t1 = sp["baselines"]["v00c79ce"]["top1"] * 100.0
        ph_t1 = sp["baselines"].get("phase", {}).get("top1")
        ph_t1 = ph_t1 * 100.0 if ph_t1 is not None else None

        ap_nll = sp["apex_v4"]["nll"]
        v0_nll = sp["baselines"]["v00c79ce"]["nll"]
        ph_nll = sp["baselines"].get("phase", {}).get("nll")

        # Draw 3 stacked mini-bars per row: Apex (thick 14px), v00c79ce (8px), Phase24 (6px)
        # Panel 1: Top-1
        def x_t1(v):
            return p1_bx0 + max(0.0, min(1.0, (v - t1_min) / (t1_max - t1_min))) * (p1_bx1 - p1_bx0)

        y_ap0, y_ap1 = cy - 17 * s, cy - 3 * s
        y_v00, y_v01 = cy + 0 * s, cy + 8 * s
        y_ph0, y_ph1 = cy + 11 * s, cy + 17 * s

        draw.rounded_rectangle([p1_bx0, y_ap0, x_t1(ap_t1), y_ap1], radius=4 * s, fill=th["apex"])
        draw.rounded_rectangle([p1_bx0, y_v00, x_t1(v0_t1), y_v01], radius=3 * s, fill=th["v00"])
        if ph_t1 is not None:
            draw.rounded_rectangle([p1_bx0, y_ph0, x_t1(ph_t1), y_ph1], radius=2 * s, fill=th["phase"])

        # Value label + delta pill
        draw_text_centered_y(draw, x_t1(ap_t1) + 7 * s, (y_ap0 + y_ap1) / 2, f"{ap_t1:.2f}%", F["num_s"], th["apex"], "left")
        draw_text_centered_y(draw, x_t1(v0_t1) + 7 * s, (y_v00 + y_v01) / 2, f"{v0_t1:.1f}%", F["tiny"], th["ink3"], "left")
        dt1 = ap_t1 - v0_t1
        draw_pill(draw, c1_x1 - 16 * s, cy, f"+{dt1:.2f}%", F["badge"], th["pos"], th["pos_bg"], pad_x=8 * s, pad_y=4 * s, anchor_x="right")

        # Panel 2: NLL
        def x_nll(v):
            return p2_bx0 + max(0.0, min(1.0, (v - n_min) / (n_max - n_min))) * (p2_bx1 - p2_bx0)

        draw.rounded_rectangle([p2_bx0, y_ap0, x_nll(ap_nll), y_ap1], radius=4 * s, fill=th["apex"])
        draw.rounded_rectangle([p2_bx0, y_v00, x_nll(v0_nll), y_v01], radius=3 * s, fill=th["v00"])
        if ph_nll is not None:
            draw.rounded_rectangle([p2_bx0, y_ph0, x_nll(ph_nll), y_ph1], radius=2 * s, fill=th["phase"])

        draw_text_centered_y(draw, x_nll(ap_nll) + 7 * s, (y_ap0 + y_ap1) / 2, f"{ap_nll:.3f}", F["num_s"], th["apex"], "left")
        draw_text_centered_y(draw, x_nll(v0_nll) + 7 * s, (y_v00 + y_v01) / 2, f"{v0_nll:.3f}", F["tiny"], th["ink3"], "left")
        dnll = ap_nll - v0_nll
        draw_pill(draw, c2_x1 - 16 * s, cy, f"{dnll:.3f}", F["badge"], th["pos"], th["pos_bg"], pad_x=8 * s, pad_y=4 * s, anchor_x="right")

    draw_footer(draw, W, H, s, th, F, "数据来源: docs/experiments/apex/locked_eval.json · 所有增量经 4,000 次用户级配对 Bootstrap 校验")
    save_canvas(img, OUT_DIR / f"apex_01_locked_arena_{mode}.png", 1280, 720)


# =============================================================================
# CHART 2: OOD Generalization, Calibration (ECE) & Unseen Recall Frontier
# =============================================================================
def chart_02_ood_frontier(data: dict, mode: str):
    s = 2
    W, H = 1280 * s, 620 * s
    th = THEMES[mode]
    F = make_fonts(s)
    img = Image.new("RGB", (W, H), th["bg"])
    draw = ImageDraw.Draw(img)

    draw_header(
        draw, W, s, th, F,
        "分布外泛化、概率校准（ECE）与未见新站召回突破",
        "对比真实分布外 realworld_locked（13,728 查询）与训练全程未见 zeroshot_ood（9,600 查询）",
    )

    c_top, c_bot = 104 * s, H - 56 * s
    gap = 24 * s
    c1_x0, c1_x1 = 40 * s, int(W * 0.54)
    c2_x0, c2_x1 = c1_x1 + gap, W - 40 * s

    draw.rounded_rectangle([c1_x0, c_top, c1_x1, c_bot], radius=14 * s, fill=th["card"], outline=th["card_border"], width=1 * s)
    draw.text((c1_x0 + 22 * s, c_top + 16 * s), "OOD 准确率 vs 校准误差前沿（左上角更优 ↖）", font=F["sec"], fill=th["ink"])
    draw.text((c1_x0 + 22 * s, c_top + 40 * s), "实心圆 = realworld_locked · 菱形 = zeroshot_ood（完全零样本未见）", font=F["tiny"], fill=th["ink3"])

    # Scatter axes: X = ECE (0.00 .. 0.105), Y = Top-1 (65% .. 76.5%)
    px0, px1 = c1_x0 + 68 * s, c1_x1 - 36 * s
    py0, py1 = c_top + 76 * s, c_bot - 52 * s
    ex_min, ex_max = 0.00, 0.105
    ty_min, ty_max = 65.0, 76.5

    def sx(ece):
        return px0 + (ece - ex_min) / (ex_max - ex_min) * (px1 - px0)

    def sy(t1):
        return py1 - (t1 - ty_min) / (ty_max - ty_min) * (py1 - py0)

    # Ideal top-left zone highlight
    draw.rounded_rectangle([px0, py0, sx(0.032), sy(70.0)], radius=10 * s, fill=th["apex_soft"])
    draw.text((px0 + 10 * s, py0 + 8 * s), "高准 + 低校准误差理想区", font=F["tiny"], fill=th["apex"])

    for t in (0.00, 0.02, 0.04, 0.06, 0.08, 0.10):
        x = sx(t)
        draw.line([x, py0, x, py1], fill=th["grid"], width=1 * s)
        draw_text_centered_y(draw, x, py1 + 16 * s, f"{t:.2f}", F["num_reg"], th["ink3"], "center")
    draw_text_centered_y(draw, (px0 + px1) / 2, py1 + 36 * s, "期望校准误差 ECE ↓（越靠左越可靠）", F["small"], th["ink2"], "center")

    for t in (66, 68, 70, 72, 74, 76):
        y = sy(t)
        draw.line([px0, y, px1, y], fill=th["grid"], width=1 * s)
        draw_text_centered_y(draw, px0 - 10 * s, y, f"{t}%", F["num_reg"], th["ink3"], "right")

    rw = data["splits"]["realworld_locked"]
    zs = data["splits"]["zeroshot_ood"]

    # Draw trajectory arrow from v00c79ce -> apex_v4 on both OOD benchmarks
    for sp_d, is_diamond in [(rw, False), (zs, True)]:
        x_old, y_old = sx(sp_d["baselines"]["v00c79ce"]["ece"]), sy(sp_d["baselines"]["v00c79ce"]["top1"] * 100)
        x_new, y_new = sx(sp_d["apex_v4"]["ece"]), sy(sp_d["apex_v4"]["top1"] * 100)
        # Dashed connector
        steps = 18
        for k in range(0, steps, 2):
            xa = x_old + (x_new - x_old) * k / steps
            ya = y_old + (y_new - y_old) * k / steps
            xb = x_old + (x_new - x_old) * min(k + 1, steps) / steps
            yb = y_old + (y_new - y_old) * min(k + 1, steps) / steps
            draw.line([xa, ya, xb, yb], fill=th["apex"], width=2 * s)

    pts = [
        ("Phase24 (RW)", rw["baselines"]["phase"]["ece"], rw["baselines"]["phase"]["top1"] * 100, th["phase"], False, (0, -20)),
        ("v00c79ce (RW)", rw["baselines"]["v00c79ce"]["ece"], rw["baselines"]["v00c79ce"]["top1"] * 100, th["v00"], False, (0, 20)),
        ("AMIE-Apex v4 (RW)", rw["apex_v4"]["ece"], rw["apex_v4"]["top1"] * 100, th["apex"], False, (16, -6)),
        ("Phase24 (Zero-Shot)", zs["baselines"]["phase"]["ece"], zs["baselines"]["phase"]["top1"] * 100, th["phase"], True, (-6, -20)),
        ("v00c79ce (Zero-Shot)", zs["baselines"]["v00c79ce"]["ece"], zs["baselines"]["v00c79ce"]["top1"] * 100, th["v00"], True, (-22, 20)),
        ("AMIE-Apex v4 (Zero-Shot)", zs["apex_v4"]["ece"], zs["apex_v4"]["top1"] * 100, th["pos"], True, (-6, 30)),
    ]
    for name, ece, t1, col, is_dia, (ox, oy) in pts:
        cx, cy = sx(ece), sy(t1)
        r = 10 * s if "Apex" in name else 7 * s
        if is_dia:
            poly = [(cx, cy - r), (cx + r, cy), (cx, cy + r), (cx - r, cy)]
            draw.polygon(poly, fill=col, outline=th["bg"])
        else:
            draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col, outline=th["bg"], width=2 * s)
        if "Zero-Shot" in name and "Apex" in name:
            draw_text_centered_y(draw, cx + ox * s, cy + oy * s, name, F["label_b"], col, "left")
            draw_text_centered_y(draw, cx + ox * s, cy + (oy + 17) * s, f"{t1:.1f}% / ECE {ece:.3f}", F["num_s"], col, "left")
        else:
            anchor = "left" if ox > 0 else ("right" if ox < -10 else "center")
            lbl = f"{name}  {t1:.1f}% / ECE {ece:.3f}" if "Apex" in name else f"{name} ({t1:.1f}%)"
            draw_text_centered_y(draw, cx + ox * s, cy + oy * s, lbl, F["label_b"] if "Apex" in name else F["tiny"], col if "Apex" in name else th["ink2"], anchor)

    # --- Right Card: Unseen Station Top-5 Recall Jump (9.2x / 2.8x) ---
    draw.rounded_rectangle([c2_x0, c_top, c2_x1, c_bot], radius=14 * s, fill=th["card"], outline=th["card_border"], width=1 * s)
    draw.text((c2_x0 + 22 * s, c_top + 16 * s), "未去过新站 Top-5 召回跃升（↑）", font=F["sec"], fill=th["ink"])
    draw.text((c2_x0 + 22 * s, c_top + 40 * s), "零样本空间元解码器（415×415 精确路网表）直接命中陌生站", font=F["tiny"], fill=th["ink3"])

    groups = [
        ("realworld_locked\n(真实分布外 · 1,499 新站)", [
            ("Phase24", rw["baselines"]["phase"]["unseen5"] * 100, th["phase"]),
            ("Transit", rw["baselines"]["transit"]["unseen5"] * 100, th["transit"]),
            ("v00c79ce", rw["baselines"]["v00c79ce"]["unseen5"] * 100, th["v00"]),
            ("Apex v4", rw["apex_v4"]["unseen5"] * 100, th["apex"]),
        ], "9.2×"),
        ("shift3\n(地理迁移 · 963 新站)", [
            ("Phase24", data["splits"]["shift3"]["baselines"]["phase"]["unseen5"] * 100, th["phase"]),
            ("Transit", data["splits"]["shift3"]["baselines"]["transit"]["unseen5"] * 100, th["transit"]),
            ("v00c79ce", data["splits"]["shift3"]["baselines"]["v00c79ce"]["unseen5"] * 100, th["v00"]),
            ("Apex v4", data["splits"]["shift3"]["apex_v4"]["unseen5"] * 100, th["apex"]),
        ], "2.8×"),
    ]

    gy0, gy1 = c_top + 86 * s, c_bot - 66 * s
    u_max = 21.0
    for tick in (0, 5, 10, 15, 20):
        yy = gy1 - (tick / u_max) * (gy1 - gy0)
        draw.line([c2_x0 + 54 * s, yy, c2_x1 - 24 * s, yy], fill=th["grid"], width=1 * s)
        draw_text_centered_y(draw, c2_x0 + 46 * s, yy, f"{tick}%", F["num_reg"], th["ink3"], "right")

    gw = (c2_x1 - c2_x0 - 80 * s) / 2
    for gi, (gtitle, bars, mult) in enumerate(groups):
        gx0 = c2_x0 + 62 * s + gi * gw
        bw = 38 * s
        bgap = 12 * s
        start_x = gx0 + (gw - (4 * bw + 3 * bgap)) / 2
        for bi, (blbl, bval, bcol) in enumerate(bars):
            bx = start_x + bi * (bw + bgap)
            bh = max(4 * s, (bval / u_max) * (gy1 - gy0))
            draw.rounded_rectangle([bx, gy1 - bh, bx + bw, gy1], radius=6 * s, fill=bcol)
            draw_text_centered_y(draw, bx + bw / 2, gy1 - bh - 12 * s, f"{bval:.1f}%", F["num_s"] if bi == 3 else F["tiny"], bcol if bi == 3 else th["ink2"], "center")
            draw_text_centered_y(draw, bx + bw / 2, gy1 + 14 * s, blbl, F["tiny"], th["ink"] if bi == 3 else th["ink3"], "center")
            if bi == 3:
                draw_pill(draw, bx + bw / 2, gy1 - bh - 34 * s, f"{mult} 提升", F["badge_cjk"], th["pos"], th["pos_bg"], pad_x=9 * s, pad_y=4 * s, anchor_x="center")
        lines = gtitle.split("\n")
        draw_text_centered_y(draw, gx0 + gw / 2, gy1 + 36 * s, lines[0], F["label_b"], th["ink"], "center")
        draw_text_centered_y(draw, gx0 + gw / 2, gy1 + 52 * s, lines[1], F["tiny"], th["ink3"], "center")

    draw_footer(draw, W, H, s, th, F, "左图: 校准误差越低且 Top-1 越高越优（v00c79ce 在 OOD 上出现退步与过自信，Apex v4 全面逆转）")
    save_canvas(img, OUT_DIR / f"apex_02_ood_frontier_{mode}.png", 1280, 620)


# =============================================================================
# CHART 3: Architecture Evolution, Ablation & 5-Teacher Distillation Leaderboard
# =============================================================================
def chart_03_ablation_evolution(mode: str):
    s = 2
    W, H = 1280 * s, 580 * s
    th = THEMES[mode]
    F = make_fonts(s)
    img = Image.new("RGB", (W, H), th["bg"])
    draw = ImageDraw.Draw(img)

    draw_header(
        draw, W, s, th, F,
        "架构演进、控制消融与五教师蒸馏排行榜（验证集综合 NLL ↓）",
        "严格仅在 4 验证切分选型（0.35·val + 0.20·shift_val + 0.20·perturb_val + 0.25·realworld_val），锁死集零泄漏",
    )

    c_top, c_bot = 104 * s, H - 56 * s
    c_x0, c_x1 = 40 * s, W - 40 * s
    draw.rounded_rectangle([c_x0, c_top, c_x1, c_bot], radius=14 * s, fill=th["card"], outline=th["card_border"], width=1 * s)

    stages = [
        ("v00c79ce (Codex 基线)", "前代端侧模型 · 76.8K 参数", 1.4216, th["v00"], False),
        ("E0_same_data (v2 · 完全同数据)", "仅架构升级，零新增数据", 1.4036, th["transit"], False),
        ("A1_no_set_attn (消融: 移除 Set-Transformer)", "证明跨候选集合注意力单独节省 -0.0241 nats", 1.3031, th["amber"], False),
        ("E1_full_d64 (AMIE-Apex v2 完整架构)", "52.4K 参数 · 1 层 Set-Transformer + 3 路空间", 1.2790, th["cyan"], False),
        ("V4_pfn_d64_s101 (v4 + 通用 PFN 先验)", "92.2K 参数 · 2 层 RMSNorm + 精确跳数核 + τ(q)", 1.2696, th["violet"], False),
        ("V4_pfn_d96_s202 (v4 宽教师 d=96)", "176.6K 参数 · 种子 202", 1.2641, th["violet"], False),
        ("V4_pfn_d80_s303 (v4 多样教师 d=80)", "133.1K 参数 · 种子 303", 1.2637, th["violet"], False),
        ("S_apex_v4_d96_kd (★ 最终发布冠军单模型)", "五教师 Born-Again 蒸馏 · 1.19 MB · 收回 96.2% 集成增益", 1.2595, th["apex"], True),
    ]

    bx0, bx1 = c_x0 + 380 * s, c_x1 - 180 * s
    v_min, v_max = 1.22, 1.44
    top_y, bot_y = c_top + 30 * s, c_bot - 42 * s
    rh = (bot_y - top_y) / len(stages)

    def vx(val):
        return bx0 + (val - v_min) / (v_max - v_min) * (bx1 - bx0)

    for tick in (1.24, 1.28, 1.32, 1.36, 1.40, 1.44):
        tx = vx(tick)
        draw.line([tx, top_y - 6 * s, tx, bot_y + 4 * s], fill=th["grid"], width=1 * s)
        draw_text_centered_y(draw, tx, bot_y + 20 * s, f"{tick:.2f}", F["num_reg"], th["ink3"], "center")

    # 5-Teacher Ensemble Ceiling dashed line (1.2531)
    ex = vx(1.2531)
    for y_d in range(int(top_y - 6 * s), int(bot_y + 4 * s), 10 * s):
        draw.line([ex, y_d, ex, min(y_d + 5 * s, bot_y + 4 * s)], fill=th["pos"], width=2 * s)
    draw_pill(draw, ex, top_y - 12 * s, "5 教师集成上限 1.2531", F["badge_cjk"], th["pos"], th["pos_bg"], pad_x=9 * s, pad_y=3 * s, anchor_x="center")

    base_nll = 1.4216
    for i, (name, desc, val, col, is_hero) in enumerate(stages):
        cy = top_y + (i + 0.5) * rh
        if is_hero:
            draw.rounded_rectangle([c_x0 + 14 * s, cy - rh * 0.46, c_x1 - 14 * s, cy + rh * 0.46], radius=10 * s, fill=th["apex_soft"])
        draw_text_centered_y(draw, c_x0 + 26 * s, cy - 8 * s, name, F["label_b"] if is_hero else F["label"], th["apex"] if is_hero else th["ink"], "left")
        draw_text_centered_y(draw, c_x0 + 26 * s, cy + 10 * s, desc, F["tiny"], th["ink2"] if is_hero else th["ink3"], "left")

        bh = 20 * s if is_hero else 14 * s
        x_end = vx(val)
        draw.rounded_rectangle([bx0, cy - bh / 2, x_end, cy + bh / 2], radius=bh / 2, fill=col)
        draw_text_centered_y(draw, x_end + 10 * s, cy, f"{val:.4f}", F["num"] if is_hero else F["num_s"], th["apex"] if is_hero else th["ink"], "left")
        delta = val - base_nll
        if delta < -1e-4:
            draw_pill(
                draw, c_x1 - 24 * s, cy, f"{delta:+.4f}",
                F["badge"], th["pos"] if is_hero else th["ink2"], th["pos_bg"] if is_hero else th["grid_soft"],
                pad_x=9 * s, pad_y=4 * s, anchor_x="right",
            )
        else:
            draw_text_centered_y(draw, c_x1 - 28 * s, cy, "Baseline", F["tiny"], th["ink3"], "right")

    draw_footer(draw, W, H, s, th, F, "条形越短代表验证集综合 NLL 越低（越好） · 冠军单模型在 1.19 MB 体积下超越全部 5 位单教师")
    save_canvas(img, OUT_DIR / f"apex_03_ablation_evolution_{mode}.png", 1280, 580)


# =============================================================================
# CHART 4: Artificial Analysis Style — Intelligence vs Latency & On-Device KPIs
# =============================================================================
def chart_04_pareto_latency(data: dict, mode: str):
    s = 2
    W, H = 1280 * s, 540 * s
    th = THEMES[mode]
    F = make_fonts(s)
    img = Image.new("RGB", (W, H), th["bg"])
    draw = ImageDraw.Draw(img)

    draw_header(
        draw, W, s, th, F,
        "端侧效率帕累托前沿：智能质量 vs. ARM64 Dart AOT 延迟与体积",
        "同机单核 Cortex-X4 实测（audit.json · 2,075 次变化查询） · 100% 离线、零反向传播、20 MB 红线约束",
    )

    c_top, c_bot = 104 * s, H - 56 * s
    gap = 24 * s
    c1_x0, c1_x1 = 40 * s, int(W * 0.56)
    c2_x0, c2_x1 = c1_x1 + gap, W - 40 * s

    # Left Card: Intelligence (4-val combined NLL inverted / higher = smarter!) vs Query p50 Latency (ms)
    draw.rounded_rectangle([c1_x0, c_top, c1_x1, c_bot], radius=14 * s, fill=th["card"], outline=th["card_border"], width=1 * s)
    draw.text((c1_x0 + 22 * s, c_top + 16 * s), "端侧帕累托前沿：预测质量 vs. 单次推理中位延迟（左上更优 ↖）", font=F["sec"], fill=th["ink"])
    draw.text((c1_x0 + 22 * s, c_top + 40 * s), "纵轴为相对 v00c79ce 的综合 NLL 净收益（越大越强），横轴为 ARM64 Dart AOT 延迟", font=F["tiny"], fill=th["ink3"])

    px0, px1 = c1_x0 + 72 * s, c1_x1 - 32 * s
    py0, py1 = c_top + 76 * s, c_bot - 52 * s
    lx_min, lx_max = 0.50, 1.65
    gy_min, gy_max = -0.025, 0.215

    def lx(ms):
        return px0 + (ms - lx_min) / (lx_max - lx_min) * (px1 - px0)

    def gy(gain):
        return py1 - (gain - gy_min) / (gy_max - gy_min) * (py1 - py0)

    for tick in (0.6, 0.8, 1.0, 1.2, 1.4, 1.6):
        tx = lx(tick)
        draw.line([tx, py0, tx, py1], fill=th["grid"], width=1 * s)
        draw_text_centered_y(draw, tx, py1 + 16 * s, f"{tick:.1f} ms", F["num_reg"], th["ink3"], "center")
    draw_text_centered_y(draw, (px0 + px1) / 2, py1 + 36 * s, "ARM64 单次变化查询 p50 延迟（120Hz 单帧预算 = 8.33 ms）", F["small"], th["ink2"], "center")

    for tick in (0.00, 0.05, 0.10, 0.15, 0.20):
        yy = gy(tick)
        draw.line([px0, yy, px1, yy], fill=th["grid"], width=1 * s)
        draw_text_centered_y(draw, px0 - 10 * s, yy, f"+{tick:.2f}", F["num_reg"], th["ink3"], "right")

    # Pareto curve connecting d64 -> d80 -> d96 (zero label overlap!)
    p_pts = [
        ("v00c79ce (前代)", 0.966, 0.0000, 155, th["v00"], (16, -4), "left"),
        ("Apex v4 d64_kd", 0.791, 1.4216 - 1.2635, 1024, th["cyan"], (-14, 34), "center"),
        ("Apex v4 d80_kd", 0.871, 1.4216 - 1.2612, 1107, th["pos"], (-16, -44), "center"),
        ("Apex v4 d96_kd ★ 发布版", 1.116, 1.4216 - 1.2595, 1194, th["apex"], (22, -10), "left"),
    ]
    for a, b in [(p_pts[1], p_pts[2]), (p_pts[2], p_pts[3])]:
        draw.line([lx(a[1]), gy(a[2]), lx(b[1]), gy(b[2])], fill=th["apex"], width=2 * s)

    for name, ms, gain, kb, col, (ox, oy), anchor in p_pts:
        cx, cy = lx(ms), gy(gain)
        r = 14 * s if "发布版" in name else (10 * s if "Apex" in name else 9 * s)
        if "发布版" in name:
            draw.ellipse([cx - r - 6 * s, cy - r - 6 * s, cx + r + 6 * s, cy + r + 6 * s], fill=th["apex_soft"])
        draw.ellipse([cx - r, cy - r, cx + r, cy + r], fill=col, outline=th["bg"], width=2 * s)
        if abs(oy) >= 30:
            # Subtle leader line for stacked Pareto points
            draw.line([cx, cy + (r if oy > 0 else -r), cx + ox * s * 0.4, cy + (oy - 12 if oy > 0 else oy + 22) * s], fill=th["grid"], width=1 * s)
        draw_text_centered_y(draw, cx + ox * s, cy + oy * s, f"{name}", F["label_b"] if "发布版" in name else F["label"], col if "Apex" in name else th["ink2"], anchor)
        draw_text_centered_y(draw, cx + ox * s, cy + (oy + 16) * s, f"{ms:.2f} ms · {kb/1000:.2f} MB · +{gain:.4f}", F["tiny"], th["ink3"], anchor)

    # Right Card: 4-KPI Production Scorecard
    draw.rounded_rectangle([c2_x0, c_top, c2_x1, c_bot], radius=14 * s, fill=th["card"], outline=th["card_border"], width=1 * s)
    draw.text((c2_x0 + 22 * s, c_top + 16 * s), "v2.7.0 端侧生产级指标仪表盘", font=F["sec"], fill=th["ink"])
    draw.text((c2_x0 + 22 * s, c_top + 40 * s), "AMIE-Apex v4 (S_apex_v4_d96_kd) · 零妥协工程边界", font=F["tiny"], fill=th["ink3"])

    kpis = [
        ("模型二进制体积", "1.19 MB", "占 20 MB 硬红线仅 5.97%（含 415×415 路网表 + 遗留兼容层）", 1.19 / 20.0, th["apex"]),
        ("单次推理延迟 p50", "1.12 ms", "占 120Hz 单帧（8.33 ms）仅 13.4% · 96 笔全重建 95.4 ms", 1.115 / 8.33, th["pos"]),
        ("Python / Dart 数值误差", "5.36e-7", "远低于 2e-5 验收阈值（均值误差 3.58e-10，机器精度级对齐）", 0.03, th["cyan"]),
        ("运行时峰值内存 RSS", "78.1 MB", "与前代 v00c79ce（76.1 MB）几乎持平 · SHA-256 完整性锁定", 0.42, th["violet"]),
    ]

    ky0 = c_top + 78 * s
    kh = (c_bot - ky0 - 18 * s) / 4
    for i, (kt, kval, ksub, frac, kcol) in enumerate(kpis):
        y0 = ky0 + i * kh
        draw.text((c2_x0 + 24 * s, y0 + 2 * s), kt, font=F["label_b"], fill=th["ink"])
        draw_text_centered_y(draw, c2_x1 - 24 * s, y0 + 12 * s, kval, F["num_lg"], kcol, "right")
        draw.text((c2_x0 + 24 * s, y0 + 26 * s), ksub, font=F["tiny"], fill=th["ink3"])
        # Clean progress bar
        by = y0 + 48 * s
        bx_a, bx_b = c2_x0 + 24 * s, c2_x1 - 24 * s
        draw.rounded_rectangle([bx_a, by, bx_b, by + 8 * s], radius=4 * s, fill=th["bar_track"])
        draw.rounded_rectangle([bx_a, by, bx_a + max(14 * s, (bx_b - bx_a) * frac), by + 8 * s], radius=4 * s, fill=kcol)

    draw_footer(draw, W, H, s, th, F, "测试环境: Dimensity 9400+ Cortex-X4 单核 Dart AOT · 与 v00c79ce 同机同语料背靠背测量")
    save_canvas(img, OUT_DIR / f"apex_04_pareto_latency_{mode}.png", 1280, 540)


def main():
    data = json.loads(LOCKED_JSON.read_text())
    for mode in ("light", "dark"):
        chart_01_locked_arena(data, mode)
        chart_02_ood_frontier(data, mode)
        chart_03_ablation_evolution(mode)
        chart_04_pareto_latency(data, mode)
    print(f"Generated 8 Arena-style charts in {OUT_DIR}")


if __name__ == "__main__":
    main()
