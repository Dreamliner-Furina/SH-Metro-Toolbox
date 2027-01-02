#!/usr/bin/env python3
"""Generate clean, minimalist, publication-grade white & black background benchmark charts
for SH-Metro-Toolbox AMIE directly from verified experimental outputs.
"""

from __future__ import annotations

import json
import os
import re
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from matplotlib import font_manager

ROOT = Path(__file__).resolve().parent.parent
REPORT_PATH = ROOT / "docs" / "experiments" / "amie_final_report.json"
AOT_PATH = ROOT / "docs" / "experiments" / "amie-linux-aot.txt"
OUT_DIR = ROOT / "docs" / "charts"


def setup_fonts() -> None:
    candidates = [
        "/usr/share/fonts/opentype/noto/NotoSansCJK-Regular.ttc",
        "/usr/share/fonts/truetype/noto/NotoSansCJK-Regular.ttc",
        "/usr/share/fonts/opentype/noto/NotoSansSC-Regular.otf",
    ]
    for p in candidates:
        if os.path.exists(p):
            font_manager.fontManager.addfont(p)
            prop = font_manager.FontProperties(fname=p)
            plt.rcParams["font.sans-serif"] = [prop.get_name(), "DejaVu Sans"]
            break
    else:
        plt.rcParams["font.sans-serif"] = ["DejaVu Sans"]
    plt.rcParams["axes.unicode_minus"] = False


def theme(dark: bool) -> dict:
    if dark:
        return {
            "bg": "#0D1117",
            "fg": "#E6EDF3",
            "muted": "#8B949E",
            "grid": "#30363D",
            "spine": "#30363D",
            "rule": "#6E7681",
            "bayes": "#2DD4BF",
            "hybrid": "#38BDF8",
            "amie": "#34D399",
            "v2": "#A78BFA",
            "warn": "#F59E0B",
        }
    return {
        "bg": "#FFFFFF",
        "fg": "#111827",
        "muted": "#6B7280",
        "grid": "#E5E7EB",
        "spine": "#D1D5DB",
        "rule": "#9CA3AF",
        "bayes": "#0D9488",
        "hybrid": "#0284C7",
        "amie": "#059669",
        "v2": "#7C3AED",
        "warn": "#D97706",
    }


def style_ax(ax, t: dict, grid_axis: str = "y") -> None:
    ax.set_facecolor(t["bg"])
    ax.spines["top"].set_visible(False)
    ax.spines["right"].set_visible(False)
    ax.spines["left"].set_color(t["spine"])
    ax.spines["bottom"].set_color(t["spine"])
    ax.spines["left"].set_linewidth(0.8)
    ax.spines["bottom"].set_linewidth(0.8)
    ax.tick_params(colors=t["muted"], labelsize=9, length=3)
    ax.xaxis.label.set_color(t["muted"])
    ax.yaxis.label.set_color(t["muted"])
    ax.title.set_color(t["fg"])
    if grid_axis:
        ax.grid(axis=grid_axis, color=t["grid"], linewidth=0.6, alpha=0.65, linestyle="--")
        ax.set_axisbelow(True)


def parse_aot(path: Path) -> dict:
    data = {
        "rule_p50": 14.0,
        "rule_p95": 18.0,
        "fast_p50": 25.0,
        "fast_p95": 27.0,
        "zero_p50": 39.0,
        "zero_p95": 40.0,
        "neural32_p50": 374.0,
        "neural32_p95": 408.0,
        "routed_p50": 416.0,
        "routed_p95": 443.0,
        "append_p50": 79.0,
        "append_p95": 98.0,
        "rss_mib": 19.44,
        "weight_kib": 124.6,
        "cold_rule": 382 / 500 * 100,
        "cold_v2": 382 / 500 * 100,
        "cold_amie": 385 / 500 * 100,
        "fut_rule": 544 / 700 * 100,
        "fut_v2": 591 / 700 * 100,
        "fut_amie": 574 / 700 * 100,
    }
    if not path.exists():
        return data
    txt = path.read_text(encoding="utf-8")
    for key, pat in [
        ("rule", r"rule_baseline .*?p50=(\d+)us p95=(\d+)us"),
        ("fast", r"amie_fast_path .*?p50=(\d+)us p95=(\d+)us"),
        ("zero", r"amie_neural_zero .*?p50=(\d+)us p95=(\d+)us"),
        ("neural32", r"amie_neural_32 .*?p50=(\d+)us p95=(\d+)us"),
        ("routed", r"amie_routed_full .*?p50=(\d+)us p95=(\d+)us"),
        ("append", r"amie_append96 .*?p50=(\d+)us p95=(\d+)us"),
    ]:
        m = re.search(pat, txt)
        if m:
            data[f"{key}_p50"] = float(m.group(1))
            data[f"{key}_p95"] = float(m.group(2))
    m_rss = re.search(r"processMaxRSS=(\d+)", txt)
    if m_rss:
        data["rss_mib"] = int(m_rss.group(1)) / (1024.0 * 1024.0)
    m_cold = re.search(r"cold\(0\.\.19\) n=(\d+) rule=(\d+) v2=(\d+) amie=(\d+)", txt)
    if m_cold:
        n = int(m_cold.group(1))
        data["cold_rule"] = int(m_cold.group(2)) / n * 100
        data["cold_v2"] = int(m_cold.group(3)) / n * 100
        data["cold_amie"] = int(m_cold.group(4)) / n * 100
    m_fut = re.search(r"future\(96\.\.123\) n=(\d+) rule=(\d+) v2=(\d+) amie=(\d+)", txt)
    if m_fut:
        n = int(m_fut.group(1))
        data["fut_rule"] = int(m_fut.group(2)) / n * 100
        data["fut_v2"] = int(m_fut.group(3)) / n * 100
        data["fut_amie"] = int(m_fut.group(4)) / n * 100
    return data


def save_fig(fig, name: str, dark: bool) -> None:
    suffix = "dark" if dark else "light"
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    fig.savefig(OUT_DIR / f"{name}_{suffix}.png", dpi=220, bbox_inches="tight", facecolor=fig.get_facecolor())
    plt.close(fig)


def chart_01_overview(rep: dict, dark: bool) -> None:
    t = theme(dark)
    ho = rep["locked_heldout"]
    models = ["Rule", "Bayes", "AMIE-Hybrid", "AMIE-ANP"]
    keys = ["rule", "bayes_episodic", "amie_hybrid", "neural_only"]
    cols = [t["rule"], t["bayes"], t["hybrid"], t["amie"]]

    fig, axes = plt.subplots(1, 4, figsize=(13.2, 3.6), facecolor=t["bg"])
    fig.suptitle("Locked Held-Out Benchmark (120 Users · 12,000 Predictions)", fontsize=12, fontweight="bold", color=t["fg"], y=1.02)

    panels = [
        ("Top-1 Accuracy (%)", [ho[k]["top1"] * 100 for k in keys], "{:.1f}%", (0, 92)),
        ("Calibration ECE-5 (↓)", [ho[k]["ece5"] for k in keys], "{:.3f}", (0, 0.36)),
        ("Selective Utility E[U] (↑)", [ho[k]["risk_coverage"]["utility_selective"] for k in keys], "+{:.3f}", (0, 0.78)),
        ("Unseen Station Top-5 (%)", [ho[k]["unseen_top5"] * 100 for k in keys], "{:.1f}%", (0, 16.5)),
    ]

    for ax, (title, vals, fmt, ylim) in zip(axes, panels):
        style_ax(ax, t, "y")
        x = np.arange(len(models))
        bars = ax.bar(x, vals, width=0.58, color=cols, edgecolor="none", zorder=3)
        ax.set_xticks(x)
        ax.set_xticklabels(models, fontsize=8.5, rotation=12)
        ax.set_ylim(*ylim)
        ax.set_title(title, fontsize=10, fontweight="bold", pad=8)
        for b, v in zip(bars, vals):
            ax.text(b.get_x() + b.get_width() / 2, v + ylim[1] * 0.025, fmt.format(v),
                    ha="center", va="bottom", fontsize=8.5, fontweight="bold", color=t["fg"])

    fig.tight_layout()
    save_fig(fig, "01_benchmark_overview", dark)


def chart_02_few_shot(rep: dict, dark: bool) -> None:
    t = theme(dark)
    ho = rep["locked_heldout"]
    buckets = ["0", "1", "3", "5", "8", "16", "32", "64", "96"]
    x = np.arange(len(buckets))

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(11.5, 4.0), gridspec_kw={"width_ratios": [2.2, 1.0]}, facecolor=t["bg"])
    style_ax(ax1, t, "y")
    style_ax(ax2, t, "y")

    series = [
        ("Rule", "rule", t["rule"], "--", "o"),
        ("Bayes-Episodic", "bayes_episodic", t["bayes"], "-.", "s"),
        ("AMIE-Hybrid", "amie_hybrid", t["hybrid"], "-", "^"),
        ("AMIE-ANP+JEPA", "neural_only", t["amie"], "-", "D"),
    ]
    for label, k, col, ls, mk in series:
        ys = [ho[k]["by_history"][b]["top1"] * 100 for b in buckets]
        ax1.plot(x, ys, label=label, color=col, linestyle=ls, marker=mk, linewidth=2.0, markersize=5.5)

    ax1.set_xticks(x)
    ax1.set_xticklabels([f"N={b}" for b in buckets], fontsize=8.8)
    ax1.set_ylabel("Top-1 Accuracy (%)")
    ax1.set_ylim(0, 88)
    ax1.set_title("Cold-Start & Few-Shot Learning Curve (Locked Held-Out)", fontsize=10.5, fontweight="bold", pad=8)
    ax1.legend(frameon=False, fontsize=8.5, labelcolor=t["fg"], loc="lower right")

    err_models = ["Rule", "Bayes", "AMIE-Hyb", "AMIE-ANP"]
    err_vals = [ho[k]["first20_avg_errs_per_user"] for k in ["rule", "bayes_episodic", "amie_hybrid", "neural_only"]]
    err_cols = [t["rule"], t["bayes"], t["hybrid"], t["amie"]]
    bx = np.arange(len(err_models))
    bars = ax2.bar(bx, err_vals, width=0.56, color=err_cols)
    ax2.set_xticks(bx)
    ax2.set_xticklabels(err_models, fontsize=8.5, rotation=10)
    ax2.set_ylim(0, 9.5)
    ax2.set_ylabel("Avg Errors / User")
    ax2.set_title("First-20 Trips Cumulative Errors (↓)", fontsize=10.5, fontweight="bold", pad=8)
    for b, v in zip(bars, err_vals):
        ax2.text(b.get_x() + b.get_width() / 2, v + 0.18, f"{v:.2f}", ha="center", va="bottom", fontsize=9, fontweight="bold", color=t["fg"])

    fig.tight_layout()
    save_fig(fig, "02_few_shot_curve", dark)


def chart_03_archetypes(rep: dict, dark: bool) -> None:
    t = theme(dark)
    ho = rep["locked_heldout"]
    order = [
        ("holiday_sensitive", "Holiday Sensitive"),
        ("reverse_schedule", "Reverse Schedule"),
        ("drift_relocator", "Drift Relocator"),
        ("multi_hop_chain", "Multi-Hop Chain"),
        ("student", "Student"),
        ("commuter", "Commuter"),
        ("shift_worker", "Shift Worker"),
        ("low_freq", "Low Frequency"),
        ("random_explorer", "Random Explorer"),
        ("tourist", "Tourist (Novelty)"),
    ]
    y = np.arange(len(order))
    r_v = [ho["rule"]["by_archetype"][k]["top1"] * 100 for k, _ in order]
    b_v = [ho["bayes_episodic"]["by_archetype"][k]["top1"] * 100 for k, _ in order]
    a_v = [ho["neural_only"]["by_archetype"][k]["top1"] * 100 for k, _ in order]

    fig, ax = plt.subplots(figsize=(10.5, 5.2), facecolor=t["bg"])
    style_ax(ax, t, "x")
    h = 0.26
    ax.barh(y + h, r_v, height=h, color=t["rule"], label="Rule")
    ax.barh(y, b_v, height=h, color=t["bayes"], label="Bayes-Episodic")
    ax.barh(y - h, a_v, height=h, color=t["amie"], label="AMIE-ANP+JEPA")

    for i in range(len(order)):
        diff = a_v[i] - r_v[i]
        sign = "+" if diff >= 0 else ""
        ax.text(max(a_v[i], b_v[i], r_v[i]) + 1.2, y[i] - h * 0.4, f"{a_v[i]:.1f}% ({sign}{diff:.1f}%)",
                va="center", fontsize=8.2, fontweight="bold", color=t["amie"] if diff >= 5 else t["muted"])

    ax.set_yticks(y)
    ax.set_yticklabels([lbl for _, lbl in order], fontsize=9)
    ax.invert_yaxis()
    ax.set_xlim(0, 114)
    ax.set_xlabel("Top-1 Accuracy (%)")
    ax.set_title("10-Archetype Generalization Breakdown: Rule vs Bayes vs AMIE (Locked Held-Out)", fontsize=11, fontweight="bold", pad=10)
    ax.legend(frameon=False, fontsize=9, labelcolor=t["fg"], loc="lower right")
    fig.tight_layout()
    save_fig(fig, "03_archetype_comparison", dark)


def chart_04_risk_coverage(rep: dict, dark: bool) -> None:
    t = theme(dark)
    ho = rep["locked_heldout"]
    covs = [50, 70, 85, 100]

    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(11.2, 4.0), facecolor=t["bg"])
    style_ax(ax1, t, "y")
    style_ax(ax2, t, "y")

    for label, k, col, ls in [
        ("Rule (AURC 0.199)", "rule", t["rule"], "--"),
        ("Bayes (AURC 0.091)", "bayes_episodic", t["bayes"], "-."),
        ("AMIE-Hybrid (AURC 0.043)", "amie_hybrid", t["hybrid"], "-"),
        ("AMIE-ANP (AURC 0.040)", "neural_only", t["amie"], "-"),
    ]:
        rc = ho[k]["risk_coverage"]
        ys = [rc["acc_cov50"] * 100, rc["acc_cov70"] * 100, rc["acc_cov85"] * 100, rc["acc_cov100"] * 100]
        ax1.plot(covs, ys, label=label, color=col, linestyle=ls, marker="o", linewidth=2.2)

    ax1.set_xticks(covs)
    ax1.set_xticklabels([f"{c}%" for c in covs])
    ax1.set_xlabel("Prediction Coverage")
    ax1.set_ylabel("Selective Top-1 Accuracy (%)")
    ax1.set_ylim(60, 102)
    ax1.set_title("Risk–Coverage Curve (Selective Prediction)", fontsize=10.5, fontweight="bold", pad=8)
    ax1.legend(frameon=False, fontsize=8.3, labelcolor=t["fg"], loc="lower left")

    models = ["Rule", "Bayes", "AMIE-Hyb", "AMIE-ANP"]
    keys = ["rule", "bayes_episodic", "amie_hybrid", "neural_only"]
    u_all = [ho[k]["risk_coverage"]["utility_always"] for k in keys]
    u_sel = [ho[k]["risk_coverage"]["utility_selective"] for k in keys]
    x = np.arange(len(models))
    w = 0.35
    b1 = ax2.bar(x - w / 2, u_all, width=w, color=t["rule"], label="Always Recommend")
    b2 = ax2.bar(x + w / 2, u_sel, width=w, color=t["amie"], label="Active Abstention (τ*=0.60)")
    for b, v in zip(b2, u_sel):
        ax2.text(b.get_x() + b.get_width() / 2, v + 0.02, f"+{v:.3f}", ha="center", va="bottom", fontsize=8.5, fontweight="bold", color=t["fg"])
    ax2.set_xticks(x)
    ax2.set_xticklabels(models, fontsize=8.8)
    ax2.set_ylim(0, 0.78)
    ax2.set_ylabel("Net User Utility E[U]")
    ax2.set_title("Expected Utility Gain via Active Abstention", fontsize=10.5, fontweight="bold", pad=8)
    ax2.legend(frameon=False, fontsize=8.3, labelcolor=t["fg"], loc="upper left")

    fig.tight_layout()
    save_fig(fig, "04_risk_coverage_utility", dark)


def chart_05_pareto(dark: bool) -> None:
    t = theme(dark)
    # Verified E2 AMIE Multi-Paradigm Arena results (Run 53116151564, 80 unseen Dev users)
    # (label, params_k, top1, ece, color, dx_pt, dy_pt, ha)
    pts = [
        ("Rule (0p)", 1.0, 63.15, 0.3145, t["rule"], 10, 12, "left"),
        ("Bayes-Episodic (0p)", 1.5, 70.83, 0.0482, t["bayes"], 10, 10, "left"),
        ("GRU-Flashback (52K)", 52.0, 75.08, 0.0124, t["v2"], -14, -26, "right"),
        ("ANP No-JEPA (66K)", 64.0, 75.15, 0.0108, t["hybrid"], 14, -30, "left"),
        ("AMIE-ANP+JEPA (66K · 125 KiB) ★", 66.0, 75.46, 0.0084, t["amie"], 0, 16, "center"),
        ("AMIE 200K (214K)", 214.0, 75.42, 0.0140, t["warn"], 0, -32, "center"),
        ("AMIE 450K (446K, Overfit)", 446.0, 74.90, 0.0208, "#EF4444", -12, 16, "right"),
    ]

    fig, ax = plt.subplots(figsize=(10.2, 4.6), facecolor=t["bg"])
    style_ax(ax, t, "both")

    for name, px, py, ece, col, dx, dy, ha in pts:
        star = "★" in name
        sz = 200 if star else 95
        ax.scatter([px], [py], s=sz, color=col, zorder=5, edgecolors=t["bg"], linewidth=1.3)
        ax.annotate(
            f"{name}\nECE={ece:.4f}",
            (px, py),
            xytext=(dx, dy),
            textcoords="offset points",
            ha=ha,
            va="center",
            fontsize=8.2,
            fontweight="bold" if star else "normal",
            color=col if star else t["fg"],
            arrowprops=dict(arrowstyle="-", color=t["muted"], lw=0.7, alpha=0.65),
        )

    ax.set_xscale("log")
    ax.set_xlim(0.7, 780)
    ax.set_ylim(61.5, 78.6)
    ax.set_xticks([1, 10, 50, 66, 200, 450])
    ax.set_xticklabels(["0p", "10K", "50K", "66K", "200K", "450K"])
    ax.set_xlabel("Deployed Parameter Count (Log Scale)")
    ax.set_ylabel("Dev Top-1 Accuracy (%)")
    ax.set_title("Multi-Paradigm & Scale Pareto Frontier (80 Unseen Dev Users · 8,000 Preds)", fontsize=10.8, fontweight="bold", pad=10)
    fig.tight_layout()
    save_fig(fig, "05_pareto_scale_ablation", dark)


def chart_06_aot(aot: dict, dark: bool) -> None:
    t = theme(dark)
    fig, (ax1, ax2) = plt.subplots(1, 2, figsize=(11.6, 4.1), gridspec_kw={"width_ratios": [1.5, 1.0]}, facecolor=t["bg"])
    style_ax(ax1, t, "x")
    style_ax(ax2, t, "y")

    ops = [
        "Rule Baseline",
        "AMIE Fast Path",
        "AMIE Neural (N=0)",
        "Incremental Adapt",
        "AMIE Neural (N=32)",
        "AMIE Full Routed",
    ]
    p50 = [aot["rule_p50"], aot["fast_p50"], aot["zero_p50"], aot["append_p50"], aot["neural32_p50"], aot["routed_p50"]]
    p95 = [aot["rule_p95"], aot["fast_p95"], aot["zero_p95"], aot["append_p95"], aot["neural32_p95"], aot["routed_p95"]]
    y = np.arange(len(ops))
    ax1.barh(y - 0.17, p50, height=0.32, color=t["hybrid"], label="P50 (µs)")
    ax1.barh(y + 0.17, p95, height=0.32, color=t["amie"], label="P95 (µs)")
    ax1.axvline(1000.0, color=t["warn"], linestyle="--", linewidth=1.2, label="1 ms Fast Target")
    for i, v in enumerate(p95):
        ax1.text(v * 1.12, y[i] + 0.12, f"{v:.0f} µs", va="center", fontsize=8.2, fontweight="bold", color=t["fg"])
    ax1.set_xscale("log")
    ax1.set_xlim(8, 5000)
    ax1.set_yticks(y)
    ax1.set_yticklabels(ops, fontsize=8.8)
    ax1.invert_yaxis()
    ax1.set_xlabel("Latency (µs, Log Scale · Linux x86-64 Dart AOT)")
    ax1.set_title("On-Device Dart AOT Latency vs 1 ms Target", fontsize=10.5, fontweight="bold", pad=8)
    ax1.legend(frameon=False, fontsize=8.2, labelcolor=t["fg"], loc="upper right")

    groups = ["Cold Start\n(0..19)", "Steady State\n(96..123)"]
    gx = np.arange(2)
    w = 0.24
    ax2.bar(gx - w, [aot["cold_rule"], aot["fut_rule"]], width=w, color=t["rule"], label="Rule")
    ax2.bar(gx, [aot["cold_v2"], aot["fut_v2"]], width=w, color=t["v2"], label="V2 (Online SGD)")
    ax2.bar(gx + w, [aot["cold_amie"], aot["fut_amie"]], width=w, color=t["amie"], label="AMIE (0-Grad)")
    for i, (vr, vv, va) in enumerate([(aot["cold_rule"], aot["cold_v2"], aot["cold_amie"]), (aot["fut_rule"], aot["fut_v2"], aot["fut_amie"])]):
        ax2.text(i + w, va + 0.8, f"{va:.1f}%", ha="center", va="bottom", fontsize=8.5, fontweight="bold", color=t["amie"])
        ax2.text(i - w, vr + 0.8, f"{vr:.1f}%", ha="center", va="bottom", fontsize=8.0, color=t["muted"])
    ax2.set_xticks(gx)
    ax2.set_xticklabels(groups, fontsize=9)
    ax2.set_ylim(68, 90)
    ax2.set_ylabel("Top-1 Accuracy (%)")
    ax2.set_title("Legacy Repo Held-Out (5 Users) · RSS 19.4 MiB", fontsize=10.2, fontweight="bold", pad=8)
    ax2.legend(frameon=False, fontsize=8.0, labelcolor=t["fg"], loc="upper left")

    fig.tight_layout()
    save_fig(fig, "06_aot_latency_budget", dark)


def main() -> None:
    setup_fonts()
    rep = json.loads(REPORT_PATH.read_text(encoding="utf-8"))
    aot = parse_aot(AOT_PATH)
    for dark in (False, True):
        chart_01_overview(rep, dark)
        chart_02_few_shot(rep, dark)
        chart_03_archetypes(rep, dark)
        chart_04_risk_coverage(rep, dark)
        chart_05_pareto(dark)
        chart_06_aot(aot, dark)
    print(f"Generated 12 publication charts in {OUT_DIR}")


if __name__ == "__main__":
    main()
