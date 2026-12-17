"""Generate the slcR hex logo (man/figures/logo.svg) with all text as outlines.

Requires: fonttools (pip install fonttools) and macOS's Menlo Bold.
Usage:    python data-raw/logo.py
Then:     rsvg-convert -w 240 man/figures/logo.svg -o man/figures/logo.png
"""
import math
from pathlib import Path
from fontTools.ttLib import TTFont
from fontTools.pens.svgPathPen import SVGPathPen
from fontTools.pens.transformPen import TransformPen

NAVY, BLUE, AMBER, MUTED = "#1F2A44", "#4C9BE8", "#F2A33A", "#8FA3C4"
FONT_PATH = "/System/Library/Fonts/Menlo.ttc"
FONT_INDEX = 1  # Menlo Bold

font = TTFont(FONT_PATH, fontNumber=FONT_INDEX)
gs, cmap, upm = font.getGlyphSet(), font.getBestCmap(), font["head"].unitsPerEm


def text_path(s, cx, baseline, size, fill, spacing=0.0):
    """Centre `s` on cx and return an outlined <path>."""
    scale = size / upm
    adv = [font["hmtx"][cmap[ord(c)]][0] * scale + spacing for c in s]
    x = cx - (sum(adv) - spacing) / 2
    pen = SVGPathPen(gs)
    for c, a in zip(s, adv):
        tp = TransformPen(pen, (scale, 0, 0, -scale, x, baseline))
        gs[cmap[ord(c)]].draw(tp)
        x += a
    return f'<path d="{pen.getCommands()}" fill="{fill}"/>'


def hexpts(inset):
    R = 231 - inset / math.cos(math.radians(30))
    pts = [(200 + R * math.cos(math.radians(a)), 231 + R * math.sin(math.radians(a)))
           for a in range(-90, 270, 60)]
    return " ".join(f"{x:.1f},{y:.1f}" for x, y in pts)


svg = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 400 462" width="400" height="462">
<title>slcR hex logo</title>
<polygon points="{hexpts(0)}" fill="{BLUE}"/>
<polygon points="{hexpts(14)}" fill="{NAVY}"/>
{text_path("slc", 152, 262, 104, "#FFFFFF")}
<rect x="240" y="168" width="14" height="118" rx="7" fill="{AMBER}"/>
{text_path("R", 299, 262, 124, BLUE)}
{text_path("RapidMiner SLC \u00b7 in R", 200, 345, 20, MUTED, spacing=2)}
</svg>
'''
out = Path(__file__).resolve().parent.parent / "man" / "figures" / "logo.svg"
out.write_text(svg)
print("wrote", out)
