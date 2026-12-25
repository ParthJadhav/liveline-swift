#!/usr/bin/env python3
"""Build consistently cropped chart tiles for the README gallery."""

from __future__ import annotations

from collections import deque
import os
from pathlib import Path
import sys

try:
    import imagequant
    from PIL import Image
except ImportError as error:
    sys.exit(
        f"build-readme-media.py needs {error.name}. From the repository root, run:\n"
        "  python3 -m venv .build/readme-media-venv"
        " && source .build/readme-media-venv/bin/activate"
        " && python3 -m pip install -r scripts/readme-media-requirements.txt"
    )


ROOT = Path(__file__).resolve().parents[1]
SOURCE_DIR = Path(
    os.environ.get("README_CHART_SOURCE_DIR", ROOT / "Media" / "storybook-chart-only")
)
if not SOURCE_DIR.is_absolute():
    SOURCE_DIR = ROOT / SOURCE_DIR
OUT_DIR = ROOT / "Media" / "readme" / "charts"

# Removes the simulator chrome and the unused lower portion of each Storybook
# capture while retaining the complete chart panel.
PANEL_CROP = (46, 226, 1160, 1164)
OUTPUT_WIDTH = 900

CHARTS = [
    ("line-basic-dark", "Line"),
    ("candle-basic", "Candlestick"),
    ("multi-basic", "Multi-series"),
    ("bar-basic", "Bar"),
    ("range-basic", "Range band"),
    ("scatter-basic", "Scatter"),
    ("step-basic", "Step"),
    ("lollipop-basic", "Lollipop"),
    ("bubble-basic", "Bubble"),
    ("boxplot-basic", "Box plot"),
    ("waterfall-basic", "Waterfall"),
    ("errorbar-basic", "Error bar"),
    ("dumbbell-basic", "Dumbbell"),
    ("stackedbar-basic", "Stacked bar"),
    ("stackedarea-basic", "Stacked area"),
    ("timeline-basic", "Timeline"),
    ("heatmap-basic", "Heatmap"),
    ("radar-basic", "Radar"),
    ("donut-basic", "Donut"),
    ("gauge-basic", "Gauge"),
    ("funnel-basic", "Funnel"),
    ("stacked-area-stream", "Streamgraph"),
    ("histogram-basic", "Histogram"),
    ("bullet-basic", "Bullet"),
    ("treemap-basic", "Treemap"),
    ("sunburst-basic", "Sunburst"),
    ("sankey-basic", "Sankey"),
]


def remove_edge_background(image: Image.Image) -> None:
    width, height = image.size
    pixels = image.load()
    visited: set[tuple[int, int]] = set()
    queue: deque[tuple[int, int]] = deque()

    def is_background(x: int, y: int) -> bool:
        red, green, blue, alpha = pixels[x, y]
        return alpha > 0 and red >= 242 and green >= 242 and blue >= 242

    for x in range(width):
        if is_background(x, 0):
            queue.append((x, 0))
        if is_background(x, height - 1):
            queue.append((x, height - 1))

    for y in range(height):
        if is_background(0, y):
            queue.append((0, y))
        if is_background(width - 1, y):
            queue.append((width - 1, y))

    while queue:
        x, y = queue.popleft()
        if (x, y) in visited or not is_background(x, y):
            continue
        visited.add((x, y))
        pixels[x, y] = (255, 255, 255, 0)
        if x > 0:
            queue.append((x - 1, y))
        if x + 1 < width:
            queue.append((x + 1, y))
        if y > 0:
            queue.append((x, y - 1))
        if y + 1 < height:
            queue.append((x, y + 1))


def build_tile(slug: str) -> None:
    source = Image.open(SOURCE_DIR / f"{slug}.png").convert("RGBA")
    panel = source.crop(PANEL_CROP)
    remove_edge_background(panel)
    bounds = panel.getbbox()
    if bounds is not None:
        panel = panel.crop(bounds)

    scale = OUTPUT_WIDTH / panel.width
    tile = panel.resize(
        (OUTPUT_WIDTH, round(panel.height * scale)),
        Image.Resampling.LANCZOS,
    )
    # A 256-color palette cuts the tiles to about a third of their 32-bit size.
    # Dithering stays off because it would add noise to flat fills.
    tile = imagequant.quantize_pil_image(tile, dithering_level=0.0)
    tile.save(OUT_DIR / f"{slug}.png", optimize=True)


def main() -> None:
    # Lets the capture workflow confirm the imports above before it starts.
    if sys.argv[1:] == ["--check"]:
        return
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    for slug, _ in CHARTS:
        build_tile(slug)
    print(f"Wrote {len(CHARTS)} README chart tiles to {OUT_DIR}")


if __name__ == "__main__":
    main()
