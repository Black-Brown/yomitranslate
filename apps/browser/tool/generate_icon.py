"""Genera el icono Android de YomiTranslate: 翻 blanco sobre azul marino.

Uso, desde apps/browser: python tool/generate_icon.py [fuente japonesa]
Requiere Pillow. Los PNG resultantes se guardan en el repositorio.
"""
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

FONT = sys.argv[1] if len(sys.argv) > 1 else "C:/Windows/Fonts/YuGothB.ttc"
NAVY = (11, 17, 32, 255)  # Igual que values/ic_launcher_background.xml
WHITE = (255, 255, 255, 255)
RES = Path("android/app/src/main/res")
DENSITIES = {"mdpi": 1, "hdpi": 1.5, "xhdpi": 2, "xxhdpi": 3, "xxxhdpi": 4}


def glyph(canvas, height, radius=None):
    """Centra por la tinta del carácter, no por la caja de la fuente."""
    big = canvas * 4
    image = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)
    if radius is not None:
        draw.rounded_rectangle((0, 0, big - 1, big - 1), big * radius, fill=NAVY)
    font = ImageFont.truetype(FONT, round(big * height))
    left, top, right, bottom = draw.textbbox((0, 0), "翻", font=font)
    at = ((big - right - left) / 2, (big - bottom - top) / 2)
    draw.text(at, "翻", font=font, fill=WHITE)
    return image.resize((canvas, canvas), Image.LANCZOS)


for name, scale in DENSITIES.items():
    folder = RES / f"mipmap-{name}"
    folder.mkdir(parents=True, exist_ok=True)
    glyph(round(48 * scale), 0.66, 0.22).save(folder / "ic_launcher.png")
    # Lienzo de 108 dp; el carácter ocupa unos 46 dp: su diagonal cabe en 66 dp.
    glyph(round(108 * scale), 0.44).save(folder / "ic_launcher_foreground.png")
