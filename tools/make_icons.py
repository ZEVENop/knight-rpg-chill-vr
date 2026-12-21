#!/usr/bin/env python3
"""Generate launcher icons + boot splash (PIL, no binary assets in git).

The repo snapshot is text-only, so the PNGs are generated locally:
    python3 tools/make_icons.py
Outputs assets/icon/icon_192.png, icon_foreground_432.png,
icon_background_432.png and assets/icon/splash.png (1280x720).
Design matches icon.svg: silver shield, gold rim, red cross on navy.
"""
import os
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.join(os.path.dirname(__file__), "..")
OUT = os.path.join(ROOT, "assets", "icon")
NAVY = (27, 42, 74, 255)
NAVY_DARK = (13, 18, 31, 255)
SILVER = (200, 204, 212, 255)
GOLD = (242, 193, 78, 255)
RED = (138, 31, 45, 255)


def shield(draw, cx, cy, w, h):
    """Shield centred at (cx, cy), w wide, h tall."""
    x0, x1 = cx - w / 2, cx + w / 2
    y0, y1 = cy - h / 2, cy + h / 2
    pts = [(cx, y0), (x1, y0 + h * 0.13), (x1, cy),
           (cx, y1), (x0, cy), (x0, y0 + h * 0.13)]
    draw.polygon(pts, fill=SILVER, outline=GOLD, width=max(2, int(w * 0.045)))
    bar = w * 0.11
    draw.rectangle([cx - bar / 2, y0 + h * 0.08, cx + bar / 2, y1 - h * 0.08],
                   fill=RED)
    draw.rectangle([x0 + w * 0.14, cy - h * 0.16 - bar / 2,
                    x1 - w * 0.14, cy - h * 0.16 + bar / 2], fill=RED)
    r = w * 0.075
    draw.ellipse([cx - r, cy - h * 0.16 - r, cx + r, cy - h * 0.16 + r],
                 fill=GOLD)


def main():
    os.makedirs(OUT, exist_ok=True)
    # Main 192 icon (full-bleed navy + shield).
    img = Image.new("RGBA", (192, 192), NAVY)
    shield(ImageDraw.Draw(img), 96, 96, 118, 152)
    img.save(os.path.join(OUT, "icon_192.png"))
    # Adaptive icon: background = navy gradient, foreground = shield
    # inside the safe zone (centre ~66%).
    bg = Image.new("RGBA", (432, 432), NAVY)
    d = ImageDraw.Draw(bg)
    for y in range(432):
        t = y / 431
        d.line([(0, y), (432, y)], fill=tuple(
            int(NAVY[i] + (NAVY_DARK[i] - NAVY[i]) * t) for i in range(3)) + (255,))
    bg.save(os.path.join(OUT, "icon_background_432.png"))
    fg = Image.new("RGBA", (432, 432), (0, 0, 0, 0))
    shield(ImageDraw.Draw(fg), 216, 216, 210, 270)
    fg.save(os.path.join(OUT, "icon_foreground_432.png"))
    # Boot splash 1280x720: gradient sky, shield, title.
    splash = Image.new("RGBA", (1280, 720), NAVY_DARK)
    d = ImageDraw.Draw(splash)
    top, bottom = (16, 24, 48), (58, 36, 72)
    for y in range(720):
        t = y / 719
        d.line([(0, y), (1280, y)], fill=tuple(
            int(top[i] + (bottom[i] - top[i]) * t) for i in range(3)) + (255,))
    shield(d, 640, 300, 220, 284)
    font_path = "/usr/share/fonts/truetype/dejavu/DejaVuSerif-Bold.ttf"
    try:
        title_font = ImageFont.truetype(font_path, 92)
        sub_font = ImageFont.truetype(font_path, 40)
    except OSError:
        title_font = sub_font = ImageFont.load_default()
    d.text((640, 520), "KNIGHTBOUND", font=title_font, fill=GOLD,
           anchor="mm")
    d.text((640, 592), "— Chill Kingdom —", font=sub_font,
           fill=(235, 225, 200, 255), anchor="mm")
    splash.convert("RGB").save(os.path.join(OUT, "splash.png"))
    print("icons written to", os.path.normpath(OUT))


if __name__ == "__main__":
    main()
