#!/usr/bin/env python3
"""Generate the app icon: Resources/AppIcon.svg (vector master) and
Resources/AppIcon.icns (every macOS size, rendered natively from the vector).

The design is a flatlay seen from above: a 2x2 grid of platforms on the app's
Linen table, with bags in the top-left and bottom-right cells (an open
suitcase with packed clothes, and a backpack) and other things in the
top-right and bottom-left (a folded gingham shirt, and a passport with a
boarding pass). Each thing has thickness: it's seen slightly from the front,
as in the app's angled view, so its sides show below its top, which is shaded
from a light at the top left. It was chosen as draft E from the drafts in
design/icon-options-flatlay/ (A's layout in D's colours); the first icon, a
suitcase in isometric view, was chosen from design/icon-options/.

Geometry follows Apple's macOS icon template: a 1024x1024 canvas holding an
824x824 tile (100 px transparent margin) with a 185.4 px continuous-curvature
("squircle") corner, plus a soft drop shadow. The corner is the curve UIKit
draws for continuous corners, as reverse-engineered and published by PaintCode
(https://www.paintcodeapp.com/blogpost/code-for-ios-7-rounded-rectangles).

Usage:

    python3 tools/py            # writes Resources/AppIcon.{svg,icns}
    python3 tools/py --preview  # also writes build/icon-preview.png (1024 px)
                                          # and build/icon-sizes.png (512/128/32/16 px; needs Pillow)

Requires rsvg-convert (macOS: `brew install librsvg`; Debian/Ubuntu:
`apt install librsvg2-bin`). No other dependencies for the icon itself; the
.icns is written directly (see "icns writing" below for why 16 and 32 px use
the classic formats), so Apple's iconutil is not needed.
"""

import argparse
import math
import struct
import subprocess
import sys
import tempfile
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
RESOURCES = ROOT / "Resources"


# ---------------------------------------------------------------------------
# "Sherbet": the first icon's tile colours (pale peach shading to soft pink),
# kept for the drafts in design/icon-options-flatlay/, which borrow them.

BG_TOP = "#FFF6EE"
BG_DEEP = "#F7B9C8"
SHADOW_TINT = "#C0577A"
SHERBET = (BG_TOP, BG_DEEP)

# ---------------------------------------------------------------------------
# Apple's template geometry.

TILE_ORIGIN, TILE_SIZE, CORNER_RADIUS = 100, 824, 185.4
SHADOW_BLUR_RADIUS, SHADOW_OFFSET_Y, SHADOW_OPACITY = 28, 12, 0.5

# Continuous-corner segments around the top-right corner, in units of the
# radius: (distance from the right edge, distance from the top edge).
_CORNER = [
    ("L", (1.52866471, 0.0)),
    ("C", (1.08849323, 0.0), (0.86840689, 0.0), (0.66993427, 0.06549600)),
    ("L", (0.63149399, 0.07491100)),
    ("C", (0.37282392, 0.16905899), (0.16906013, 0.37282401), (0.07491176, 0.63149399)),
    ("C", (0.0, 0.86840701), (0.0, 1.08849299), (0.0, 1.52866483)),
]


def continuous_rounded_rect(x, y, w, h, r):
    """SVG path of a rounded rectangle with Apple's continuous corners."""
    r = min(r, min(w, h) / 2 / 1.52866483)
    corners = [
        lambda u, v: (x + w - u * r, y + v * r),        # top-right
        lambda u, v: (x + w - v * r, y + h - u * r),    # bottom-right
        lambda u, v: (x + u * r, y + h - v * r),        # bottom-left
        lambda u, v: (x + v * r, y + u * r),            # top-left
    ]

    def fmt(p):
        return f"{p[0]:.2f},{p[1]:.2f}"

    d = [f"M{fmt((x + 1.52866483 * r, y))}"]
    for corner in corners:
        for seg in _CORNER:
            if seg[0] == "L":
                d.append("L" + fmt(corner(*seg[1])))
            else:
                d.append("C" + " ".join(fmt(corner(*p)) for p in seg[1:]))
    d.append("Z")
    return " ".join(d)


TILE = continuous_rounded_rect(TILE_ORIGIN, TILE_ORIGIN, TILE_SIZE, TILE_SIZE, CORNER_RADIUS)


def star_path(cx, cy, r_out, r_in, n=5):
    p = []
    for i in range(2 * n):
        r = r_out if i % 2 == 0 else r_in
        a = math.pi / n * i - math.pi / 2
        p.append((cx + r * math.cos(a), cy + r * math.sin(a)))
    return "M" + " L".join(f"{x:.1f},{y:.1f}" for x, y in p) + " Z"


def heart_path(cx, cy, s):
    return (f"M{cx:.1f},{cy + s * 0.9:.1f} C{cx - s * 1.4:.1f},{cy:.1f} {cx - s * 0.8:.1f},{cy - s * 1.0:.1f} "
            f"{cx:.1f},{cy - s * 0.35:.1f} C{cx + s * 0.8:.1f},{cy - s * 1.0:.1f} {cx + s * 1.4:.1f},{cy:.1f} "
            f"{cx:.1f},{cy + s * 0.9:.1f} Z")


# ---------------------------------------------------------------------------
# The drawing (draft E).

# Object colours, from the app's catalogue where it has one.
CASE, CASE_DEEP, CASE_LIGHT, CASE_LINING = "#9CCBF2", "#6AA3DB", "#BFE1FF", "#EAF5FF"
PACK, PACK_DEEP, PACK_LIGHT = "#F4A6A6", "#DE7F88", "#F9C6C3"
SHIRT, SHIRT_DEEP = "#8DB6E6", "#5F8CC4"
NAVY, GOLD = "#2F4A8A", "#FFE08A"
INK = "#3B4A7A"
STAR, HEART, MINT, CORAL = "#FFD166", "#FF8FAB", "#7ED9B9", "#FF9E8A"
# The app's Linen table: the tile's gradient, top to bottom.
LINEN = ("#E9E2D9", "#D2C7BA")


def g(cx, cy, body, s=1.0, rot=0.0, extra=""):
    return f'<g transform="translate({cx:.1f} {cy:.1f}) rotate({rot:.1f}) scale({s:.3f})"{extra}>{body}</g>'


# ---------------------------------------------------------------------------
# Things seen from straight above, drawn about the origin, about 240 px across.


def frame(inner, bg=SHERBET, tint=SHADOW_TINT, extra_defs=""):
    sigma = SHADOW_BLUR_RADIUS / 2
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
        f'<feGaussianBlur in="SourceAlpha" stdDeviation="{sigma}"/><feOffset dy="{SHADOW_OFFSET_Y}"/>'
        f'<feComponentTransfer><feFuncA type="linear" slope="{SHADOW_OPACITY}"/></feComponentTransfer>'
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


E_TINT = "#6E5A48"


def ext(d, depth, side, step=1.5, layers=None):
    """The sides of a shape with outline `d`, `depth` px thick: copies stepping down the screen.
    `layers` optionally colours the side in bands, as [(from, to, colour)] in px from the top."""
    out = []
    k = depth
    while k > 0:
        colour = side
        for a, b, c in layers or []:
            if a <= k <= b:
                colour = c
        out.append(f'<path d="{d}" transform="translate(0 {k:.1f})" fill="{colour}"/>')
        k -= step
    return "".join(out)


def rr(x, y, w, h, r):
    """A rounded rectangle as a path."""
    r = min(r, w / 2, h / 2)
    return (f"M{x + r},{y} H{x + w - r} A{r},{r} 0 0 1 {x + w},{y + r} V{y + h - r} A{r},{r} 0 0 1 {x + w - r},{y + h} "
            f"H{x + r} A{r},{r} 0 0 1 {x},{y + h - r} V{y + r} A{r},{r} 0 0 1 {x + r},{y} Z")


def top(d, fill, uid, highlight=0.5, rim="#FFFFFF"):
    """A top face: its fill, a soft highlight at the top left, and a light rim along the top edge."""
    return (f'<path d="{d}" fill="{fill}"/>'
            f'<clipPath id="c{uid}"><path d="{d}"/></clipPath>'
            f'<g clip-path="url(#c{uid})"><path d="{d}" fill="url(#gloss)" opacity="{highlight}"/>'
            f'<path d="{d}" fill="none" stroke="{rim}" stroke-width="7" opacity="0.45" transform="translate(2 3)"/>'
            '</g>')


def grad(uid, light, deep, x2=0.7, y2=1):
    return (f'<linearGradient id="{uid}" x1="0" y1="0" x2="{x2}" y2="{y2}">'
            f'<stop offset="0" stop-color="{light}"/><stop offset="1" stop-color="{deep}"/></linearGradient>')


E_DEFS = (
    '<radialGradient id="gloss" cx="0.25" cy="0.15" r="0.75"><stop offset="0" stop-color="#FFFFFF" '
    'stop-opacity="0.85"/><stop offset="0.45" stop-color="#FFFFFF" stop-opacity="0.18"/>'
    '<stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></radialGradient>'
    '<filter id="contact" x="-40%" y="-40%" width="180%" height="180%"><feGaussianBlur stdDeviation="9"/></filter>'
    '<filter id="inner" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="5"/></filter>'
    + grad("eCase", "#D3EBFF", CASE) + grad("eLining", "#FFFFFF", "#DDEEFC")
    + grad("eShirt", "#B5D2F2", SHIRT) + grad("eNavy", "#4864A8", NAVY) + grad("ePass", "#FFFFFF", "#F1ECE6")
    + grad("eCoral", "#FFC2B4", CORAL) + grad("eStar", "#FFE6A3", STAR) + grad("ePocket", "#FCDDDA", PACK_LIGHT)
    + '<radialGradient id="ePack" cx="0.35" cy="0.28" r="0.85"><stop offset="0" stop-color="#FBD0CD"/>'
    f'<stop offset="0.6" stop-color="{PACK}"/><stop offset="1" stop-color="#EC9098"/></radialGradient>'
    '<linearGradient id="eRoll" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#5FC4A2"/>'
    '<stop offset="0.35" stop-color="#C4F1E2"/><stop offset="1" stop-color="#4DB08F"/></linearGradient>'
)


def contact(d, dx=6, dy=16, opacity=0.38):
    return (f'<path d="{d}" transform="translate({dx} {dy})" fill="{E_TINT}" opacity="{opacity}" '
            'filter="url(#contact)"/>')


def e_open_suitcase():
    w, h, gap, depth = 112, 208, 12, 22
    out = []
    left, right = rr(-gap / 2 - w, -h / 2, w, h, 26), rr(gap / 2, -h / 2, w, h, 26)
    out.append(contact(rr(-gap / 2 - w, -h / 2, 2 * w + gap, h, 26), dy=depth + 6))
    # Handle on the base's outer edge, then the shells' sides, then their rims.
    handle = rr(-gap / 2 - w - 16, -32, 26, 64, 12)
    out.append(ext(handle, 14, "#2A3660") + top(handle, INK, "eh", 0.4))
    out.append(f'<rect x="{-gap / 2 - 2}" y="-78" width="{gap + 4}" height="{156 + depth}" fill="{CASE_DEEP}"/>')
    for i, d in enumerate((left, right)):
        out.append(ext(d, depth, CASE_DEEP, layers=[(depth - 4, depth, "#5A92CB")]))
        out.append(top(d, "url(#eCase)", f"es{i}", 0.55))
    # Linings, sunk into the shells: an inner shadow along the top and left.
    for i, x0 in enumerate((-gap / 2 - w, gap / 2)):
        lin = rr(x0 + 13, -h / 2 + 13, w - 26, h - 26, 16)
        out.append(f'<path d="{lin}" fill="url(#eLining)"/>')
        out.append(f'<clipPath id="cl{i}"><path d="{lin}"/></clipPath>'
                   f'<g clip-path="url(#cl{i})"><path d="{lin}" fill="none" stroke="{CASE_DEEP}" stroke-width="16" '
                   'opacity="0.45" transform="translate(-4 -6)" filter="url(#inner)"/></g>')
    # Packed in the base: a folded top, a rolled tee and a little pouch, each with its own thickness.
    bx = -gap / 2 - w + 22
    folded = rr(bx, -80, 68, 58, 10)
    out.append(contact(folded, 3, 6, 0.3) + ext(folded, 9, "#E8826E") + top(folded, "url(#eCoral)", "ef", 0.45))
    out.append(f'<path d="M{bx + 22},-80 L{bx + 34},-64 L{bx + 46},-80" fill="none" stroke="#FFFFFF" '
               'stroke-width="5" stroke-linejoin="round"/>')
    roll = rr(bx, -10, 68, 34, 17)
    out.append(contact(roll, 3, 7, 0.3) + f'<path d="{roll}" fill="url(#eRoll)"/>')
    out.append(f'<ellipse cx="{bx + 6}" cy="7" rx="6" ry="15" fill="#3FA383"/>'
               f'<path d="M{bx + 4},0 Q{bx + 10},7 {bx + 4},14" fill="none" stroke="#C4F1E2" stroke-width="2.5"/>')
    pouch = rr(bx, 40, 68, 42, 12)
    out.append(contact(pouch, 3, 6, 0.3) + ext(pouch, 10, "#E7B240") + top(pouch, "url(#eStar)", "ep", 0.5))
    out.append(f'<line x1="{bx + 8}" y1="50" x2="{bx + 60}" y2="50" stroke="#FFFFFF" stroke-width="4" '
               'stroke-linecap="round" stroke-dasharray="1 8"/>')
    # The lid: a zipped mesh pocket and crossed straps casting small shadows.
    lx = gap / 2 + 13
    pocket = rr(lx + 8, -78, w - 42, 72, 10)
    out.append(contact(pocket, 2, 4, 0.2) + ext(pocket, 4, "#A9CDEF") + f'<path d="{pocket}" fill="#D4E9FB"/>')
    out.append(f'<line x1="{lx + 14}" y1="-70" x2="{lx + w - 40}" y2="-70" stroke="{CASE_DEEP}" stroke-width="4" '
               'stroke-linecap="round" stroke-dasharray="2 6"/>')
    straps = f"M{lx + 6},12 L{lx + w - 32},86 M{lx + w - 32},12 L{lx + 6},86"
    out.append(f'<path d="{straps}" stroke="{E_TINT}" stroke-width="10" stroke-linecap="round" opacity="0.25" '
               'transform="translate(2 4)" filter="url(#contact)"/>')
    out.append(f'<path d="{straps}" stroke="#86B9E6" stroke-width="10" stroke-linecap="round"/>'
               f'<path d="{straps}" stroke="#E6F3FF" stroke-width="3" stroke-linecap="round" transform="translate(-1 -2)"/>')
    out.append(f'<circle cx="{lx + (w - 26) / 2}" cy="51" r="9" fill="{CASE_DEEP}"/>'
               f'<circle cx="{lx + (w - 26) / 2 - 2}" cy="48" r="3" fill="#FFFFFF" opacity="0.7"/>')
    return g(0, -depth / 2, "".join(out))


def e_shirt():
    depth = 16
    body = rr(-88, -104, 176, 214, 20)
    out = [contact(body, dy=depth + 6),
           ext(body, depth, SHIRT_DEEP, layers=[(5, 6.5, "#9DBFE8"), (10, 11.5, "#9DBFE8"), (depth - 3, depth, "#4E79AE")]),
           top(body, "url(#eShirt)", "esh", 0.6)]
    stripes = []
    for i in range(-4, 5):
        stripes.append(f'<rect x="{i * 22 - 7}" y="-104" width="11" height="214" fill="#FFFFFF" opacity="0.26"/>')
        if -104 <= i * 24 <= 104:
            stripes.append(f'<rect x="-88" y="{i * 24 - 6}" width="176" height="11" fill="#FFFFFF" opacity="0.26"/>')
    out.append(f'<g clip-path="url(#cesh)">{"".join(stripes)}</g>')
    # Placket, buttons with small shadows, the neck band and raised collar wings.
    out.append(f'<line x1="0" y1="-66" x2="0" y2="110" stroke="{SHIRT_DEEP}" stroke-width="10"/>')
    for y in (-34, 6, 46, 86):
        out.append(f'<circle cx="1.5" cy="{y + 2.5}" r="6.5" fill="{E_TINT}" opacity="0.35"/>'
                   f'<circle cx="0" cy="{y}" r="6.5" fill="#FFFFFF"/>')
    out.append(f'<path d="M-40,-104 Q0,-72 40,-104" fill="none" stroke="#3E6AA4" stroke-width="12"/>')
    for sx in (-1, 1):
        wing = f"M{sx * 46},-106 L{sx * 2},-56 L{sx * 10},-106 Z"
        out.append(f'<path d="{wing}" fill="{E_TINT}" opacity="0.3" transform="translate(3 6)" filter="url(#contact)"/>'
                   + ext(wing, 4, "#D5DDEB", step=1) +
                   f'<path d="{wing}" fill="#FFFFFF" stroke="#E3E8F2" stroke-width="2" stroke-linejoin="round"/>')
    out.append(f'<path d="{rr(-66, -40, 40, 34, 6)}" fill="none" stroke="{SHIRT_DEEP}" stroke-width="4"/>')
    return g(0, -depth / 2, "".join(out))


def e_passport():
    out = []
    # The boarding pass, thin, tucked behind at an angle.
    bp = rr(-58, -118, 150, 188, 12)
    pass_parts = (contact(bp, 4, 8, 0.3) + ext(bp, 3, "#DCD3C8", step=1) + top(bp, "url(#ePass)", "ebp", 0.3)
                  + f'<path d="M-58,-106 A12,12 0 0 1 -46,-118 H80 A12,12 0 0 1 92,-106 V-84 H-58 Z" fill="{CORAL}"/>'
                  + "".join(f'<rect x="{44 + i * 7}" y="-70" width="{3 + (i % 3)}" height="38" fill="{INK}"/>'
                            for i in range(6)))
    out.append(f'<g transform="rotate(14)">{pass_parts}</g>')
    # The passport: covers and pages along its edge, the emblem embossed in gold.
    pp = rr(-70, -92, 140, 188, 14)
    out.append(contact(pp, dy=18) + ext(pp, 12, NAVY, step=1,
                                        layers=[(3, 9.5, "#F4ECDC"), (9.5, 12, "#1F3366")]))
    out.append(top(pp, "url(#eNavy)", "epp", 0.35, rim="#9FB2E0"))
    emblem = ('<circle cx="0" cy="-14" r="34" fill="none" stroke-width="7"/>'
              '<path d="M-34,-14 L34,-14 M0,-48 Q24,-14 0,20 Q-24,-14 0,-48" fill="none" stroke-width="5"/>'
              '<rect x="-36" y="42" width="72" height="10" rx="5" stroke="none"/>')
    out.append(f'<g stroke="#1B2D5C" fill="#1B2D5C" transform="translate(1.5 2.5)">{emblem}</g>'
               f'<g stroke="{GOLD}" fill="{GOLD}">{emblem}</g>'
               f'<rect x="-24" y="62" width="48" height="8" rx="4" fill="{GOLD}" opacity="0.7"/>')
    return g(0, -8, "".join(out))


def e_backpack():
    depth = 28
    body = ("M-90,108 L-90,-30 C-90,-96 -52,-114 0,-114 C52,-114 90,-96 90,-30 L90,108 "
            "Q90,120 78,120 L-78,120 Q-90,120 -90,108 Z")
    out = [contact(body, dy=depth + 8)]
    # The grab loop, a little tube: dark underneath, lighter on top.
    loop = "M-24,-108 C-24,-150 24,-150 24,-108"
    out.append(f'<path d="{loop}" fill="none" stroke="#B85F69" stroke-width="15" stroke-linecap="round" '
               'transform="translate(0 6)"/>'
               f'<path d="{loop}" fill="none" stroke="{PACK_DEEP}" stroke-width="13" stroke-linecap="round"/>'
               f'<path d="{loop}" fill="none" stroke="#FBD0CD" stroke-width="4" stroke-linecap="round" '
               'transform="translate(-2 -3)"/>')
    out.append(ext(body, depth, PACK_DEEP, layers=[(depth - 6, depth, "#C96B76"), (8, 10, "#E89AA0")]))
    out.append(top(body, "url(#ePack)", "ebk", 0.55))
    out.append('<path d="M-70,-26 C-70,-80 -40,-94 0,-94 C40,-94 70,-80 70,-26" fill="none" stroke="#FFFFFF" '
               'stroke-width="5" stroke-linecap="round" stroke-dasharray="2 9" opacity="0.9"/>')
    pocket = rr(-64, 14, 128, 88, 26)
    out.append(contact(pocket, 3, 10, 0.35) + ext(pocket, 10, PACK_DEEP) + top(pocket, "url(#ePocket)", "epk", 0.5))
    out.append('<line x1="-46" y1="34" x2="46" y2="34" stroke="#FFFFFF" stroke-width="5" stroke-linecap="round"/>'
               f'<rect x="34" y="28" width="10" height="24" rx="4" fill="{INK}"/>')
    star = star_path(-40, -36, 23, 10)
    out.append(ext(star, 3, "#E7B240", step=1)
               + f'<path d="{star}" fill="url(#eStar)" stroke="#FFFFFF" stroke-width="4" stroke-linejoin="round"/>')
    return g(0, -depth / 2 + 4, "".join(out))


def icon_svg():
    """The whole icon, as an SVG document."""
    inner = []
    thick = 12
    for x, y in CELLS:
        inner.append(f'<rect x="{x}" y="{y + thick + 6}" width="{CELL}" height="{CELL}" rx="46" fill="#7A6654" '
                     'opacity="0.28" filter="url(#soft)"/>')
        inner.append(f'<rect x="{x}" y="{y + thick}" width="{CELL}" height="{CELL}" rx="46" fill="#CFC4B7"/>')
        inner.append(f'<rect x="{x}" y="{y}" width="{CELL}" height="{CELL}" rx="46" fill="url(#ePlatform)"/>')
        inner.append(f'<rect x="{x + 2}" y="{y + 2}" width="{CELL - 4}" height="{CELL - 4}" rx="44" fill="none" '
                     'stroke="#FFFFFF" stroke-width="3" opacity="0.8"/>')
    things = [(e_open_suitcase(), 0.98), (e_shirt(), 0.95), (e_passport(), 0.95), (e_backpack(), 0.95)]
    for i, (body, s) in enumerate(things):
        cx, cy = centre(i)
        inner.append(g(cx, cy, body, s))
    defs = E_DEFS + grad("ePlatform", "#FBF8F4", "#EEE7DF", 0.3, 1)
    return frame("".join(inner), bg=LINEN, tint=E_TINT, extra_defs=defs)


# ---------------------------------------------------------------------------
# .icns writing (adapted from QDVC Articulate, commit 6d20951).
#
# 16 and 32 px are written in the classic formats: run-length-encoded RGB
# ("is32", "il32") plus an 8-bit alpha mask ("s8mk", "l8mk"). Every macOS
# version decodes them the same way. Do NOT store PNG under "icp4"/"icp5"
# for those sizes: Apple defines those codes as PNG, JPEG 2000 *or* raw RGB,
# and some drawing paths (Finder's list view, for one) read the PNG bytes as
# raw RGB, which shows as coloured noise at 16 px. Larger sizes are PNG under
# the codes iconutil uses for them.

LEGACY_ELEMENTS = [("is32", "s8mk", 16), ("il32", "l8mk", 32)]
PNG_ELEMENTS = [
    ("ic11", 32), ("ic12", 64),           # 16@2x, 32@2x
    ("ic07", 128), ("ic13", 256),          # 128, 128@2x
    ("ic08", 256), ("ic14", 512),          # 256, 256@2x
    ("ic09", 512), ("ic10", 1024),         # 512, 512@2x
]
SIZES = sorted({s for *_, s in LEGACY_ELEMENTS} | {s for _, s in PNG_ELEMENTS})


def decode_png_rgba(data):
    """Pixels of an 8-bit, non-interlaced RGBA PNG (what rsvg-convert writes)
    as a list of rows of (r, g, b, a). Standard library only."""
    if data[:8] != b"\x89PNG\r\n\x1a\n":
        raise ValueError("not a PNG")
    pos, idat, header = 8, b"", None
    while pos < len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            header = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT":
            idat += body
        pos += 12 + length
    width, height, depth, colour, _, _, interlace = header
    if (depth, colour, interlace) != (8, 6, 0):
        raise ValueError(f"unsupported PNG layout (depth {depth}, colour type {colour}, interlace {interlace})")
    raw = zlib.decompress(idat)
    stride, bpp = width * 4, 4
    rows, previous, i = [], bytearray(stride), 0
    for _ in range(height):
        filter_type = raw[i]
        line = bytearray(raw[i + 1:i + 1 + stride])
        i += 1 + stride
        for x in range(stride):
            a = line[x - bpp] if x >= bpp else 0
            b = previous[x]
            c = previous[x - bpp] if x >= bpp else 0
            if filter_type == 1:
                line[x] = (line[x] + a) & 0xFF
            elif filter_type == 2:
                line[x] = (line[x] + b) & 0xFF
            elif filter_type == 3:
                line[x] = (line[x] + (a + b) // 2) & 0xFF
            elif filter_type == 4:
                p = a + b - c
                pa, pb, pc = abs(p - a), abs(p - b), abs(p - c)
                predictor = a if pa <= pb and pa <= pc else (b if pb <= pc else c)
                line[x] = (line[x] + predictor) & 0xFF
        rows.append([tuple(line[x:x + 4]) for x in range(0, stride, 4)])
        previous = line
    return rows


def icns_rle(channel):
    """Apple's icns run-length encoding of one colour channel."""
    out, i, n = bytearray(), 0, len(channel)
    while i < n:
        run = 1
        while i + run < n and run < 130 and channel[i + run] == channel[i]:
            run += 1
        if run >= 3:
            out += bytes([0x80 + run - 3, channel[i]])
            i += run
            continue
        start = i
        while i < n and i - start < 128 and not (i + 2 < n and channel[i] == channel[i + 1] == channel[i + 2]):
            i += 1
        out.append(i - start - 1)
        out += channel[start:i]
    return bytes(out)


def legacy_elements(png):
    """(RGB data, mask data) for one classic icon size."""
    pixels = [px for row in decode_png_rgba(png) for px in row]
    # Fully transparent pixels get black RGB, so they compress well and carry no stray colour.
    red = bytes(r if a else 0 for r, _, _, a in pixels)
    green = bytes(g if a else 0 for _, g, _, a in pixels)
    blue = bytes(b if a else 0 for _, _, b, a in pixels)
    mask = bytes(a for *_, a in pixels)
    return icns_rle(red) + icns_rle(green) + icns_rle(blue), mask


def render_png(svg_path, size, out_path):
    subprocess.run(["rsvg-convert", "-w", str(size), "-h", str(size), "-o", str(out_path), str(svg_path)],
                   check=True)


def write_icns(pngs_by_size, out_path):
    def element(code, data):
        return code.encode("ascii") + struct.pack(">I", len(data) + 8) + data

    chunks = b""
    for rgb_code, mask_code, size in LEGACY_ELEMENTS:
        rgb, mask = legacy_elements(pngs_by_size[size])
        chunks += element(rgb_code, rgb) + element(mask_code, mask)
    for code, size in PNG_ELEMENTS:
        chunks += element(code, pngs_by_size[size])
    out_path.write_bytes(b"icns" + struct.pack(">I", len(chunks) + 8) + chunks)




def render_sizes_sheet(svg_path, out_path):
    """The icon at 512, 128, 32 and 16 px side by side, where icons usually go wrong."""
    from PIL import Image
    sizes, pad = [512, 128, 32, 16], 24
    sheet = Image.new("RGBA", (sum(sizes) + pad * (len(sizes) + 1), 512 + 2 * pad), (246, 246, 248, 255))
    x = pad
    with tempfile.TemporaryDirectory() as tmp:
        for size in sizes:
            png = Path(tmp) / f"{size}.png"
            render_png(svg_path, size, png)
            sheet.alpha_composite(Image.open(png).convert("RGBA"), (x, pad + (512 - size) // 2))
            x += size + pad
    sheet.save(out_path)


def main():
    parser = argparse.ArgumentParser(description="Generate Resources/AppIcon.svg and AppIcon.icns.")
    parser.add_argument("--preview", action="store_true",
                        help="also write build/icon-preview.png (1024 px) and build/icon-sizes.png")
    args = parser.parse_args()

    try:
        subprocess.run(["rsvg-convert", "--version"], check=True, capture_output=True)
    except (OSError, subprocess.CalledProcessError):
        sys.exit("error: rsvg-convert not found (macOS: brew install librsvg)")

    RESOURCES.mkdir(exist_ok=True)
    svg_path = RESOURCES / "AppIcon.svg"
    svg_path.write_text(icon_svg())

    with tempfile.TemporaryDirectory() as tmp:
        pngs = {}
        for size in SIZES:
            png = Path(tmp) / f"icon_{size}.png"
            render_png(svg_path, size, png)
            pngs[size] = png.read_bytes()
        write_icns(pngs, RESOURCES / "AppIcon.icns")

    if args.preview:
        (ROOT / "build").mkdir(exist_ok=True)
        render_png(svg_path, 1024, ROOT / "build" / "icon-preview.png")
        try:
            render_sizes_sheet(svg_path, ROOT / "build" / "icon-sizes.png")
        except ImportError:
            print("note: Pillow not installed, so build/icon-sizes.png was not written")
    print(f"Wrote {svg_path.relative_to(ROOT)} and Resources/AppIcon.icns")


if __name__ == "__main__":
    main()
