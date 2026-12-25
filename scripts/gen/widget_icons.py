#!/usr/bin/env python3
"""Generate the packed 2-bit nav icon atlas from the checked-in SVG sources."""

from __future__ import annotations

import argparse
import math
import struct
import sys
import tempfile
import xml.etree.ElementTree as ET
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "libs/os/fw_widget/src/icons"
OUTPUT = ROOT / "libs/os/fw_widget/src/icons_atlas.bin"
NAMES = ("back", "chevron_right", "play", "pause", "home", "library", "music", "settings", "search")
SIZE = 16
SCALE = 4
VIEWBOX_FIELD_COUNT = 4
MIN_POLYGON_COORDS = 6


def _finite_float(raw: str, label: str, source_name: str) -> float:
    val = float(raw)
    if not math.isfinite(val):
        msg = f"non-finite SVG {label} in {source_name}: {raw!r}"
        raise ValueError(msg)
    return val


def number_list(value: str) -> list[float]:
    """Parse whitespace- or comma-separated finite SVG coordinate values."""
    values = [float(item) for item in value.replace(",", " ").split()]
    if any(not math.isfinite(item) for item in values):
        msg = f"non-finite SVG coordinate in {value!r}"
        raise ValueError(msg)
    return values


def parse_viewbox(raw: str, source_name: str) -> tuple[float, float]:
    """Parse and validate a 4-number SVG viewBox with positive dimensions."""
    values = number_list(raw)
    if len(values) != VIEWBOX_FIELD_COUNT or values[2] <= 0 or values[3] <= 0:
        msg = f"invalid SVG viewBox in {source_name}: {raw!r}"
        raise ValueError(msg)
    return values[2], values[3]


def render(path: Path) -> bytes:
    """Rasterize one checked-in monochrome icon SVG into packed 2-bit pixels."""
    root = ET.parse(path).getroot()  # noqa: S314 -- parses checked-in icon SVG sources only
    width, height = parse_viewbox(root.attrib.get("viewBox", "0 0 16 16"), path.name)
    image = Image.new("L", (SIZE * SCALE, SIZE * SCALE), 255)
    draw = ImageDraw.Draw(image)
    sx, sy = SIZE * SCALE / width, SIZE * SCALE / height
    for shape in root:
        tag = shape.tag.rsplit("}", 1)[-1]
        fill_attr = shape.attrib.get("fill", "#000").lower()
        color = 0 if fill_attr not in ("none", "white", "#fff", "#ffffff") else 255
        if tag == "polygon":
            points = number_list(shape.attrib["points"])
            if len(points) < MIN_POLYGON_COORDS or len(points) % 2 != 0:
                msg = f"invalid SVG polygon points in {path.name}: {len(points)} values"
                raise ValueError(msg)
            poly = [(points[i] * sx, points[i + 1] * sy) for i in range(0, len(points), 2)]
            draw.polygon(poly, fill=color)
        elif tag == "rect":
            x = _finite_float(shape.get("x", "0"), "rect.x", path.name)
            y = _finite_float(shape.get("y", "0"), "rect.y", path.name)
            w = _finite_float(shape.attrib["width"], "rect.width", path.name)
            h = _finite_float(shape.attrib["height"], "rect.height", path.name)
            if w <= 0 or h <= 0:
                msg = f"non-positive SVG rect dimensions in {path.name}: ({w}, {h})"
                raise ValueError(msg)
            draw.rectangle((x * sx, y * sy, (x + w) * sx - 1, (y + h) * sy - 1), fill=color)
        elif tag == "circle":
            cx = _finite_float(shape.attrib["cx"], "circle.cx", path.name)
            cy = _finite_float(shape.attrib["cy"], "circle.cy", path.name)
            radius = _finite_float(shape.attrib["r"], "circle.r", path.name)
            if radius <= 0:
                msg = f"non-positive SVG circle radius in {path.name}: {radius}"
                raise ValueError(msg)
            bbox = (
                (cx - radius) * sx,
                (cy - radius) * sy,
                (cx + radius) * sx,
                (cy + radius) * sy,
            )
            draw.ellipse(bbox, fill=color)
        else:
            msg = f"unsupported SVG element {tag} in {path.name}"
            raise ValueError(msg)
    small = image.resize((SIZE, SIZE), Image.Resampling.LANCZOS)
    levels = [min(3, (255 - pixel) * 3 // 255) for pixel in small.tobytes()]
    packed = bytearray()
    for offset in range(0, len(levels), 4):
        packed.append(sum(levels[offset + bit] << (6 - 2 * bit) for bit in range(4)))
    return bytes(packed)


def generate() -> bytes:
    """Build the R8IA widget icon atlas header and packed glyph records."""
    records = b"".join(render(SOURCE / f"{name}.svg") for name in NAMES)
    return b"R8IA" + struct.pack("<BBH", 1, len(NAMES), SIZE) + records


def selftest() -> int:
    """Verify SVG validation and 2-bit icon packing offline."""
    expected_bytes = (SIZE * SIZE) // 4
    valid_svg = (
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 16 16">'
        '<rect x="1" y="1" width="14" height="14" fill="#000"/>'
        '<polygon points="4,4 12,8 4,12" fill="#fff"/>'
        '<circle cx="8" cy="8" r="2" fill="#000"/>'
        "</svg>"
    )
    bad_svgs = {
        "short_vb.svg": '<svg viewBox="0 0 16"></svg>',
        "zero_vb.svg": '<svg viewBox="0 0 0 16"></svg>',
        "odd_poly.svg": '<svg viewBox="0 0 16 16"><polygon points="0,0 8,8 16"/></svg>',
        "neg_rect.svg": '<svg viewBox="0 0 16 16"><rect width="-1" height="4"/></svg>',
        "zero_circle.svg": '<svg viewBox="0 0 16 16"><circle cx="8" cy="8" r="0"/></svg>',
        "nan_coord.svg": '<svg viewBox="0 0 16 16"><circle cx="nan" cy="8" r="2"/></svg>',
        "unsupported.svg": '<svg viewBox="0 0 16 16"><path d="M0 0"/></svg>',
    }
    failures: list[str] = []
    with tempfile.TemporaryDirectory(prefix="ra8-widget-icons-") as td:
        tmp_dir = Path(td)
        valid_path = tmp_dir / "valid.svg"
        valid_path.write_text(valid_svg, encoding="utf-8")
        packed = render(valid_path)
        if len(packed) != expected_bytes or not any(packed):
            failures.append(f"unexpected packed output: len={len(packed)}")
        for name, body in bad_svgs.items():
            bad_path = tmp_dir / name
            bad_path.write_text(body, encoding="utf-8")
            try:
                render(bad_path)
            except ValueError:
                continue
            failures.append(f"{name} did not raise ValueError")
    if failures:
        for failure in failures:
            print(f"selftest: widget_icons.py FAIL: {failure}", file=sys.stderr)
        return 1
    print(
        f"selftest: widget_icons.py OK (1 valid SVG -> {expected_bytes}B, "
        f"{len(bad_svgs)} invalid SVGs rejected)"
    )
    return 0


def main() -> int:
    """Write or verify the checked-in widget icon atlas."""
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true", help="fail when the packed atlas is stale")
    parser.add_argument(
        "--selftest", action="store_true", help="run offline SVG validation selftest"
    )
    args = parser.parse_args()
    if args.selftest:
        return selftest()
    data = generate()
    if args.check:
        if not OUTPUT.exists() or OUTPUT.read_bytes() != data:
            print(f"stale widget icon atlas: {OUTPUT.relative_to(ROOT)}")
            return 1
        print(f"{len(NAMES)} icons current ({len(data)} bytes)")
        return 0
    OUTPUT.write_bytes(data)
    print(f"wrote {OUTPUT.relative_to(ROOT)} ({len(data)} bytes)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
