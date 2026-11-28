"""Иконка 1024×1024: светлая мозаика и кавычка, без скруглений — их делает iOS."""

from __future__ import annotations

import random
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

OUT = Path(__file__).resolve().parents[1] / "ios/Pinator/Assets.xcassets/AppIcon.appiconset/AppIcon.png"
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf"


def main() -> None:
    size = 1024
    image = Image.new("RGB", (size, size), (247, 246, 243))
    draw = ImageDraw.Draw(image)
    rng = random.Random(4)
    cell = 16
    for y in range(0, size, cell):
        for x in range(0, size, cell):
            if rng.random() < 0.55:
                shade = rng.choice([(236, 235, 230), (250, 249, 246), (228, 227, 222)])
                draw.rectangle((x, y, x + cell, y + cell), fill=shade)
    font = ImageFont.truetype(FONT, 640)
    mark = "«"
    box = draw.textbbox((0, 0), mark, font=font)
    text_width = box[2] - box[0]
    text_height = box[3] - box[1]
    x = (size - text_width) / 2 - box[0]
    y = (size - text_height) / 2 - box[1] - 24
    draw.text((x, y), mark, font=font, fill=(22, 22, 22))
    OUT.parent.mkdir(parents=True, exist_ok=True)
    image.save(OUT, "PNG")
    print(OUT, image.size)


if __name__ == "__main__":
    main()
