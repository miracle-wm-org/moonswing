#!/usr/bin/env python3
"""Draws the Winter theme's wallpaper, assets/wallpaper-winter.jpg.

A fir wood on a clear night after snow: stars, two ranges of hills, drifts
lying blue in the starlight, firs heavy with snow down either side, and snow
still coming down in front of all of it. Nothing in it is a photograph or
anybody else's artwork — it is drawn here from a seed. Re-run after a change:

    pip install numpy pillow
    python3 tool/winter_wallpaper.py

The output is deterministic: every random choice comes from SEED, so a re-run
changes the file only when something below changes.

The middle of the frame is kept empty on purpose. The desktop's icons fill
from the left and its widgets sit wherever the user puts them, so the firs
stand at the edges and get shorter towards the centre, and what is behind a
window or a widget is sky and snow.

Drawn at twice the output size and scaled down, which is the only
antialiasing Pillow's polygons get.
"""

import argparse
import math
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

WIDTH, HEIGHT = 3840, 2160
SS = 2  # supersampling: everything drawn with ImageDraw is drawn this much larger
SEED = 1224  # the night before Christmas

# The sky, top to horizon, and the band of light low in it — the glow a clear
# winter night keeps above the snow.
SKY_TOP = np.array([5, 9, 24]) / 255.0
SKY_MID = np.array([12, 26, 58]) / 255.0
SKY_LOW = np.array([38, 74, 118]) / 255.0
HORIZON = 0.66  # where the far hills meet the sky, as a fraction of the height

SNOW_LIGHT = (226, 238, 252)
SNOW_SHADE = (118, 158, 208)

OUT = os.path.join(os.path.dirname(__file__), '..', 'assets', 'wallpaper-winter.jpg')


def sky():
    """Deep blue overhead, paling to a cold glow at the horizon."""
    t = np.linspace(0.0, 1.0, HEIGHT)[:, None, None] / HORIZON
    t = np.clip(t, 0.0, 1.0)
    upper = SKY_TOP * (1 - t) + SKY_MID * t
    glow = np.clip((t - 0.55) / 0.45, 0.0, 1.0) ** 1.6
    img = upper * (1 - glow) + SKY_LOW * glow
    return np.broadcast_to(img, (HEIGHT, WIDTH, 3)).copy()


def stars(img, rng):
    """Adds the stars in place: thousands faint, a few dozen bright.

    Thinned towards the horizon, where the glow swamps them, and none below
    it — the hills are painted over this, but a star in a gap between two
    firs' branches would be a star in front of a hill.
    """
    layers = [
        # count, brightness range, gaussian sigma range (px)
        (4200, (0.10, 0.34), (0.55, 0.75)),
        (520, (0.34, 0.80), (0.70, 1.00)),
        (60, (0.80, 1.00), (0.95, 1.40)),
    ]
    tints = np.array([[0.82, 0.89, 1.0], [0.94, 0.97, 1.0], [1.0, 1.0, 1.0], [1.0, 0.95, 0.86]])
    for count, (b0, b1), (s0, s1) in layers:
        xs = rng.uniform(0, WIDTH, count)
        ys = rng.uniform(0, HEIGHT * HORIZON, count)
        bright = b0 + (b1 - b0) * rng.power(0.6, count)[::-1]
        sigma = rng.uniform(s0, s1, count)
        tint = tints[rng.integers(0, len(tints), count)]
        for x, y, b, s, c in zip(xs, ys, bright, sigma, tint):
            fade = 1.0 - (y / (HEIGHT * HORIZON)) ** 3
            k = int(math.ceil(s * 4))
            ix, iy = int(x), int(y)
            x0, x1 = max(ix - k, 0), min(ix + k + 1, WIDTH)
            y0, y1 = max(iy - k, 0), min(iy + k + 1, HEIGHT)
            gy, gx = np.mgrid[y0:y1, x0:x1]
            d2 = (gx + 0.5 - x) ** 2 + (gy + 0.5 - y) ** 2
            img[y0:y1, x0:x1] += (b * fade * np.exp(-d2 / (2 * s * s)))[..., None] * c


def ridge(rng, base, swell, detail):
    """A skyline across the frame, in output pixels: `base` with slow swells
    of `swell` and finer ones of `detail` on top."""
    x = np.arange(WIDTH * SS) / (WIDTH * SS)
    y = np.full_like(x, float(base))
    for octave, amp in ((1.3, swell), (2.9, swell * 0.45), (7.0, detail), (17.0, detail * 0.4)):
        y += amp * np.sin(2 * math.pi * (x * octave + rng.uniform(0, 1)))
    return y


def fill_below(draw, line, colour):
    """Fills everything under `line` (output pixels, one value a column)."""
    pts = [(i, v * SS) for i, v in enumerate(line)]
    draw.polygon(pts + [(WIDTH * SS, HEIGHT * SS), (0, HEIGHT * SS)], fill=colour)


def lerp(a, b, t):
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


def fir(draw, rng, x, foot, height, depth):
    """One fir, its foot at (x, foot), `height` tall, all in output pixels.

    `depth` is 0 for the nearest trees and 1 for the farthest: far ones are
    paler and bluer, the way the air between does it, and carry less detail.
    Each tier is a skirt of boughs with a ragged hem, drawn back to front, and
    the snow lies on its upper side, heavier to the left where the light is.
    """
    dark = lerp((9, 20, 34), (46, 78, 116), depth)
    snow = lerp(SNOW_LIGHT, (150, 182, 222), depth)
    shade = lerp(SNOW_SHADE, (96, 132, 180), depth)
    tiers = min(11, max(5, int(height / 95)))
    width = height * rng.uniform(0.30, 0.38)
    top = foot - height

    def p(px, py):
        return (px * SS, py * SS)

    # The trunk shows only under the lowest boughs.
    draw.rectangle([p(x - width * 0.045, foot - height * 0.07), p(x + width * 0.045, foot)], fill=dark)
    for i in range(tiers):
        f0 = i / tiers
        f1 = (i + 1.55) / tiers  # each tier hangs over the one beneath
        y0 = top + height * 0.93 * f0
        y1 = min(foot - height * 0.04, top + height * 0.93 * f1)
        half = width * (0.10 + 0.90 * (i + 1) / tiers) * rng.uniform(0.92, 1.06)
        # The hem: a zigzag of bough tips.
        tips = max(4, int(half / 14))
        hem = []
        for k in range(tips + 1):
            hx = x - half + 2 * half * k / tips
            droop = (1 - abs(k / tips - 0.5) * 2) * (y1 - y0) * 0.10
            hem.append((hx, y1 - droop + rng.uniform(-3, 3)))
            if k < tips:
                hem.append((hx + half / tips, y1 - droop - (y1 - y0) * rng.uniform(0.10, 0.2)))
        draw.polygon([p(x, y0)] + [p(*h) for h in hem], fill=dark)
        # Snow on the bough: down the left of the tier and along most of the
        # hem, in two tones.
        cover = rng.uniform(0.62, 0.86)
        edge = int(len(hem) * cover)
        lay = [p(x, y0)] + [p(hx, hy - (y1 - y0) * 0.16) for hx, hy in hem[:edge]]
        lay.append(p(x + half * (cover * 2 - 1) * 0.6, y0 + (y1 - y0) * 0.5))
        draw.polygon(lay, fill=shade)
        light = [p(x, y0)] + [p(hx, hy - (y1 - y0) * 0.30) for hx, hy in hem[: max(2, edge // 2)]]
        light.append(p(x - half * 0.1, y0 + (y1 - y0) * 0.45))
        draw.polygon(light, fill=snow)


def woods(draw, rng, ground, count, near, far, depth, keep_clear):
    """A stand of firs along `ground`, tallest at the frame's edges.

    `keep_clear` is how much of the middle of the frame is left with none,
    as a fraction of the width.
    """
    xs = []
    for _ in range(count * 6):
        if len(xs) == count:
            break
        u = rng.uniform(0, 1)
        # Biased to the edges: |u - 0.5| large is likelier to be kept.
        if abs(u - 0.5) * 2 < keep_clear or rng.uniform(0, 1) > abs(u - 0.5) * 2:
            continue
        xs.append(u)
    # Shortest first — the ones nearer the middle — so the tall trees at the
    # frame's edges stand in front of them.
    for u in sorted(xs, key=lambda v: abs(v - 0.5)):
        x = u * WIDTH
        edge = abs(u - 0.5) * 2
        height = far + (near - far) * edge ** 1.5 * rng.uniform(0.8, 1.1)
        foot = ground[min(int(x * SS), len(ground) - 1)] + rng.uniform(6, 24)
        fir(draw, rng, x, foot, height, depth)


def shade_ground(img, line, top, bottom):
    """Lights a drift in place: pale along its crest, bluer down the slope."""
    crest = np.asarray(line)[::SS][:WIDTH]
    ys = np.arange(HEIGHT)[:, None]
    under = ys >= crest[None, :]
    span = np.maximum(HEIGHT - crest[None, :], 1.0)
    t = np.clip((ys - crest[None, :]) / span, 0.0, 1.0) ** 0.6
    colour = np.array(top)[None, None, :] / 255.0 * (1 - t[..., None]) + np.array(bottom)[
        None, None, :
    ] / 255.0 * t[..., None]
    img[under] = colour[under]


def snowfall(img, rng):
    """Adds the falling snow in place, in three depths.

    Far flakes are points; near ones are large and out of focus, as they are
    to an eye or a lens looking past them at the trees.
    """
    layers = [
        # count, radius range (px), brightness range
        (1500, (1.0, 2.0), (0.30, 0.65)),
        (420, (2.2, 4.5), (0.22, 0.48)),
        (46, (9.0, 22.0), (0.07, 0.15)),
    ]
    for count, (r0, r1), (b0, b1) in layers:
        xs = rng.uniform(0, WIDTH, count)
        ys = rng.uniform(0, HEIGHT, count)
        rs = rng.uniform(r0, r1, count)
        bs = rng.uniform(b0, b1, count)
        for x, y, r, b in zip(xs, ys, rs, bs):
            k = int(math.ceil(r * 2.2))
            ix, iy = int(x), int(y)
            x0, x1 = max(ix - k, 0), min(ix + k + 1, WIDTH)
            y0, y1 = max(iy - k, 0), min(iy + k + 1, HEIGHT)
            gy, gx = np.mgrid[y0:y1, x0:x1]
            d = np.hypot(gx + 0.5 - x, gy + 0.5 - y)
            # A soft disc: flat across the middle, feathered at the rim.
            a = np.clip((r - d) / max(r * 0.45, 0.8), 0.0, 1.0) * b
            patch = img[y0:y1, x0:x1]
            patch += (1.0 - patch) * a[..., None] * np.array([0.93, 0.96, 1.0])


def render():
    rng = np.random.default_rng(SEED)
    img = sky()
    stars(img, rng)

    # Everything solid is drawn on one oversized transparent sheet, far to
    # near, and laid over the sky.
    sheet = Image.new('RGBA', (WIDTH * SS, HEIGHT * SS), (0, 0, 0, 0))
    draw = ImageDraw.Draw(sheet)

    far_hills = ridge(rng, HEIGHT * HORIZON, 46, 9)
    fill_below(draw, far_hills, (52, 86, 132, 255))
    near_hills = ridge(rng, HEIGHT * (HORIZON + 0.06), 60, 12)
    fill_below(draw, near_hills, (74, 112, 160, 255))

    back = ridge(rng, HEIGHT * 0.78, 34, 6)
    woods(draw, rng, back, 60, near=420, far=150, depth=0.72, keep_clear=0.10)

    solid = np.asarray(sheet.resize((WIDTH, HEIGHT), Image.LANCZOS), dtype=np.float64) / 255.0
    img = img * (1 - solid[..., 3:]) + solid[..., :3] * solid[..., 3:]

    # The drifts are lit per pixel, so they go on between the stands of trees
    # rather than onto the sheet.
    shade_ground(img, back, (168, 196, 232), (104, 142, 196))

    sheet = Image.new('RGBA', (WIDTH * SS, HEIGHT * SS), (0, 0, 0, 0))
    draw = ImageDraw.Draw(sheet)
    middle = ridge(rng, HEIGHT * 0.86, 40, 7)
    woods(draw, rng, middle, 26, near=820, far=260, depth=0.36, keep_clear=0.34)
    solid = np.asarray(sheet.resize((WIDTH, HEIGHT), Image.LANCZOS), dtype=np.float64) / 255.0
    img = img * (1 - solid[..., 3:]) + solid[..., :3] * solid[..., 3:]
    shade_ground(img, middle, (206, 224, 246), (128, 164, 212))

    sheet = Image.new('RGBA', (WIDTH * SS, HEIGHT * SS), (0, 0, 0, 0))
    draw = ImageDraw.Draw(sheet)
    front = ridge(rng, HEIGHT * 0.95, 30, 5)
    woods(draw, rng, front, 9, near=1500, far=900, depth=0.0, keep_clear=0.66)
    solid = np.asarray(sheet.resize((WIDTH, HEIGHT), Image.LANCZOS), dtype=np.float64) / 255.0
    img = img * (1 - solid[..., 3:]) + solid[..., :3] * solid[..., 3:]
    shade_ground(img, front, SNOW_LIGHT, (150, 184, 226))

    snowfall(img, rng)

    # A vignette: the corners a little darker, which is what holds the eye in
    # the clearing and keeps a bar's white type readable against the sky.
    ys, xs = np.mgrid[0:HEIGHT, 0:WIDTH]
    d = np.hypot((xs / WIDTH - 0.5) * 1.15, ys / HEIGHT - 0.5)
    img *= (1.0 - 0.34 * np.clip((d - 0.35) / 0.5, 0.0, 1.0) ** 1.5)[..., None]

    out = Image.fromarray((np.clip(img, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8), 'RGB')
    # The faintest blur, so the supersampled edges and the per-pixel stars sit
    # in one picture.
    return out.filter(ImageFilter.GaussianBlur(0.4))


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--out', default=OUT, help='where to write the JPEG')
    args = parser.parse_args()
    render().save(args.out, 'JPEG', quality=90, optimize=True)
    print('wrote', os.path.normpath(args.out))


if __name__ == '__main__':
    main()
