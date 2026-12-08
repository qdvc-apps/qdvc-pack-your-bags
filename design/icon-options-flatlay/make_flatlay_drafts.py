#!/usr/bin/env python3
"""Draft app icons that show the flatlay: a 2x2 grid with bags in the top-left and bottom-right
cells and other things in the top-right and bottom-left. Uses the template geometry (tile, corner,
shadow) and the "Sherbet" tile colours from tools/make_icon.py.

    python3 design/icon-options-flatlay/make_flatlay_drafts.py

writes option-a.svg … option-d.svg and icon-options-flatlay.png (a contact sheet with each draft
at 512, 128, 32 and 16 px; needs rsvg-convert and Pillow) next to this script.
"""

import importlib.util
import io
import math
import subprocess
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]

_spec = importlib.util.spec_from_file_location("make_icon", ROOT / "tools" / "make_icon.py")
make_icon = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(make_icon)

TILE = make_icon.TILE
SHERBET = (make_icon.BG_TOP, make_icon.BG_DEEP)
SHADOW_TINT = make_icon.SHADOW_TINT

# Object colours, from the app's catalogue where it has one.
CASE, CASE_DEEP, CASE_LIGHT, CASE_LINING = "#9CCBF2", "#6AA3DB", "#BFE1FF", "#EAF5FF"
PACK, PACK_DEEP, PACK_LIGHT = "#F4A6A6", "#DE7F88", "#F9C6C3"
SHIRT, SHIRT_DEEP = "#8DB6E6", "#5F8CC4"
NAVY, GOLD = "#2F4A8A", "#FFE08A"
INK = "#3B4A7A"
STAR, HEART, MINT, CORAL = "#FFD166", "#FF8FAB", "#7ED9B9", "#FF9E8A"


def g(cx, cy, body, s=1.0, rot=0.0, extra=""):
    return f'<g transform="translate({cx:.1f} {cy:.1f}) rotate({rot:.1f}) scale({s:.3f})"{extra}>{body}</g>'


# ---------------------------------------------------------------------------
# Things seen from straight above, drawn about the origin, about 240 px across.

def open_suitcase():
    w, h, gap = 112, 214, 12
    out = []
    # The hinge between the halves, and the handle on the base's outer edge.
    out.append(f'<rect x="{-gap / 2 - 2}" y="-80" width="{gap + 4}" height="160" fill="{CASE_DEEP}"/>')
    out.append(f'<rect x="{-gap / 2 - w - 15}" y="-30" width="22" height="60" rx="11" fill="{INK}"/>')
    for x0 in (-gap / 2 - w, gap / 2):
        out.append(f'<rect x="{x0}" y="{-h / 2}" width="{w}" height="{h}" rx="26" fill="{CASE}" '
                   f'stroke="{CASE_DEEP}" stroke-width="5"/>')
        out.append(f'<rect x="{x0 + 13}" y="{-h / 2 + 13}" width="{w - 26}" height="{h - 26}" rx="16" '
                   f'fill="{CASE_LINING}"/>')
    # Packed things in the base: a folded top, a rolled tee and a little pouch.
    bx = -gap / 2 - w + 22
    out.append(f'<rect x="{bx}" y="-82" width="68" height="62" rx="10" fill="{CORAL}"/>')
    out.append(f'<path d="M{bx + 22},-82 L{bx + 34},-66 L{bx + 46},-82" fill="none" stroke="#FFFFFF" '
               'stroke-width="5" stroke-linejoin="round"/>')
    out.append(f'<rect x="{bx}" y="-8" width="68" height="34" rx="17" fill="{MINT}"/>')
    out.append(f'<rect x="{bx}" y="38" width="68" height="46" rx="12" fill="{STAR}"/>')
    out.append(f'<line x1="{bx + 8}" y1="50" x2="{bx + 60}" y2="50" stroke="#FFFFFF" stroke-width="4" '
               'stroke-linecap="round" stroke-dasharray="1 8"/>')
    # The lid: a zipped mesh pocket and crossed straps.
    lx = gap / 2 + 13
    out.append(f'<rect x="{lx + 8}" y="-80" width="{w - 42}" height="74" rx="10" fill="#D4E9FB"/>')
    out.append(f'<line x1="{lx + 14}" y1="-72" x2="{lx + w - 40}" y2="-72" stroke="{CASE_DEEP}" stroke-width="4" '
               'stroke-linecap="round" stroke-dasharray="2 6"/>')
    out.append(f'<path d="M{lx + 6},12 L{lx + w - 32},88 M{lx + w - 32},12 L{lx + 6},88" stroke="{CASE_LIGHT}" '
               f'stroke-width="9" stroke-linecap="round"/>')
    out.append(f'<circle cx="{lx + (w - 26) / 2}" cy="50" r="8" fill="{CASE_DEEP}"/>')
    return "".join(out)


def backpack():
    out = []
    body = "M-90,112 L-90,-30 C-90,-96 -52,-114 0,-114 C52,-114 90,-96 90,-30 L90,112 Q90,124 78,124 L-78,124 Q-90,124 -90,112 Z"
    out.append(f'<path d="M-24,-110 C-24,-148 24,-148 24,-110" fill="none" stroke="{PACK_DEEP}" stroke-width="12" '
               'stroke-linecap="round"/>')
    out.append(f'<path d="{body}" fill="{PACK}" stroke="{PACK_DEEP}" stroke-width="6" stroke-linejoin="round"/>')
    out.append('<path d="M-70,-26 C-70,-80 -40,-94 0,-94 C40,-94 70,-80 70,-26" fill="none" stroke="#FFFFFF" '
               'stroke-width="5" stroke-linecap="round" stroke-dasharray="2 9" opacity="0.9"/>')
    out.append(f'<rect x="-64" y="16" width="128" height="88" rx="26" fill="{PACK_LIGHT}" stroke="{PACK_DEEP}" '
               'stroke-width="5"/>')
    out.append('<line x1="-46" y1="36" x2="46" y2="36" stroke="#FFFFFF" stroke-width="5" stroke-linecap="round"/>')
    out.append(f'<rect x="34" y="30" width="10" height="22" rx="4" fill="{INK}"/>')
    out.append(f'<path d="{make_icon.star_path(-40, -36, 22, 10)}" fill="{STAR}" stroke="#FFFFFF" stroke-width="4" '
               'stroke-linejoin="round"/>')
    return "".join(out)


def shirt(checked=True):
    out = []
    body = '<rect x="-88" y="-104" width="176" height="216" rx="18"/>'
    out.append(f'<g fill="{SHIRT}" stroke="{SHIRT_DEEP}" stroke-width="5">{body}</g>')
    if checked:
        # Gingham: light stripes both ways; the crossings come out lightest.
        stripes = []
        for i in range(-4, 5):
            stripes.append(f'<rect x="{i * 22 - 7}" y="-104" width="11" height="216" fill="#FFFFFF" opacity="0.28"/>')
            if -104 <= i * 24 <= 104:
                stripes.append(f'<rect x="-88" y="{i * 24 - 6}" width="176" height="11" fill="#FFFFFF" opacity="0.28"/>')
        out.append('<clipPath id="shirtclip"><rect x="-86" y="-102" width="172" height="212" rx="16"/></clipPath>')
        out.append(f'<g clip-path="url(#shirtclip)">{"".join(stripes)}</g>')
    out.append(f'<line x1="0" y1="-66" x2="0" y2="110" stroke="{SHIRT_DEEP}" stroke-width="10"/>')
    for y in (-34, 6, 46, 86):
        out.append(f'<circle cx="0" cy="{y}" r="6" fill="#FFFFFF"/>')
    # Collar: the neck band and two white wings.
    out.append(f'<path d="M-40,-104 Q0,-74 40,-104" fill="none" stroke="{SHIRT_DEEP}" stroke-width="10"/>')
    out.append('<path d="M-44,-106 L-2,-58 L-10,-106 Z" fill="#FFFFFF" stroke="#E3E8F2" stroke-width="3" '
               'stroke-linejoin="round"/>')
    out.append('<path d="M44,-106 L2,-58 L10,-106 Z" fill="#FFFFFF" stroke="#E3E8F2" stroke-width="3" '
               'stroke-linejoin="round"/>')
    out.append(f'<rect x="-66" y="-40" width="40" height="34" rx="6" fill="none" stroke="{SHIRT_DEEP}" '
               'stroke-width="4"/>')
    return "".join(out)


def passport():
    out = []
    # A boarding pass tucked behind it.
    out.append('<g transform="rotate(14)"><rect x="-58" y="-118" width="150" height="190" rx="12" fill="#FFFFFF" '
               'stroke="#E9E0D6" stroke-width="3"/>'
               f'<rect x="-58" y="-118" width="150" height="34" rx="12" fill="{CORAL}"/>'
               f'<rect x="-58" y="-96" width="150" height="12" fill="{CORAL}"/>'
               + "".join(f'<rect x="{44 + i * 7}" y="-70" width="{3 + (i % 3)}" height="38" fill="{INK}"/>'
                         for i in range(6))
               + '</g>')
    out.append(f'<rect x="-70" y="-92" width="140" height="190" rx="14" fill="{NAVY}" stroke="#22386E" '
               'stroke-width="4"/>')
    out.append(f'<circle cx="0" cy="-12" r="34" fill="none" stroke="{GOLD}" stroke-width="7"/>')
    out.append(f'<path d="M-34,-12 L34,-12 M0,-46 Q24,-12 0,22 Q-24,-12 0,-46" fill="none" stroke="{GOLD}" '
               'stroke-width="5"/>')
    out.append(f'<rect x="-36" y="44" width="72" height="10" rx="5" fill="{GOLD}"/>')
    out.append(f'<rect x="-24" y="64" width="48" height="8" rx="4" fill="{GOLD}" opacity="0.7"/>')
    return "".join(out)


def sunglasses():
    frame = HEART
    lens = "M-46,-34 C-12,-34 -4,-26 -4,-4 C-4,26 -22,40 -46,40 C-74,40 -92,22 -92,-4 C-92,-26 -80,-34 -46,-34 Z"
    out = []
    # Arms folded across the back of the lenses.
    out.append(f'<path d="M-96,-18 L70,-42 M96,-18 L-70,-42" stroke="#F7B7C9" stroke-width="9" stroke-linecap="round"/>')
    for sx in (-1, 1):
        t = f' transform="translate({sx * 6} 0) scale({sx} 1) translate(0 0)"'
        out.append(f'<g{t}><path d="{lens}" fill="#2B2230" stroke="{frame}" stroke-width="11"/>'
                   '<path d="M-70,-14 C-64,-22 -54,-24 -44,-22" fill="none" stroke="#FFFFFF" stroke-width="7" '
                   'stroke-linecap="round" opacity="0.55"/></g>')
    out.append(f'<path d="M-10,-24 Q0,-38 10,-24" fill="none" stroke="{frame}" stroke-width="10" '
               'stroke-linecap="round"/>')
    return "".join(out)


def sneaker(flip=False):
    shoe = ("M0,-118 C40,-118 46,-64 44,-22 C42,30 38,82 32,106 C24,122 -24,122 -32,106 "
            "C-38,82 -42,30 -44,-22 C-46,-64 -40,-118 0,-118 Z")
    out = [f'<path d="{shoe}" fill="#F1ECE6" stroke="#D8CFC5" stroke-width="5" transform="scale(1.08 1.04)"/>',
           f'<path d="{shoe}" fill="#FFFFFF"/>',
           f'<path d="M-40,-70 C-30,-112 30,-112 40,-70 C24,-84 -24,-84 -40,-70 Z" fill="{CORAL}"/>',
           f'<rect x="-20" y="-58" width="40" height="96" rx="14" fill="{PACK_LIGHT}"/>']
    for y in (-44, -22, 0, 22):
        out.append(f'<path d="M-16,{y} L16,{y + 10} M16,{y} L-16,{y + 10}" stroke="#FFFFFF" stroke-width="5" '
                   'stroke-linecap="round"/>')
    out.append(f'<ellipse cx="0" cy="74" rx="22" ry="26" fill="{INK}"/>')
    out.append(f'<path d="M{"-" if not flip else ""}40,10 C{"-" if not flip else ""}30,40 '
               f'{"-" if not flip else ""}30,70 {"-" if not flip else ""}36,96" fill="none" stroke="{MINT}" '
               'stroke-width="9" stroke-linecap="round"/>')
    return "".join(out)


def sneakers():
    return g(-52, 4, sneaker(), 0.92, -6) + g(56, -4, sneaker(flip=True), 0.92, 8)


def duffel():
    out = [f'<rect x="-124" y="-70" width="248" height="140" rx="64" fill="#3B5B8A" stroke="#2C4670" stroke-width="5"/>',
           '<rect x="-104" y="-50" width="208" height="100" rx="46" fill="#4C6FA3"/>']
    for x in (-54, 54):
        out.append(f'<rect x="{x - 10}" y="-70" width="20" height="140" fill="#2C4670"/>')
    out.append(f'<line x1="-92" y1="0" x2="92" y2="0" stroke="{STAR}" stroke-width="6" stroke-linecap="round" '
               'stroke-dasharray="3 8"/>')
    out.append(f'<rect x="80" y="-8" width="26" height="16" rx="5" fill="{STAR}"/>')
    out.append('<path d="M-54,-12 C-54,-64 54,-64 54,-12" fill="none" stroke="#24395E" stroke-width="16" '
               'stroke-linecap="round"/>')
    out.append(f'<circle cx="-124" cy="0" r="20" fill="#2C4670"/><circle cx="124" cy="0" r="20" fill="#2C4670"/>')
    return "".join(out)


def closed_suitcase():
    out = [f'<rect x="-36" y="-144" width="72" height="26" rx="12" fill="{INK}"/>',
           f'<circle cx="-70" cy="126" r="13" fill="{INK}"/><circle cx="70" cy="126" r="13" fill="{INK}"/>',
           f'<rect x="-94" y="-124" width="188" height="248" rx="36" fill="{CASE}" stroke="{CASE_DEEP}" stroke-width="6"/>']
    for x in (-46, 0, 46):
        out.append(f'<line x1="{x}" y1="-92" x2="{x}" y2="92" stroke="{CASE_LIGHT}" stroke-width="14" '
                   'stroke-linecap="round"/>')
        out.append(f'<line x1="{x - 3}" y1="-92" x2="{x - 3}" y2="92" stroke="#FFFFFF" stroke-width="4" '
                   'stroke-linecap="round" opacity="0.9"/>')
    out.append(f'<path d="{make_icon.star_path(-40, -52, 30, 13)}" fill="{STAR}" stroke="#FFFFFF" stroke-width="6" '
               'stroke-linejoin="round"/>')
    out.append(f'<path d="{make_icon.heart_path(36, 34, 26)}" fill="{HEART}" stroke="#FFFFFF" stroke-width="6" '
               'stroke-linejoin="round"/>')
    return "".join(out)


# ---------------------------------------------------------------------------
# The tile around a drawing.

def frame(inner, bg=SHERBET, tint=SHADOW_TINT, extra_defs=""):
    sigma = make_icon.SHADOW_BLUR_RADIUS / 2
    defs = (
        '<linearGradient id="bg" x1="0" y1="0" x2="0.35" y2="1">'
        f'<stop offset="0" stop-color="{bg[0]}"/><stop offset="1" stop-color="{bg[1]}"/></linearGradient>'
        '<radialGradient id="glow" cx="0.30" cy="0.18" r="0.75"><stop offset="0" stop-color="#FFFFFF" '
        'stop-opacity="0.45"/><stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></radialGradient>'
        '<linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF" '
        'stop-opacity="0.22"/><stop offset="0.40" stop-color="#FFFFFF" stop-opacity="0.03"/>'
        '<stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></linearGradient>'
        '<linearGradient id="edge" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#FFFFFF" '
        'stop-opacity="0.75"/><stop offset="0.5" stop-color="#FFFFFF" stop-opacity="0.12"/>'
        '<stop offset="1" stop-color="#FFFFFF" stop-opacity="0.35"/></linearGradient>'
        f'<clipPath id="clip"><path d="{TILE}"/></clipPath>'
        '<filter id="shadow" x="-20%" y="-20%" width="140%" height="140%">'
        f'<feGaussianBlur in="SourceAlpha" stdDeviation="{sigma}"/><feOffset dy="{make_icon.SHADOW_OFFSET_Y}"/>'
        f'<feComponentTransfer><feFuncA type="linear" slope="{make_icon.SHADOW_OPACITY}"/></feComponentTransfer>'
        '<feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge></filter>'
        '<filter id="objshadow" x="-30%" y="-30%" width="160%" height="160%">'
        '<feGaussianBlur in="SourceAlpha" stdDeviation="10"/><feOffset dx="0" dy="10"/>'
        f'<feFlood flood-color="{tint}" flood-opacity="0.35"/><feComposite operator="in" in2="SourceAlpha"/>'
        '<feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge></filter>'
        '<filter id="soft" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="12"/></filter>'
        + extra_defs
    )
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
            f'<defs>{defs}</defs>'
            f'<g filter="url(#shadow)"><path d="{TILE}" fill="url(#bg)"/></g>'
            '<g clip-path="url(#clip)">'
            '<rect x="100" y="100" width="824" height="824" fill="url(#glow)"/>'
            f'{inner}'
            '<rect x="100" y="100" width="824" height="824" fill="url(#sheen)"/>'
            '</g>'
            f'<path d="{TILE}" fill="none" stroke="url(#edge)" stroke-width="6"/></svg>\n')


# The four cells: top-left, top-right, bottom-left, bottom-right.
CELL, GAP = 322, 34
X0 = 512 - CELL - GAP / 2
CELLS = [(X0 + c * (CELL + GAP), X0 + r * (CELL + GAP)) for r in (0, 1) for c in (0, 1)]


def centre(i):
    x, y = CELLS[i]
    return x + CELL / 2, y + CELL / 2


# ---------------------------------------------------------------------------
# A: platforms, straight down.

def option_a():
    inner = []
    for x, y in CELLS:
        inner.append(f'<rect x="{x}" y="{y + 10}" width="{CELL}" height="{CELL}" rx="54" fill="{SHADOW_TINT}" '
                     'opacity="0.18" filter="url(#soft)"/>')
        inner.append(f'<rect x="{x}" y="{y}" width="{CELL}" height="{CELL}" rx="54" fill="#FFFFFF" opacity="0.62"/>')
        inner.append(f'<rect x="{x}" y="{y}" width="{CELL}" height="{CELL}" rx="54" fill="none" stroke="#FFFFFF" '
                     'stroke-width="4" opacity="0.9"/>')
    things = [(open_suitcase(), 1.0), (shirt(), 1.0), (passport(), 1.0), (backpack(), 1.0)]
    for i, (body, s) in enumerate(things):
        cx, cy = centre(i)
        inner.append(g(cx, cy, body, s, extra=' filter="url(#objshadow)"'))
    return frame("".join(inner))


# ---------------------------------------------------------------------------
# B: the app's angled view: thick platforms, bags standing, things lying flat.

C = 0.56   # how much depth is foreshortened


def standing_suitcase(cx, base, s=1.0):
    """Standing on its wheels, front towards the viewer; `base` is where the front meets the platform."""
    w, h, top = 150 * s, 206 * s, 40 * s
    x = cx - w / 2
    y = base - h
    out = [f'<ellipse cx="{cx}" cy="{base + 4}" rx="{w * 0.62}" ry="{18 * s}" fill="{SHADOW_TINT}" opacity="0.28" '
           'filter="url(#soft)"/>',
           f'<circle cx="{x + 26 * s}" cy="{base + 2}" r="{13 * s}" fill="{INK}"/>',
           f'<circle cx="{x + w - 26 * s}" cy="{base + 2}" r="{13 * s}" fill="{INK}"/>',
           # Handle, then the top, then the front.
           f'<path d="M{cx - 30 * s},{y - top * 0.4} L{cx - 30 * s},{y - top * 0.4 - 46 * s} '
           f'Q{cx - 30 * s},{y - top * 0.4 - 58 * s} {cx - 18 * s},{y - top * 0.4 - 58 * s} '
           f'L{cx + 18 * s},{y - top * 0.4 - 58 * s} Q{cx + 30 * s},{y - top * 0.4 - 58 * s} '
           f'{cx + 30 * s},{y - top * 0.4 - 46 * s} L{cx + 30 * s},{y - top * 0.4}" fill="none" stroke="{INK}" '
           f'stroke-width="{10 * s}" stroke-linecap="round" stroke-linejoin="round"/>',
           f'<rect x="{x}" y="{y - top}" width="{w}" height="{top + 40 * s}" rx="{30 * s}" fill="{CASE_LINING}" '
           f'stroke="{CASE_DEEP}" stroke-width="{4 * s}"/>',
           f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="{30 * s}" fill="url(#casefront)" stroke="{CASE_DEEP}" '
           f'stroke-width="{5 * s}"/>']
    for f in (0.25, 0.5, 0.75):
        u = x + w * f
        out.append(f'<line x1="{u}" y1="{y + 26 * s}" x2="{u}" y2="{base - 26 * s}" stroke="{CASE_DEEP}" '
                   f'stroke-width="{12 * s}" stroke-linecap="round" opacity="0.55"/>')
        out.append(f'<line x1="{u - 3 * s}" y1="{y + 26 * s}" x2="{u - 3 * s}" y2="{base - 26 * s}" stroke="#FFFFFF" '
                   f'stroke-width="{4 * s}" stroke-linecap="round" opacity="0.9"/>')
    out.append(f'<path d="{make_icon.star_path(x + w * 0.36, y + h * 0.32, 24 * s, 11 * s)}" fill="{STAR}" '
               f'stroke="#FFFFFF" stroke-width="{5 * s}" stroke-linejoin="round"/>')
    out.append(f'<path d="{make_icon.heart_path(x + w * 0.64, y + h * 0.62, 20 * s)}" fill="{HEART}" '
               f'stroke="#FFFFFF" stroke-width="{5 * s}" stroke-linejoin="round"/>')
    return "".join(out)


def standing_backpack(cx, base, s=1.0):
    w, h = 160 * s, 196 * s
    x, y = cx - w / 2, base - h
    body = (f"M{x},{base - 12 * s} L{x},{y + 70 * s} C{x},{y + 8 * s} {x + 34 * s},{y} {cx},{y} "
            f"C{x + w - 34 * s},{y} {x + w},{y + 8 * s} {x + w},{y + 70 * s} L{x + w},{base - 12 * s} "
            f"Q{x + w},{base} {x + w - 12 * s},{base} L{x + 12 * s},{base} Q{x},{base} {x},{base - 12 * s} Z")
    out = [f'<ellipse cx="{cx}" cy="{base + 4}" rx="{w * 0.6}" ry="{18 * s}" fill="{SHADOW_TINT}" opacity="0.28" '
           'filter="url(#soft)"/>',
           f'<path d="M{cx - 22 * s},{y + 6 * s} C{cx - 22 * s},{y - 30 * s} {cx + 22 * s},{y - 30 * s} '
           f'{cx + 22 * s},{y + 6 * s}" fill="none" stroke="{PACK_DEEP}" stroke-width="{11 * s}" stroke-linecap="round"/>',
           f'<path d="{body}" fill="url(#packfront)" stroke="{PACK_DEEP}" stroke-width="{5 * s}" stroke-linejoin="round"/>',
           f'<path d="M{x + 18 * s},{y + 70 * s} C{x + 18 * s},{y + 26 * s} {x + 46 * s},{y + 18 * s} {cx},{y + 18 * s} '
           f'C{x + w - 46 * s},{y + 18 * s} {x + w - 18 * s},{y + 26 * s} {x + w - 18 * s},{y + 70 * s}" fill="none" '
           f'stroke="#FFFFFF" stroke-width="{4 * s}" stroke-dasharray="{2 * s} {8 * s}" stroke-linecap="round"/>',
           f'<rect x="{cx - 56 * s}" y="{base - 84 * s}" width="{112 * s}" height="{70 * s}" rx="{22 * s}" '
           f'fill="{PACK_LIGHT}" stroke="{PACK_DEEP}" stroke-width="{4 * s}"/>',
           f'<line x1="{cx - 40 * s}" y1="{base - 66 * s}" x2="{cx + 40 * s}" y2="{base - 66 * s}" stroke="#FFFFFF" '
           f'stroke-width="{4 * s}" stroke-linecap="round"/>',
           f'<path d="{make_icon.star_path(cx - 34 * s, y + 62 * s, 18 * s, 8 * s)}" fill="{STAR}" stroke="#FFFFFF" '
           f'stroke-width="{4 * s}" stroke-linejoin="round"/>']
    return "".join(out)


def option_b():
    depth = CELL * C
    thick = 20
    rows_y = [318, 318 + depth + thick + 76]
    cols_x = [X0, X0 + CELL + GAP]
    defs = ('<linearGradient id="casefront" x1="0" y1="0" x2="0" y2="1">'
            f'<stop offset="0" stop-color="{CASE_LIGHT}"/><stop offset="1" stop-color="{CASE}"/></linearGradient>'
            '<linearGradient id="packfront" x1="0" y1="0" x2="0" y2="1">'
            f'<stop offset="0" stop-color="{PACK_LIGHT}"/><stop offset="1" stop-color="{PACK}"/></linearGradient>')
    inner = []
    for r, top in enumerate(rows_y):
        # Each row: platforms, then what's on them (back row first, so the front row overlaps it).
        for c, x in enumerate(cols_x):
            inner.append(f'<rect x="{x}" y="{top + thick + 8}" width="{CELL}" height="{depth}" rx="34" '
                         f'fill="{SHADOW_TINT}" opacity="0.2" filter="url(#soft)"/>')
            inner.append(f'<rect x="{x}" y="{top + thick}" width="{CELL}" height="{depth}" rx="34" fill="#F3D2CF"/>')
            inner.append(f'<rect x="{x}" y="{top}" width="{CELL}" height="{depth}" rx="34" fill="#FFFFFF" '
                         'opacity="0.92"/>')
        for c, x in enumerate(cols_x):
            i = r * 2 + c
            cx, base = x + CELL / 2, top + depth * 0.62
            if i == 0:
                inner.append(standing_suitcase(cx, base, 0.76))
            elif i == 3:
                inner.append(standing_backpack(cx, base, 0.82))
            else:
                body = shirt() if i == 1 else passport()
                edge = SHIRT_DEEP if i == 1 else "#22386E"
                cy = top + depth * 0.5
                inner.append(f'<ellipse cx="{cx}" cy="{cy + 12}" rx="96" ry="40" fill="{SHADOW_TINT}" opacity="0.2" '
                             'filter="url(#soft)"/>')
                k = 0.86
                inner.append(f'<g transform="translate({cx} {cy + 7}) scale({k} {k * C})">'
                             f'<g fill="{edge}" stroke="{edge}">'
                             f'<rect x="-88" y="-104" width="176" height="216" rx="18"/></g></g>' if i == 1 else
                             f'<g transform="translate({cx + 10} {cy + 6}) scale({k} {k * C})">'
                             f'<rect x="-70" y="-92" width="140" height="190" rx="14" fill="{edge}"/></g>')
                inner.append(f'<g transform="translate({cx + (0 if i == 1 else 10)} {cy}) scale({k} {k * C})">{body}</g>')
    return frame("".join(inner), extra_defs=defs)


# ---------------------------------------------------------------------------
# C: knolling, no platforms: bold things on the tile, divided by a white cross.

def option_c():
    inner = [f'<path d="M512,170 L512,854 M170,512 L854,512" stroke="#FFFFFF" stroke-width="10" '
             'stroke-linecap="round" opacity="0.75"/>']
    things = [(closed_suitcase(), 1.12, 0), (sunglasses(), 1.25, -12), (sneakers(), 1.1, 0), (duffel(), 1.12, -38)]
    for i, (body, s, rot) in enumerate(things):
        cx, cy = centre(i)
        inner.append(g(cx, cy, body, s, rot, extra=' filter="url(#objshadow)"'))
    return frame("".join(inner))


# ---------------------------------------------------------------------------
# D: like the app: grey platforms on the Linen table, labels along their front edges, and the
# pink pin over the selected bag.

LINEN = ("#E9E2D9", "#D2C7BA")


def pin(cx, tip, s):
    teardrop = ("M0,0 C-10,-16 -40,-44 -40,-74 C-40,-98 -22,-114 0,-114 C22,-114 40,-98 40,-74 C40,-44 10,-16 0,0 Z")
    return (f'<g transform="translate({cx} {tip}) scale({s})"><path d="{teardrop}" fill="#E8508A" stroke="#FFFFFF" '
            'stroke-width="6"/><ellipse cx="-12" cy="-84" rx="10" ry="14" fill="#FFFFFF" opacity="0.55"/></g>')


def option_d():
    inner = []
    footer = 64
    for i, (x, y) in enumerate(CELLS):
        inner.append(f'<rect x="{x}" y="{y + 10}" width="{CELL}" height="{CELL}" rx="40" fill="#8A7A6A" '
                     'opacity="0.25" filter="url(#soft)"/>')
        inner.append(f'<rect x="{x}" y="{y + 8}" width="{CELL}" height="{CELL}" rx="40" fill="#D8CFC4"/>')
        inner.append(f'<rect x="{x}" y="{y}" width="{CELL}" height="{CELL}" rx="40" fill="#F4EFE9"/>')
        # A label: a bold title bar and a lighter subtitle bar, along the front edge.
        ly = y + CELL - footer / 2 - 6
        title = 92 if i in (0, 3) else 70
        inner.append(f'<rect x="{x + 30}" y="{ly}" width="{title}" height="16" rx="8" fill="#4A4440"/>')
        inner.append(f'<rect x="{x + 42 + title}" y="{ly + 2}" width="{56 if i in (0, 3) else 40}" height="12" rx="6" '
                     'fill="#A59D95"/>')
    things = [(open_suitcase(), 0.84), (shirt(checked=False), 0.8), (passport(), 0.8), (backpack(), 0.82)]
    for i, (body, s) in enumerate(things):
        cx, cy = centre(i)
        inner.append(g(cx, cy - footer / 2 + 4, body, s, extra=' filter="url(#objshadow)"'))
    cx, cy = centre(0)
    inner.append(pin(cx + 30, cy - 96, 0.62))
    return frame("".join(inner), bg=LINEN, tint="#6E5A48")


# ---------------------------------------------------------------------------

OPTIONS = [
    ("A", "Platforms", "straight down, on frosted platforms", option_a),
    ("B", "Angled", "the app's angled view: bags standing", option_b),
    ("C", "Knolling", "no platforms, bolder things", option_c),
    ("D", "Like the app", "Linen table, labels and the pin", option_d),
]


def render(svg, size):
    out = subprocess.run(["rsvg-convert", "-w", str(size), "-h", str(size)], input=svg.encode(),
                         capture_output=True, check=True).stdout
    return out


def main():
    from PIL import Image, ImageDraw, ImageFont
    bold = ImageFont.truetype("/usr/share/fonts/opentype/inter/Inter-Bold.otf", 30)
    regular = ImageFont.truetype("/usr/share/fonts/opentype/inter/Inter-Regular.otf", 22)
    cell_w, cell_h = 1000, 640
    sheet = Image.new("RGB", (cell_w * 2, cell_h * 2), "#F5F5F7")
    draw = ImageDraw.Draw(sheet)
    for n, (letter, name, note, fn) in enumerate(OPTIONS):
        svg = fn()
        (HERE / f"option-{letter.lower()}.svg").write_text(svg)
        ox, oy = (n % 2) * cell_w, (n // 2) * cell_h
        draw.text((ox + 30, oy + 22), f"{letter}  {name}", font=bold, fill="#26262B")
        draw.text((ox + 30, oy + 62), note, font=regular, fill="#6E6E73")
        x = ox + 20
        for size in (512, 128, 32, 16):
            img = Image.open(io.BytesIO(render(svg, size))).convert("RGBA")
            y = oy + 100 + (512 - size) // 2 if size < 512 else oy + 100
            sheet.paste(img, (x, y), img)
            x += size + 40
    sheet.save(HERE / "icon-options-flatlay.png")


if __name__ == "__main__":
    main()
