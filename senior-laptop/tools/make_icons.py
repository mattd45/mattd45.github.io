"""Draws the three tile logos (simplified Facebook, Gmail and Google Docs marks) as PNGs.
Run: python tools/make_icons.py   -> writes shell/icons/*.png (committed; not needed at install)."""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFont

OUT = Path(__file__).resolve().parents[1] / "shell" / "icons"
BIG, SMALL = 1024, 128


def canvas():
    img = Image.new("RGBA", (BIG, BIG), (0, 0, 0, 0))
    return img, ImageDraw.Draw(img)


def save(img, name):
    OUT.mkdir(parents=True, exist_ok=True)
    img.resize((SMALL, SMALL), Image.LANCZOS).save(OUT / name)


def facebook():
    img, d = canvas()
    d.ellipse((24, 24, BIG - 24, BIG - 24), fill="#1877F2")
    font = ImageFont.truetype("arialbd.ttf", 900)
    d.text((BIG * 0.56, BIG * 0.93), "f", font=font, fill="white", anchor="ms")
    save(img, "facebook.png")


def gmail():
    img, d = canvas()
    d.rounded_rectangle((60, 190, BIG - 60, BIG - 190), 60, fill="white", outline="#C8C6C3", width=16)
    d.rectangle((60, 250, 190, BIG - 250), fill="#4285F4")
    d.rectangle((BIG - 190, 250, BIG - 60, BIG - 250), fill="#34A853")
    d.line([(125, 260), (BIG / 2, 600), (BIG - 125, 260)], fill="#EA4335", width=110, joint="curve")
    save(img, "gmail.png")


def docs():
    img, d = canvas()
    d.polygon([(220, 40), (640, 40), (820, 220), (820, 984), (220, 984)], fill="#4285F4")
    d.polygon([(640, 40), (640, 220), (820, 220)], fill="#A1C2FA")
    for y in (430, 560, 690, 820):
        d.rounded_rectangle((330, y, 710, y + 55), 20, fill="white")
    save(img, "docs.png")


if __name__ == "__main__":
    facebook(); gmail(); docs()
