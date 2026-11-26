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

TILE = (0x14, 0x18, 0x17, 255)  # the tile: graphite, like the app
PHOSPHOR = (0x43, 0xD3, 0xA7, 255)  # the bars, lit like level lights
OFF_BEAT = (0xEA, 0xF0, 0xEC, 255)  # the lifted bar, the one that's off
WHITE = (255, 255, 255, 255)

# Shapes in the 512x512 coordinates of offbeat.svg: (x, y, w, h, radius).
BACKGROUND = (0, 0, 512, 512, 104)
BARS = [
    (102, 272, 56, 128, 28),
    (186, 216, 56, 184, 28),
    (354, 244, 56, 156, 28),
    (270, 112, 56, 168, 28),  # the off beat, lifted out of the row
]

# Bounding box of the bars (without the background).
CONTENT = (102, 112, 410, 400)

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
        rect(BACKGROUND, TILE)
    for bar in BARS:
        lifted = bar is BARS[-1]
        rect(bar, WHITE if mono else OFF_BEAT if lifted else PHOSPHOR)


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
    image = image.resize((size, size), Image.LANCZOS)
    OUT.mkdir(parents=True, exist_ok=True)
    image.save(OUT / name)
    print("wrote", OUT / name)


def render_tile(name, size, tile_ratio):
    """The whole logo (tile and bars) centered on a transparent image."""
    big = size * SUPERSAMPLE
    image = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    scale = big * tile_ratio / 512
    offset = (big - 512 * scale) / 2
    draw_shapes(ImageDraw.Draw(image), scale, offset, offset, background=True)
    image = image.resize((size, size), Image.LANCZOS)
    image.save(OUT / name)
    print("wrote", OUT / name)


if __name__ == "__main__":
    # Full logo with its graphite rounded square (legacy Android icon, Windows).
    render("icon.png", 1024, background=True)
    # Android adaptive icon layers: the bars must stay inside the safe zone.
    render("icon_foreground.png", 1024, content_ratio=0.6)
    render("icon_monochrome.png", 1024, mono=True, content_ratio=0.6)
    # Splash screen: the tile on the dark background (Android 12+
    # shows it inside a circle, so it is drawn small enough to fit).
    render_tile("splash.png", 1152, tile_ratio=0.55)
