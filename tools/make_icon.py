#!/usr/bin/env python3
"""Generate the app icon: Resources/AppIcon.svg (vector master) and
Resources/AppIcon.icns (every macOS size, rendered natively from the vector).

The design is a soft, rounded hard-shell suitcase in isometric view, in
pastel sky blue with travel stickers and a sunny luggage tag, with a passport
lying in front of it. It sits on a pale peach-to-pink gradient tile in the
"Sherbet" palette, drawn in the macOS 26 Liquid Glass style, like the icons
of QDVC Articulate, Meetings, Nice Mail and the other QDVC macOS apps. (Meadow,
Sage, Sea Glass, Lagoon, Dusk, Teal, Slate, Butter and Empirics' cantaloupe
are taken.) It was chosen from four drafts, which are kept in
design/icon-options/icon-options.png.

The suitcase's rounded edges are real geometry, not a filter: its outline is
the convex hull of the projected corner spheres of a box with rounded edges
(an orthographic projection turns every sphere into a circle), and each flat
face is a rounded rectangle drawn in its own plane through an SVG matrix.

Geometry follows Apple's macOS icon template: a 1024x1024 canvas holding an
824x824 tile (100 px transparent margin) with a 185.4 px continuous-curvature
("squircle") corner, plus a soft drop shadow. The corner is the curve UIKit
draws for continuous corners, as reverse-engineered and published by PaintCode
(https://www.paintcodeapp.com/blogpost/code-for-ios-7-rounded-rectangles).

Usage:

    python3 tools/make_icon.py            # writes Resources/AppIcon.{svg,icns}
    python3 tools/make_icon.py --preview  # also writes build/icon-preview.png (1024 px)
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
# Palette ("Sherbet"). The tile is pale peach shading to soft pink; the deep
# tone tints the suitcase's shadow so it stays warm rather than grey.

BG_TOP = "#FFF6EE"
BG_DEEP = "#F7B9C8"
SHADOW_TINT = "#C0577A"

# The suitcase: pastel sky blue, lit from the top left.
CASE_TOP = "#E3F2FF"
CASE_FRONT_LIGHT, CASE_FRONT_DEEP = "#BFE1FF", "#94C8F5"
CASE_SIDE_LIGHT, CASE_SIDE_DEEP = "#86BBEB", "#6AA3DB"
CASE_EDGE = "#A4D0F7"          # the rounded edges between the faces
RIB = "#FFFFFF"
WHEEL = "#3B4A7A"
HANDLE = "#FFFDF8"

# Stickers and tag.
STAR = "#FFD166"
HEART = "#FF8FAB"
DOT = "#7ED9B9"
TAG = "#FFC94D"

PASSPORT_TOP, PASSPORT_EDGE = "#5468B3", "#3D4F8F"
GOLD = "#FFE08A"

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

# ---------------------------------------------------------------------------
# Isometric projection. Model axes: x to the lower right, y to the lower left,
# z up. Every unit axis projects to length 1 (a uniformly scaled orthographic
# projection), so a sphere of radius r projects to a circle of radius
# r * ISO_SPHERE.

COS30, SIN30 = math.cos(math.radians(30)), 0.5
ISO_SPHERE = math.sqrt(1.5)

# Where the model origin lands on the canvas (chosen so the drawing is centred).
OX, OY = 0.0, 0.0


def P(x, y, z):
    return OX + (x - y) * COS30, OY + (x + y) * SIN30 - z


def pts(points):
    return " ".join(f"{x:.1f},{y:.1f}" for x, y in points)


def convex_hull(points):
    """Andrew's monotone chain."""
    points = sorted(set(points))
    if len(points) <= 2:
        return points

    def cross(o, a, b):
        return (a[0] - o[0]) * (b[1] - o[1]) - (a[1] - o[1]) * (b[0] - o[0])

    lower, upper = [], []
    for p in points:
        while len(lower) >= 2 and cross(lower[-2], lower[-1], p) <= 0:
            lower.pop()
        lower.append(p)
    for p in reversed(points):
        while len(upper) >= 2 and cross(upper[-2], upper[-1], p) <= 0:
            upper.pop()
        upper.append(p)
    return lower[:-1] + upper[:-1]


def rounded_box_outline(x0, y0, z0, w, d, h, r):
    """Projected outline of a box with edges rounded to radius r."""
    samples = []
    for cx in (x0 + r, x0 + w - r):
        for cy in (y0 + r, y0 + d - r):
            for cz in (z0 + r, z0 + h - r):
                px, py = P(cx, cy, cz)
                for k in range(48):
                    t = k / 48 * 2 * math.pi
                    samples.append((round(px + r * ISO_SPHERE * math.cos(t), 2),
                                    round(py + r * ISO_SPHERE * math.sin(t), 2)))
    return convex_hull(samples)


# Planes as SVG matrices, mapping local 2D coordinates (u to the right, v down)
# to the canvas.

def plane_y(y):
    """The vertical plane y = const (faces the lower left). u = x, v = -z."""
    ex, ey = P(1, y, 0)[0] - P(0, y, 0)[0], P(1, y, 0)[1] - P(0, y, 0)[1]
    e = P(0, y, 0)
    return f"matrix({ex:.5f} {ey:.5f} 0 1 {e[0]:.2f} {e[1]:.2f})"


def plane_x(x):
    """The vertical plane x = const (faces the lower right). u = -y (so u grows to the right), v = -z."""
    e = P(x, 0, 0)
    return f"matrix({COS30:.5f} {-SIN30:.5f} 0 1 {e[0]:.2f} {e[1]:.2f})"


def plane_z(z):
    """The horizontal plane z = const. u = x, v = y."""
    e = P(0, 0, z)
    return f"matrix({COS30:.5f} {SIN30:.5f} {-COS30:.5f} {SIN30:.5f} {e[0]:.2f} {e[1]:.2f})"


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
# The drawing.

W, D, H, R = 360, 172, 428, 50          # suitcase: width (x), depth (y), height (z), edge radius
PW, PD, PT, PR = 136, 184, 17, 15       # passport, lying flat beside the suitcase
PX, PY = W + 34, 58


def suitcase():
    out = []
    # Wheels, peeking out from under the rounded bottom.
    for wx, wy in ((R + 6, D - R + 10), (W - R - 6, D - R + 10), (W - R + 10, R + 6)):
        x, y = P(wx, wy, -6)
        out.append(f'<ellipse cx="{x:.1f}" cy="{y + 4:.1f}" rx="25" ry="20" fill="{WHEEL}"/>')
        out.append(f'<ellipse cx="{x - 4:.1f}" cy="{y:.1f}" rx="9" ry="7" fill="#FFFFFF" opacity="0.45"/>')
    # Body: the rounded outline, then each flat face inset by the edge radius.
    out.append(f'<polygon points="{pts(rounded_box_outline(0, 0, 0, W, D, H, R))}" fill="url(#caseedge)"/>')
    out.append(f'<g transform="{plane_z(H)}"><rect x="{R * 0.55:.1f}" y="{R * 0.55:.1f}" width="{W - R * 1.1:.1f}" '
               f'height="{D - R * 1.1:.1f}" rx="{R * 0.9:.1f}" fill="{CASE_TOP}"/></g>')
    out.append(f'<g transform="{plane_y(D)}"><rect x="{R * 0.55:.1f}" y="{-(H - R * 0.55):.1f}" '
               f'width="{W - R * 1.1:.1f}" height="{H - R * 1.1:.1f}" rx="{R * 0.9:.1f}" fill="url(#casefront)"/>')
    # Ribs on the front face.
    for f in (0.25, 0.5, 0.75):
        u = W * f
        out.append(f'<line x1="{u:.1f}" y1="{-(H - 64)}" x2="{u:.1f}" y2="-64" stroke="{CASE_FRONT_DEEP}" '
                   'stroke-width="18" stroke-linecap="round"/>')
        out.append(f'<line x1="{u - 4:.1f}" y1="{-(H - 64)}" x2="{u - 4:.1f}" y2="-64" stroke="{RIB}" '
                   'stroke-opacity="0.9" stroke-width="5" stroke-linecap="round"/>')
    # Travel stickers on the front face.
    out.append(f'<path d="{star_path(W * 0.37, -H * 0.70, 46, 21)}" fill="{STAR}" stroke="#FFFFFF" '
               'stroke-width="7" stroke-linejoin="round"/>')
    out.append(f'<path d="{heart_path(W * 0.62, -H * 0.42, 40)}" fill="{HEART}" stroke="#FFFFFF" stroke-width="7" '
               'stroke-linejoin="round"/>')
    out.append(f'<circle cx="{W * 0.33:.1f}" cy="{-H * 0.27:.1f}" r="34" fill="{DOT}" stroke="#FFFFFF" '
               'stroke-width="7"/>')
    out.append(f'<circle cx="{W * 0.33:.1f}" cy="{-H * 0.27:.1f}" r="13" fill="#FFFFFF" opacity="0.85"/>')
    out.append('</g>')
    # Side face, with one rib and the luggage tag.
    out.append(f'<g transform="{plane_x(W)}"><rect x="{-(D - R * 0.55):.1f}" y="{-(H - R * 0.55):.1f}" '
               f'width="{D - R * 1.1:.1f}" height="{H - R * 1.1:.1f}" rx="{R * 0.9:.1f}" fill="url(#caseside)"/>')
    out.append(f'<line x1="{-D * 0.5:.1f}" y1="{-(H - 70)}" x2="{-D * 0.5:.1f}" y2="-70" stroke="#FFFFFF" '
               'stroke-opacity="0.35" stroke-width="8" stroke-linecap="round"/>')
    out.append(f'<path d="M{-D * 0.30:.1f},{-H + 52} C{-D * 0.30:.1f},{-H + 90} {-D * 0.40:.1f},{-H + 100} '
               f'{-D * 0.42:.1f},{-H + 122}" fill="none" stroke="{TAG}" stroke-width="6" stroke-linecap="round"/>')
    out.append(f'<rect x="{-D * 0.66:.1f}" y="{-H + 118}" width="{D * 0.48:.1f}" height="104" rx="16" fill="{TAG}"/>')
    out.append(f'<circle cx="{-D * 0.42:.1f}" cy="{-H + 140}" r="8" fill="#FFFFFF"/>')
    out.append(f'<rect x="{-D * 0.58:.1f}" y="{-H + 166}" width="{D * 0.32:.1f}" height="9" rx="4.5" fill="#FFFFFF" '
               'opacity="0.85"/>')
    out.append(f'<rect x="{-D * 0.58:.1f}" y="{-H + 188}" width="{D * 0.22:.1f}" height="9" rx="4.5" fill="#FFFFFF" '
               'opacity="0.85"/>')
    out.append('</g>')
    # Carry handle: an arch standing on the top, in the plane y = D / 2.
    u0, u1, top = W * 0.33, W * 0.67, H + 48
    arch = (f"M{u0:.1f},{-H + 6} L{u0:.1f},{-top + 22} Q{u0:.1f},{-top} {u0 + 22:.1f},{-top} "
            f"L{u1 - 22:.1f},{-top} Q{u1:.1f},{-top} {u1:.1f},{-top + 22} L{u1:.1f},{-H + 6}")
    out.append(f'<g transform="{plane_y(D / 2)}">'
               f'<path d="{arch}" fill="none" stroke="{CASE_SIDE_DEEP}" stroke-width="30" stroke-linecap="round" '
               'stroke-linejoin="round"/>'
               f'<path d="{arch}" fill="none" stroke="{HANDLE}" stroke-width="20" stroke-linecap="round" '
               'stroke-linejoin="round"/></g>')
    # Glass highlight along the top-left of the front face.
    out.append(f'<g transform="{plane_y(D)}"><rect x="{R * 0.9:.1f}" y="{-(H - R * 0.9):.1f}" width="22" '
               f'height="{H * 0.55:.1f}" rx="11" fill="#FFFFFF" opacity="0.55"/></g>')
    return out


def passport():
    out = []
    # The thin slab: its bottom outline (darker) under its top (lighter).
    out.append(f'<g transform="{plane_z(0)}"><rect x="{PX}" y="{PY}" width="{PW}" height="{PD}" rx="{PR}" '
               f'fill="{PASSPORT_EDGE}"/></g>')
    for dz in range(1, PT):
        out.append(f'<g transform="{plane_z(dz)}"><rect x="{PX}" y="{PY}" width="{PW}" height="{PD}" rx="{PR}" '
                   f'fill="{PASSPORT_EDGE}"/></g>')
    out.append(f'<g transform="{plane_z(PT)}"><rect x="{PX}" y="{PY}" width="{PW}" height="{PD}" rx="{PR}" '
               f'fill="{PASSPORT_TOP}"/>'
               f'<circle cx="{PX + PW / 2}" cy="{PY + PD * 0.44:.1f}" r="32" fill="none" stroke="{GOLD}" stroke-width="8"/>'
               f'<path d="M{PX + PW / 2 - 32},{PY + PD * 0.44:.1f} L{PX + PW / 2 + 32},{PY + PD * 0.44:.1f} '
               f'M{PX + PW / 2},{PY + PD * 0.44 - 32:.1f} Q{PX + PW / 2 + 22},{PY + PD * 0.44:.1f} '
               f'{PX + PW / 2},{PY + PD * 0.44 + 32:.1f} Q{PX + PW / 2 - 22},{PY + PD * 0.44:.1f} '
               f'{PX + PW / 2},{PY + PD * 0.44 - 32:.1f}" fill="none" stroke="{GOLD}" stroke-width="5"/></g>')
    return out


def _bounds():
    """Canvas bounds of the drawing at OX = OY = 0."""
    outline = rounded_box_outline(0, 0, 0, W, D, H, R)
    extra = [P(PX, PY, 0), P(PX + PW, PY, 0), P(PX, PY + PD, 0), P(PX + PW, PY + PD, 0), P(W / 2, D / 2, H + 60)]
    xs = [x for x, _ in outline + extra]
    ys = [y for _, y in outline + extra]
    return min(xs), max(xs), min(ys), max(ys)


def icon_svg():
    global OX, OY
    OX = OY = 0.0
    x0, x1, y0, y1 = _bounds()
    OX, OY = 512 - (x0 + x1) / 2, 530 - (y0 + y1) / 2

    sigma = SHADOW_BLUR_RADIUS / 2
    defs = [
        '<linearGradient id="bg" x1="0" y1="0" x2="0.35" y2="1">'
        f'<stop offset="0" stop-color="{BG_TOP}"/><stop offset="1" stop-color="{BG_DEEP}"/></linearGradient>',
        '<radialGradient id="glow" cx="0.30" cy="0.18" r="0.75">'
        '<stop offset="0" stop-color="#FFFFFF" stop-opacity="0.45"/>'
        '<stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></radialGradient>',
        '<linearGradient id="sheen" x1="0" y1="0" x2="0" y2="1">'
        '<stop offset="0" stop-color="#FFFFFF" stop-opacity="0.22"/>'
        '<stop offset="0.40" stop-color="#FFFFFF" stop-opacity="0.03"/>'
        '<stop offset="1" stop-color="#FFFFFF" stop-opacity="0"/></linearGradient>',
        '<linearGradient id="edge" x1="0" y1="0" x2="0" y2="1">'
        '<stop offset="0" stop-color="#FFFFFF" stop-opacity="0.75"/>'
        '<stop offset="0.5" stop-color="#FFFFFF" stop-opacity="0.12"/>'
        '<stop offset="1" stop-color="#FFFFFF" stop-opacity="0.35"/></linearGradient>',
        # Face gradients use each shape's own bounding box, so they follow the plane's matrix.
        '<linearGradient id="caseedge" x1="0" y1="0" x2="0.6" y2="1">'
        f'<stop offset="0" stop-color="{CASE_TOP}"/><stop offset="0.45" stop-color="{CASE_EDGE}"/>'
        f'<stop offset="1" stop-color="{CASE_SIDE_DEEP}"/></linearGradient>',
        '<linearGradient id="casefront" x1="0" y1="0" x2="0" y2="1">'
        f'<stop offset="0" stop-color="{CASE_FRONT_LIGHT}"/><stop offset="1" stop-color="{CASE_FRONT_DEEP}"/></linearGradient>',
        '<linearGradient id="caseside" x1="0" y1="0" x2="0" y2="1">'
        f'<stop offset="0" stop-color="{CASE_SIDE_LIGHT}"/><stop offset="1" stop-color="{CASE_SIDE_DEEP}"/></linearGradient>',
        f'<clipPath id="clip"><path d="{TILE}"/></clipPath>',
        # Apple template shadow: black, 28 px blur radius, 12 px down, 50 %.
        '<filter id="shadow" x="-20%" y="-20%" width="140%" height="140%">'
        f'<feGaussianBlur in="SourceAlpha" stdDeviation="{sigma}"/><feOffset dy="{SHADOW_OFFSET_Y}"/>'
        f'<feComponentTransfer><feFuncA type="linear" slope="{SHADOW_OPACITY}"/></feComponentTransfer>'
        '<feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge></filter>',
        # Tinted shadow under the suitcase and passport.
        '<filter id="objshadow" x="-30%" y="-30%" width="160%" height="160%">'
        '<feGaussianBlur in="SourceAlpha" stdDeviation="16"/><feOffset dx="0" dy="18"/>'
        f'<feFlood flood-color="{SHADOW_TINT}" flood-opacity="0.35"/><feComposite operator="in" in2="SourceAlpha"/>'
        '<feMerge><feMergeNode/><feMergeNode in="SourceGraphic"/></feMerge></filter>',
    ]
    parts = [
        f'<g filter="url(#shadow)"><path d="{TILE}" fill="url(#bg)"/></g>',
        '<g clip-path="url(#clip)">',
        '<rect x="100" y="100" width="824" height="824" fill="url(#glow)"/>',
        '<g filter="url(#objshadow)">', *suitcase(), *passport(), '</g>',
        '<rect x="100" y="100" width="824" height="824" fill="url(#sheen)"/>',
        '</g>',
        f'<path d="{TILE}" fill="none" stroke="url(#edge)" stroke-width="6"/>',
    ]
    return ('<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">'
            f'<defs>{"".join(defs)}</defs>{"".join(parts)}</svg>\n')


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
