"""Иконка 1024×1024: рукописная «π» как в школьных прописях.

Тёмно-синие чернила на белом фоне. Без прозрачности и без скруглений —
углы скругляет сам iOS.
"""

from __future__ import annotations

import math
from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parents[1] / "ios/Pinator/Assets.xcassets/AppIcon.appiconset/AppIcon.png"

SIZE = 1024
# #14213D — чернила, белый фон.
INK = (0x14, 0x21, 0x3D)
WHITE = (255, 255, 255)
ITALIC_DEG = 14
PAD = 0.21
STROKE = 6.35
SUPERSAMPLE = 8

# Кубические Безье в квадрате 0–100 (y вниз).
# Открытый входной завиток слева, ровная перекладина, две наклонные ножки,
# справа — округлый крючок.
TOP = [
    ((14, 32), (11, 18), (18, 15), (30, 16.2)),
    ((30, 16.2), (50, 14.5), (73, 14.5), (91, 16.5)),
]
LEFT = [((38, 16.2), (37.2, 42), (36.8, 66), (38, 86))]
RIGHT = [
    ((66.8, 15.6), (66.2, 40), (65.8, 64), (67, 75)),
    ((67, 75), (68.5, 89), (86, 86), (88, 70)),
]


def _cubic(p0, p1, p2, p3, t: float) -> tuple[float, float]:
    u = 1 - t
    return (
        u**3 * p0[0] + 3 * u**2 * t * p1[0] + 3 * u * t**2 * p2[0] + t**3 * p3[0],
        u**3 * p0[1] + 3 * u**2 * t * p1[1] + 3 * u * t**2 * p2[1] + t**3 * p3[1],
    )


def _smooth(t: float) -> float:
    return t * t * (3 - 2 * t)


def _start_hair(t: float, mid: float = STROKE, tip: float = 3.6, until: float = 0.40) -> float:
    if t < until:
        return tip + (mid - tip) * _smooth(t / until)
    return mid


def _end_hair(t: float, mid: float = STROKE, tip: float = 4.2, tail: float = 0.20) -> float:
    if t > 1 - tail:
        return mid + (tip - mid) * _smooth((t - (1 - tail)) / tail)
    return mid


def _sample(segments, radius_fn, shear: float, n_per: int = 560) -> list[tuple[float, float, float]]:
    points: list[tuple[float, float, float]] = []
    total = n_per * len(segments)
    k = 0
    for seg in segments:
        p0, p1, p2, p3 = seg
        for i in range(n_per):
            t = i / (n_per - 1)
            x, y = _cubic(p0, p1, p2, p3, t)
            x = x + (50 - y) * shear
            points.append((x, y, radius_fn(k / (total - 1))))
            k += 1
    return points


def render() -> Image.Image:
    shear = math.tan(math.radians(ITALIC_DEG))
    points = (
        _sample(TOP, _start_hair, shear)
        + _sample(LEFT, lambda _t: STROKE, shear)
        + _sample(RIGHT, _end_hair, shear)
    )
    xs, ys, rs = zip(*points)
    minx = min(x - r for x, r in zip(xs, rs))
    maxx = max(x + r for x, r in zip(xs, rs))
    miny = min(y - r for y, r in zip(ys, rs))
    maxy = max(y + r for y, r in zip(ys, rs))
    inner = SIZE * (1 - 2 * PAD)
    scale = inner / max(maxx - minx, maxy - miny)
    cx, cy = (minx + maxx) / 2, (miny + maxy) / 2
    big = SIZE * SUPERSAMPLE
    image = Image.new("RGB", (big, big), WHITE)
    draw = ImageDraw.Draw(image)
    ox, oy = big / 2, big / 2
    for x, y, r in points:
        X = ox + (x - cx) * scale * SUPERSAMPLE
        Y = oy + (y - cy) * scale * SUPERSAMPLE
        rad = r * scale * SUPERSAMPLE
        draw.ellipse((X - rad, Y - rad, X + rad, Y + rad), fill=INK)
    image = image.resize((SIZE, SIZE), Image.Resampling.LANCZOS)
    if image.mode != "RGB":
        image = image.convert("RGB")
    return image


def main() -> None:
    image = render()
    OUT.parent.mkdir(parents=True, exist_ok=True)
    image.save(OUT, "PNG")
    print(OUT, image.size, image.mode)


if __name__ == "__main__":
    main()
