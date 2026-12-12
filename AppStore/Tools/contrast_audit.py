#!/usr/bin/env python3
"""Hachi 守站 · 配色对比度审计

覆盖 4 种组合：深色/浅色 × 标准/易读
（易读模式只改字号/对比度/点击区，**不改配色**，所以两套配色各一份）

阈值：普通文字 4.5:1（WCAG AA SC 1.4.3），大字/图标 3:1（SC 1.4.11）

用法：python3 Tools/contrast_audit.py
"""

import sys

def srgb_to_lin(c):
    c = c / 255
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4

def lum(h):
    h = h.lstrip('#')
    r, g, b = int(h[0:2], 16), int(h[2:4], 16), int(h[4:6], 16)
    return 0.2126 * srgb_to_lin(r) + 0.7152 * srgb_to_lin(g) + 0.0722 * srgb_to_lin(b)

def ratio(a, b):
    l1, l2 = lum(a), lum(b)
    if l1 < l2:
        l1, l2 = l2, l1
    return (l1 + 0.05) / (l2 + 0.05)

# 与 iOS/Readability.swift 的 AppTheme 保持一致
# 易读模式不改配色 → 深/浅两套配色各一份
THEMES = {
    "深色 · 标准": {
        "bgTop": "#0E1116", "bgBottom": "#161B22", "card": "#1C222B",
        "textPrimary": "#FFFFFF", "textSecondary": "#9BA6B4", "textTertiary": "#949EA9",
        "accent": "#FFB020", "accentDeep": "#FF8A3D",
        "onAccent": "#1A1208", "onAccentButton": "#1A1208", "onStatus": "#1A1208",
        "heroTop": "#FFB020", "heroBottom": "#FF8A3D",
        "success": "#3DD68C", "warning": "#FF9F0A", "danger": "#FF453A", "info": "#5AB0FF",
    },
    "深色 · 易读": {
        "bgTop": "#0E1116", "bgBottom": "#161B22", "card": "#1C222B",
        "textPrimary": "#FFFFFF", "textSecondary": "#949EA9", "textTertiary": "#949EA9",
        "accent": "#FFB020", "accentDeep": "#FF8A3D",
        "onAccent": "#1A1208", "onAccentButton": "#1A1208", "onStatus": "#1A1208",
        "heroTop": "#FFB020", "heroBottom": "#FF8A3D",
        "success": "#3DD68C", "warning": "#FF9F0A", "danger": "#FF453A", "info": "#5AB0FF",
    },
    "浅色 · 标准": {
        "bgTop": "#F2F4F7", "bgBottom": "#FFFFFF", "card": "#FFFFFF",
        "textPrimary": "#16191E", "textSecondary": "#59626F", "textTertiary": "#5F6874",
        "accent": "#99600A", "accentDeep": "#7A4A00",
        "onAccent": "#1A1208", "onAccentButton": "#FFFFFF", "onStatus": "#FFFFFF",
        "heroTop": "#FFB020", "heroBottom": "#FF8A3D",
        "success": "#0E7C5A", "warning": "#9A5B00", "danger": "#C62828", "info": "#0A6BC4",
    },
    "浅色 · 易读": {
        "bgTop": "#F2F4F7", "bgBottom": "#FFFFFF", "card": "#FFFFFF",
        "textPrimary": "#16191E", "textSecondary": "#59626F", "textTertiary": "#5F6874",
        "accent": "#99600A", "accentDeep": "#7A4A00",
        "onAccent": "#1A1208", "onAccentButton": "#FFFFFF", "onStatus": "#FFFFFF",
        "heroTop": "#FFB020", "heroBottom": "#FF8A3D",
        "success": "#0E7C5A", "warning": "#9A5B00", "danger": "#C62828", "info": "#0A6BC4",
    },
}

TEXT_FG = ["textPrimary", "textSecondary", "textTertiary",
           "accent", "success", "warning", "danger", "info"]
TEXT_BG = ["card", "bgTop", "bgBottom"]

def main():
    total_fail = 0
    for name, t in THEMES.items():
        print(f"\n{'=' * 62}\n{name}\n{'=' * 62}")
        fails = []
        for fg in TEXT_FG:
            for bg in TEXT_BG:
                r = ratio(t[fg], t[bg])
                ok = r >= 4.5
                if not ok:
                    fails.append(f"{fg} on {bg} = {r:.2f}")
                print(f"  {fg:<14} on {bg:<10} {r:>6.2f} {'✅' if ok else '❌'}")
        for bg in ["accent", "accentDeep"]:
            r = ratio(t["onAccentButton"], t[bg])
            ok = r >= 4.5
            if not ok:
                fails.append(f"onAccentButton on {bg} = {r:.2f}")
            print(f"  {'onAccentBtn':<14} on {bg:<10} {r:>6.2f} {'✅' if ok else '❌'}")
        for bg in ["heroTop", "heroBottom"]:
            r = ratio(t["onAccent"], t[bg])
            ok = r >= 4.5
            if not ok:
                fails.append(f"onAccent on {bg} = {r:.2f}")
            print(f"  {'hero card':<14} on {bg:<10} {r:>6.2f} {'✅' if ok else '❌'}")
        for bg in ["success", "warning", "info"]:
            r = ratio(t["onStatus"], t[bg])
            ok = r >= 4.5
            if not ok:
                fails.append(f"onStatus on {bg} = {r:.2f}")
            print(f"  {'status badge':<14} on {bg:<10} {r:>6.2f} {'✅' if ok else '❌'}")
        total_fail += len(fails)
        print(f"  → 不达标 {len(fails)} 项" + (f": {fails}" if fails else "（全部达标）"))

    print(f"\n{'=' * 62}")
    print(f"总计不达标：{total_fail}")
    return 0 if total_fail == 0 else 1

if __name__ == "__main__":
    raise SystemExit(main())
