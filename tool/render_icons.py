"""Renders the OffBeat logo (assets/logo/offbeat.svg) into the PNG files used
for the app icon and splash screen.

The logo is only rounded rectangles, so it is drawn directly with Pillow.
If the logo changes, update the shapes below and run:

    python3 tool/render_icons.py
    dart run flutter_launcher_icons
    dart run flutter_native_splash:create
"""

from pathlib import Path

from PIL import Image, ImageDraw

INK = (0x11, 0x11, 0x14, 255)
ACCENT = (0xFF, 0xB2, 0x38, 255)
WHITE = (255, 255, 255, 255)
BASELINE = (255, 255, 255, 64)  # white at 25% opacity

# Shapes in the 512x512 coordinates of offbeat.svg: (x, y, w, h, radius).
BACKGROUND = (0, 0, 512, 512, 112)
WHITE_BARS = [
    (96, 236, 40, 80, 20),
    (164, 186, 40, 130, 20),
    (300, 206, 40, 110, 20),
    (368, 246, 40, 70, 20),
]
OFF_BAR = (232, 116, 40, 150, 20)
BASE = (96, 356, 312, 14, 7)

# Bounding box of the bars + baseline (without the background).
CONTENT = (96, 116, 408, 370)

SUPERSAMPLE = 4
OUT = Path(__file__).resolve().parent.parent / "assets" / "icon"


def draw_shapes(draw, scale, dx, dy, mono=False, background=False):
    def rect(shape, fill):
        x, y, w, h, r = shape
        s = scale
        draw.rounded_rectangle(
            (dx + x * s, dy + y * s, dx + (x + w) * s, dy + (y + h) * s),
            radius=r * s,
            fill=fill,
        )

    if background:
        rect(BACKGROUND, INK)
    for bar in WHITE_BARS:
        rect(bar, WHITE)
    rect(OFF_BAR, WHITE if mono else ACCENT)


def render(name, size, *, background=False, mono=False, content_ratio=None):
    """content_ratio: diagonal of the bars as a share of the image size
    (for icons that must fit a circular safe zone). None = whole logo."""
    big = size * SUPERSAMPLE
    image = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    draw = ImageDraw.Draw(image)

    if content_ratio is None:
        scale = big / 512
        dx = dy = 0
    else:
        x0, y0, x1, y1 = CONTENT
        diagonal = ((x1 - x0) ** 2 + (y1 - y0) ** 2) ** 0.5
        scale = big * content_ratio / diagonal
        dx = big / 2 - (x0 + x1) / 2 * scale
        dy = big / 2 - (y0 + y1) / 2 * scale

    draw_shapes(draw, scale, dx, dy, mono=mono, background=background)
    # The baseline is see-through, so draw it on its own layer and blend it.
    layer = Image.new("RGBA", image.size, (0, 0, 0, 0))
    x, y, w, h, r = BASE
    ImageDraw.Draw(layer).rounded_rectangle(
        (dx + x * scale, dy + y * scale, dx + (x + w) * scale, dy + (y + h) * scale),
        radius=r * scale,
        fill=BASELINE,
    )
    image.alpha_composite(layer)
    image = image.resize((size, size), Image.LANCZOS)
    OUT.mkdir(parents=True, exist_ok=True)
    image.save(OUT / name)
    print("wrote", OUT / name)


if __name__ == "__main__":
    # Full logo with its dark rounded square (legacy Android icon, Windows).
    render("icon.png", 1024, background=True)
    # Android adaptive icon layers: the bars must stay inside the safe zone.
    render("icon_foreground.png", 1024, content_ratio=0.6)
    render("icon_monochrome.png", 1024, mono=True, content_ratio=0.6)
    # Splash screen logo (Android 12+ shows it inside a circle).
    render("splash.png", 1152, content_ratio=0.5)
