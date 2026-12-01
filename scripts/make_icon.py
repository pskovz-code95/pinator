"""Иконка 1024×1024: буква «П» на тёмно-синем градиенте.

Без прозрачности и без скруглений — углы скругляет сам iOS.
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

OUT = Path(__file__).resolve().parents[1] / "ios/Pinator/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"

SIZE = 1024
# Светлый верх-слева к более глубокому низу-справа.
COLOR_FROM = (54, 66, 88)
COLOR_TO = (24, 30, 42)
GLYPH_COLOR = (243, 239, 230)
FONT_SIZE = 680
# Небольшой сдвиг вниз: у «П» визуальный вес сверху.
GLYPH_DY = 0


def gradient() -> Image.Image:
    image = Image.new("RGB", (SIZE, SIZE))
    pixels = image.load()
    for y in range(SIZE):
        ty = y / (SIZE - 1)
        for x in range(SIZE):
            tx = x / (SIZE - 1)
            t = tx * 0.32 + ty * 0.68
            t = t * t * (3 - 2 * t)
            r = int(COLOR_FROM[0] + (COLOR_TO[0] - COLOR_FROM[0]) * t)
            g = int(COLOR_FROM[1] + (COLOR_TO[1] - COLOR_FROM[1]) * t)
            b = int(COLOR_FROM[2] + (COLOR_TO[2] - COLOR_FROM[2]) * t)
            pixels[x, y] = (r, g, b)
    return image


def main() -> None:
    image = gradient()
    font = ImageFont.truetype(FONT, FONT_SIZE)
    draw = ImageDraw.Draw(image)
    mark = "П"
    box = draw.textbbox((0, 0), mark, font=font)
    text_width = box[2] - box[0]
    text_height = box[3] - box[1]
    x = (SIZE - text_width) / 2 - box[0]
    y = (SIZE - text_height) / 2 - box[1] + GLYPH_DY
    draw.text((x, y), mark, font=font, fill=GLYPH_COLOR)
    if image.mode != "RGB":
        image = image.convert("RGB")
    OUT.parent.mkdir(parents=True, exist_ok=True)
    image.save(OUT, "PNG")
    print(OUT, image.size, image.mode)


if __name__ == "__main__":
    main()
