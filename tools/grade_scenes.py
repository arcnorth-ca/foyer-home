#!/usr/bin/env python3
"""Pulls the highlights down behind the clock on the bright scene photos, so white digits read on
them (Foyer Home 1.4), and re-cuts their front strips from the graded photo so they still line up.

Run once on the original photos (as in commit b7f5c0a):
    python3 tools/grade_scenes.py <folder with the original scenes/*.jpg and *-front.webp> scenes/
Needs numpy and Pillow.
"""
import sys
from pathlib import Path

import numpy as np
from PIL import Image

# scene: (strength 0..1, the clock's baseline on the canvas). Full strength above the clock,
# easing out over the 300 px below its baseline; dark parts of the photo are left alone.
GRADE = {'meadow': (0.6, 490), 'matterhorn': (0.35, 490), 'mistforest': (0.45, 490), 'beach': (0.45, 490), 'lakeland': (0.45, 480)}
FRONT_TOP = {'meadow': 310, 'beach': 280, 'lakeland': 150}


def lin(c):
    c = c / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def unlin(c):
    c = np.clip(c, 0, None)
    return np.clip(np.where(c <= 0.0031308, c * 12.92, 1.055 * np.power(c, 1 / 2.4) - 0.055), 0, 1) * 255


def grade(rgb, g, y0, y1):
    rgb = rgb.astype(float)
    y = np.arange(rgb.shape[0])[:, None]
    t = np.clip((y - y0) / (y1 - y0), 0, 1)
    w = 1 - t * t * (3 - 2 * t)
    lum = (0.2126 * rgb[..., 0] + 0.7152 * rgb[..., 1] + 0.0722 * rgb[..., 2]) / 255
    s = np.clip((lum - 0.15) / 0.7, 0, 1)
    s = s * s * (3 - 2 * s)
    return unlin(lin(rgb) * (1 - g * w * s)[..., None]).astype(np.uint8)


def main(src, dst):
    src, dst = Path(src), Path(dst)
    for name, (g, base) in GRADE.items():
        photo = np.asarray(Image.open(src / f'{name}.jpg').convert('RGB'))
        out = grade(photo, g, base - 40, base + 260)
        Image.fromarray(out).save(dst / f'{name}.jpg', quality=90, optimize=True, progressive=True)
        if name in FRONT_TOP:
            ft = FRONT_TOP[name]
            alpha = np.asarray(Image.open(src / f'{name}-front.webp').convert('RGBA'))[..., 3]
            Image.fromarray(np.dstack([out[ft:ft + 420], alpha]), 'RGBA').save(dst / f'{name}-front.webp', quality=90, method=6)
        print(name)


if __name__ == '__main__':
    main(*sys.argv[1:3])
