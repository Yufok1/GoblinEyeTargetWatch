#!/usr/bin/env python3
"""Build media/glyphs_solid.tga from media/glyphs.tga: the same glyphs, drawn
a touch bolder in white, inside a thin dark outline. Solid (BLEND) glyphs are
drawn from it: the vertex colour tints the white and leaves the outline dark,
so a solid glyph keeps its colour against grass, snow or stone. The white is
widened so the strokes stay bright when the game shrinks a 64 px cell to a
dozen pixels. Glowing (ADD) glyphs keep media/glyphs.tga.
Usage: build_solid_atlas.py <Emanate dir>   (build_atlas.py runs it too)"""
import sys
from PIL import Image, ImageChops, ImageFilter


def solid(rgba):
    a = rgba.getchannel("A")
    core = a.point(lambda v: 255 if v > 200 else 0)            # the glyph itself
    white = core.filter(ImageFilter.MaxFilter(5)).filter(ImageFilter.GaussianBlur(1.2))
    ring = core.filter(ImageFilter.MaxFilter(11)).filter(ImageFilter.GaussianBlur(1.5))
    alpha = ImageChops.lighter(white, ring.point(lambda v: int(v * 0.85)))
    return Image.merge("RGBA", [white, white, white, alpha])


if __name__ == "__main__":
    out = sys.argv[1] if len(sys.argv) > 1 else "Emanate"
    solid(Image.open(f"{out}/media/glyphs.tga").convert("RGBA")).save(f"{out}/media/glyphs_solid.tga")
    print(f"{out}/media/glyphs_solid.tga")
