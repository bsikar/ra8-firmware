#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
"""Generate the rabook_compile byte-identity parity fixture headers.

The on-device compiler (rabook_compile_from_epub) must emit a RABOOK1 flat
blob byte-identical to the desktop reference tools/epub_compile/src/epub_compile.py.
The EPUB parity fixture is pinned to a well-formed text-only + SVG EPUB (raster
images are covered separately by the --downscale fixture below). This script
bakes both sides of that comparison into a C header the host test embeds:

  * s_parity_epub[]    -- the fixture .epub bytes (written to a RAM FAT volume
                          and opened with epub, the test's compiler input).
  * s_parity_golden[]  -- the golden RABOOK1 flat blob: epub_compile.py run on
                          the same .epub, with its RBKC chunked container
                          stripped (header + chunk table) and inflated.

Run it via `just tools::rabook_golden` after any change to the format, the
emitter, or the fixture; the committed header is then the frozen acceptance
target the parity test diffs against. The desktop tool needs Pillow installed.

Usage:
    rabook_parity_gen.py SRC_DIR OUT_HEADER [EXAMPLE_HEADER]
    rabook_parity_gen.py --realbook SRC_DIR OUT_HEADER
    rabook_parity_gen.py --downscale OUT_HEADER
    rabook_parity_gen.py --color OUT_HEADER

SRC_DIR holds the fixture's EPUB component files (META-INF/, OEBPS/); the
`mimetype` entry is synthesized as the fixed EPUB constant. Extend the fixture
(add CSS / a sub-1600px image) by editing SRC_DIR, then rerun.

The `--color` form bakes rabook_color_parity_fixture.h: a synthetic RGB PNG plus
the golden 4-bpp blob the desktop tool emits for it on the DEFAULT no-downscale
path (host stb_luma8 + gray4_kernel.gray4_encode). test_ra8_rabook_color_parity.c
decodes the same PNG with the firmware's stb_image and encodes with the same
kernel, so byte-identity proves the default path is one luma and one quantiser
host-vs-device -- decode included -- closing the gray4 parity gap.

The `--realbook` form bakes a single header (s_realbook_epub +
s_realbook_golden_noimg) from a real-book fixture (verbatim Standard Ebooks
chapters) using the desktop tool's --no-images path -- the text/CSS-only golden
the on-device skip-images compile must match byte-for-byte.

The `--downscale` form bakes rabook_downscale_parity_fixture.h: a synthetic gray
source plus the golden 4-bpp blob the desktop tool emits for it via the exact
integer bilinear kernel (tools/epub_compile/src/gray4_kernel.py, a mirror of
ra8_rabook_gray4_downscale/_encode). The firmware kernel run over the same source
must match that golden byte-for-byte, closing the host-vs-device downscale gap
-- the opt-in downscale path is now one deterministic kernel, not a
LANCZOS-vs-bilinear exception.
"""

from __future__ import annotations

import hashlib
import io
import struct
import subprocess
import sys
import tempfile
import zipfile
import zlib
from pathlib import Path

# RBKC chunked container (keep in sync with book_container_t in
# apps/shared_libs/book/inc/book.h): b"RBKC" + <I chunk_bytes + <Q total + <I count
# + <I reserved(0), a (count + 1)-entry <Q offset table, then count
# concatenated zlib streams.
_RBKC_MAGIC = b"RBKC"
_RBKC_HEADER_LEN = 24
_BYTES_PER_ROW = 12
# Fixed ZIP member timestamp so the built .epub is byte-deterministic.
_ZIP_EPOCH = (1980, 1, 1, 0, 0, 0)
_MIMETYPE = b"application/epub+zip"


def _build_epub(src_dir: Path) -> bytes:
    """Pack SRC_DIR into a byte-deterministic .epub (mimetype first, all STORED).

    Every member is stored uncompressed with a fixed timestamp so the embedded
    bytes never drift across zlib versions or run times; both the desktop tool
    and epub read the members by name, so STORED is read identically.
    """
    members = sorted(p for p in src_dir.rglob("*") if p.is_file())
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as zf:
        mt = zipfile.ZipInfo("mimetype", _ZIP_EPOCH)
        mt.compress_type = zipfile.ZIP_STORED
        zf.writestr(mt, _MIMETYPE)
        for path in members:
            rel = path.relative_to(src_dir).as_posix()
            info = zipfile.ZipInfo(rel, _ZIP_EPOCH)
            info.compress_type = zipfile.ZIP_STORED
            zf.writestr(info, path.read_bytes())
    return buf.getvalue()


def _compile_desktop(epub_bytes: bytes, *, no_images: bool = False) -> bytes:
    """Run epub_compile.py on the .epub bytes; return the inflated flat blob.

    When `no_images` is true the desktop tool is invoked with `--no-images`, so
    the emitted blob drops the image table + cover index (text/CSS-only). That
    is the golden the on-device skip-images path (scratch `skip_images = true`)
    must match byte-for-byte.
    """
    repo = Path(__file__).resolve().parents[2]
    tool = repo / "tools" / "epub_compile" / "src" / "epub_compile.py"
    with tempfile.TemporaryDirectory() as td:
        src = Path(td) / "fixture.epub"
        out = Path(td) / "golden.rabook"
        src.write_bytes(epub_bytes)
        argv = [sys.executable, str(tool), str(src), str(out)]
        if no_images:
            argv.append("--no-images")
        subprocess.run(  # noqa: S603 -- fixed argv, trusted in-repo tool + local fixture
            argv,
            check=True,
            capture_output=True,
        )
        container = out.read_bytes()
    if container[: len(_RBKC_MAGIC)] != _RBKC_MAGIC:
        msg = "desktop output is not an RBKC container"
        raise ValueError(msg)
    chunk_bytes, want, count, reserved = struct.unpack_from("<IQII", container, 4)
    if reserved != 0 or chunk_bytes == 0 or count != (want + chunk_bytes - 1) // chunk_bytes:
        msg = "malformed RBKC header"
        raise ValueError(msg)
    offsets = struct.unpack_from(f"<{count + 1}Q", container, _RBKC_HEADER_LEN)
    payload = _RBKC_HEADER_LEN + 8 * (count + 1)
    blob = b"".join(
        zlib.decompress(container[payload + offsets[i] : payload + offsets[i + 1]])
        for i in range(count)
    )
    if len(blob) != want:
        msg = f"inflated size {len(blob)} != header {want}"
        raise ValueError(msg)
    return blob


def _emit_array(name: str, data: bytes) -> str:
    rows = []
    for i in range(0, len(data), _BYTES_PER_ROW):
        chunk = data[i : i + _BYTES_PER_ROW]
        rows.append("  " + "".join(f"0x{b:02X}, " for b in chunk).rstrip())
    body = "\n".join(rows)
    return f"static const uint8_t {name}[] = {{\n{body}\n}};\n"


def _render(epub_bytes: bytes, golden: bytes, golden_noimg: bytes) -> str:
    return (
        "/**\n"
        " * @file rabook_parity_fixture.h\n"
        " * @brief Byte-identity parity fixture for rabook_compile.\n"
        " * @details Pins one synthetic EPUB against desktop-generated RABOOK1\n"
        " *          bytes with and without images for firmware parity checks.\n"
        " *\n"
        " * @generated by scripts/gen/rabook_parity_gen.py "
        "(just tools::rabook_golden);\n"
        " *            do not hand-edit. The generator owns this file's length:\n"
        " *            it bakes the fixture .epub plus the golden RABOOK1 flat\n"
        " *            blobs that tools/epub_compile/src/epub_compile.py emits for it,\n"
        " *            one with images (the default) and one with --no-images (the\n"
        " *            skip-images path: text/CSS-only, no image table or cover).\n"
        " *\n"
        " * @copyright Copyright (c) 2026 Brighton Sikarskie\n"
        " * SPDX-License-Identifier: MIT\n"
        " * @since 0.1.0\n"
        " */\n"
        "#pragma once\n"
        "\n"
        "#include <stdint.h>\n"
        "\n"
        "/** @brief Fixture .epub bytes (text-only, well-formed XHTML). */\n"
        f"{_emit_array('s_parity_epub', epub_bytes)}"
        "\n"
        "/** @brief Golden RABOOK1 flat blob (desktop epub_compile.py, "
        "RBKC-stripped). */\n"
        f"{_emit_array('s_parity_golden', golden)}"
        "\n"
        "/** @brief Golden RABOOK1 flat blob for --no-images "
        "(skip-images path). */\n"
        f"{_emit_array('s_parity_golden_noimg', golden_noimg)}"
        "\n"
        "/** @brief Sizes of the embedded fixture and golden blobs (bytes). */\n"
        "enum : uint32_t {\n"
        f"  k_parity_epub_len = {len(epub_bytes)}U, /**< Length of s_parity_epub in bytes. */\n"
        f"  k_parity_golden_len = {len(golden)}U, "
        "/**< Length of s_parity_golden in bytes. */\n"
        f"  k_parity_golden_noimg_len = {len(golden_noimg)}U, "
        "/**< Length of s_parity_golden_noimg in bytes. */\n"
        "};\n"
    )


def _render_realbook(epub_bytes: bytes, golden_noimg: bytes) -> str:
    return (
        "/**\n"
        " * @file rabook_realbook_fixture.h\n"
        " * @brief Real-book byte-identity fixture for rabook_compile.\n"
        " * @details Pins representative Walden XHTML and its desktop-generated\n"
        " *          text-only RABOOK1 bytes for firmware parity checks.\n"
        " *\n"
        " * @generated by scripts/gen/rabook_parity_gen.py "
        "(just tools::rabook_golden);\n"
        " *            do not hand-edit. Built from real Standard Ebooks Walden\n"
        " *            chapters (tests/fixtures/rabook_realbook/) -- including the\n"
        " *            ones carrying the significant `</abbr> <abbr>` inter-element\n"
        " *            whitespace -- this bakes the fixture .epub plus the golden\n"
        " *            RABOOK1 flat blob that tools/epub_compile/src/epub_compile.py\n"
        " *            emits with --no-images (text/CSS-only). The on-device\n"
        " *            skip-images compile must equal it byte-for-byte, proving the\n"
        " *            chapter DOM (and its preserved inline whitespace) round-trips\n"
        " *            against the desktop reference on real content.\n"
        " *\n"
        " * @copyright Copyright (c) 2026 Brighton Sikarskie\n"
        " * SPDX-License-Identifier: MIT\n"
        " * @since 0.1.0\n"
        " */\n"
        "#pragma once\n"
        "\n"
        "#include <stdint.h>\n"
        "\n"
        "/** @brief Real-book fixture .epub bytes (verbatim Walden chapters). */\n"
        f"{_emit_array('s_realbook_epub', epub_bytes)}"
        "\n"
        "/** @brief Golden RABOOK1 flat blob for --no-images "
        "(skip-images path). */\n"
        f"{_emit_array('s_realbook_golden_noimg', golden_noimg)}"
        "\n"
        "/** @brief Sizes of the embedded fixture and golden blob (bytes). */\n"
        "enum : uint32_t {\n"
        f"  k_realbook_epub_len = {len(epub_bytes)}U, "
        "/**< Length of s_realbook_epub in bytes. */\n"
        f"  k_realbook_golden_noimg_len = {len(golden_noimg)}U, "
        "/**< Length of s_realbook_golden_noimg in bytes. */\n"
        "};\n"
    )


def _render_example(epub_bytes: bytes, golden: bytes) -> str:
    return (
        "/**\n"
        " * @file parity_fixture.h\n"
        " * @brief Baked parity .epub + golden blob for the M33 compile.\n"
        " * @details Pins the shared synthetic EPUB and desktop RABOOK1 bytes so\n"
        " *          the secondary-core compiler can prove byte identity.\n"
        " *\n"
        " * @generated by scripts/gen/rabook_parity_gen.py "
        "(just tools::rabook_golden);\n"
        " *            do not hand-edit. The compile_on_m33 CPU1 image compiles\n"
        " *            s_m33_parity_epub on the Cortex-M33 and the M85 compares the\n"
        " *            emitted blob to s_m33_parity_golden (byte-identity on the\n"
        " *            secondary core). Same fixture + golden as the M85 parity gate.\n"
        " *\n"
        " * @copyright Copyright (c) 2026 Brighton Sikarskie\n"
        " * SPDX-License-Identifier: MIT\n"
        " * @since 0.1.0\n"
        " */\n"
        "#pragma once\n"
        "\n"
        "#include <stdint.h>\n"
        "\n"
        "/** @brief Fixture .epub bytes compiled on the M33 (text/CSS/SVG). */\n"
        f"{_emit_array('s_m33_parity_epub', epub_bytes)}"
        "\n"
        "/** @brief Golden RABOOK1 blob the M33 output must equal byte-for-byte. */\n"
        f"{_emit_array('s_m33_parity_golden', golden)}"
        "\n"
        "/** @brief Sizes of the embedded fixture and golden blobs (bytes). */\n"
        "enum : uint32_t {\n"
        f"  k_m33_parity_epub_len = {len(epub_bytes)}U, "
        "/**< Length of s_m33_parity_epub in bytes. */\n"
        f"  k_m33_parity_golden_len = {len(golden)}U, "
        "/**< Length of s_m33_parity_golden in bytes. */\n"
        "};\n"
    )


# Synthetic downscale-parity source: a 37x21 diagonal ramp mod 256. The mod-256
# wraps give sharp value discontinuities and the 37->16 / 21->9 clamp is a
# non-integer ratio on BOTH axes, so the fixed-point bilinear kernel is exercised
# with real fractional weights -- not a smooth linear field an exact resampler
# could trivially reproduce. max_edge 16 forces the downscale.
_DS_SRC_W = 37
_DS_SRC_H = 21
_DS_MAX_EDGE = 16
_DS_RAMP_X = 29
_DS_RAMP_Y = 53
_DS_BYTE_MASK = 0xFF


def _downscale_source() -> bytes:
    """Deterministic synthetic 8-bpp gray source for the downscale-parity fixture."""
    return bytes(
        ((x * _DS_RAMP_X) + (y * _DS_RAMP_Y)) & _DS_BYTE_MASK
        for y in range(_DS_SRC_H)
        for x in range(_DS_SRC_W)
    )


def _crosscheck_desktop_tool(src: bytes, golden: bytes) -> None:
    """Fail generation unless epub_compile.py emits `golden` for `src` downscaled.

    Encodes `src` as a grayscale PNG, runs the production BlobBuilder image arm
    with the fixture max-edge, and asserts the packed bytes equal the kernel golden
    -- so the baked fixture can never drift from the shipping desktop tool.
    """
    from PIL import Image  # noqa: PLC0415 -- lazy import (Pillow only for this mode)
    from rabook_blob import BlobBuilder  # noqa: PLC0415 -- lazy import (needs sys.path)

    png = io.BytesIO()
    Image.frombytes("L", (_DS_SRC_W, _DS_SRC_H), src).save(png, "PNG")
    builder = BlobBuilder()
    idx = builder.add_raster_image("cover.png", png.getvalue(), max_image_edge=_DS_MAX_EDGE)
    raw = builder.images[idx][4]
    if raw != golden:
        msg = "epub_compile.py downscale output diverged from the gray4_kernel golden"
        raise RuntimeError(msg)


def _render_downscale(src: bytes, out_w: int, out_h: int, golden: bytes, sha_hex: str) -> str:
    return (
        "/**\n"
        " * @file rabook_downscale_parity_fixture.h\n"
        " * @brief Downscale-kernel byte-identity fixture for ra8_rabook_gray4.\n"
        " * @details Pins a synthetic grayscale source against the desktop integer\n"
        " *          downscale kernel's packed output for firmware parity checks.\n"
        " *\n"
        " * @generated by scripts/gen/rabook_parity_gen.py --downscale\n"
        " *            (just tools::rabook_golden); do not hand-edit. Bakes a\n"
        " *            synthetic 8-bpp gray source (s_ds_src) plus the golden 4-bpp\n"
        " *            blob (s_ds_golden) the desktop compiler emits for it via the\n"
        " *            exact integer bilinear kernel (tools/epub_compile/src/gray4_kernel\n"
        " *            .py, a mirror of ra8_rabook_gray4_downscale/_encode).\n"
        " *            test_ra8_rabook_downscale_parity.c runs the firmware kernel over\n"
        " *            s_ds_src and asserts byte-identity to s_ds_golden, so the opt-in\n"
        " *            downscale path is one deterministic kernel host-vs-device.\n"
        " *\n"
        " * @copyright Copyright (c) 2026 Brighton Sikarskie\n"
        " * SPDX-License-Identifier: MIT\n"
        " * @since 0.1.0\n"
        " */\n"
        "#pragma once\n"
        "\n"
        "#include <stdint.h>\n"
        "\n"
        "/** @brief Synthetic 8-bpp gray source (row-major, k_ds_src_w*k_ds_src_h). */\n"
        f"{_emit_array('s_ds_src', src)}"
        "\n"
        "/** @brief Golden 4-bpp packed downscale output (desktop gray4_kernel). */\n"
        f"{_emit_array('s_ds_golden', golden)}"
        "\n"
        "/** @brief SHA-256 (hex) of s_ds_golden -- the host downscale digest. */\n"
        f'static const char s_ds_golden_sha256[] = "{sha_hex}";\n'
        "\n"
        "/** @brief Fixture dimensions and golden length (bytes). */\n"
        "enum : uint32_t {\n"
        f"  k_ds_src_w = {_DS_SRC_W}U, /**< Source width in pixels. */\n"
        f"  k_ds_src_h = {_DS_SRC_H}U, /**< Source height in pixels. */\n"
        f"  k_ds_max_edge = {_DS_MAX_EDGE}U, /**< Maximum output edge in pixels. */\n"
        f"  k_ds_out_w = {out_w}U, /**< Downscaled width in pixels. */\n"
        f"  k_ds_out_h = {out_h}U, /**< Downscaled height in pixels. */\n"
        f"  k_ds_golden_len = {len(golden)}U, /**< Length of s_ds_golden in bytes. */\n"
        "};\n"
    )


def _main_downscale(argv: list[str]) -> int:
    if len(argv) != 3:  # noqa: PLR2004 -- --downscale OUT_HEADER
        sys.stderr.write("usage: rabook_parity_gen.py --downscale OUT_HEADER\n")
        return 2
    out = Path(argv[2])
    repo = Path(__file__).resolve().parents[2]
    sys.path.insert(0, str(repo / "tools" / "epub_compile" / "src"))

    from gray4_kernel import gray4_transcode  # noqa: PLC0415 -- needs the sys.path insert

    src = _downscale_source()
    out_w, out_h, golden = gray4_transcode(src, _DS_SRC_W, _DS_SRC_H, _DS_MAX_EDGE)
    _crosscheck_desktop_tool(src, golden)
    sha_hex = hashlib.sha256(golden).hexdigest()
    out.write_text(_render_downscale(src, out_w, out_h, golden, sha_hex), encoding="ascii")
    sys.stdout.write(
        f"{out}: {_DS_SRC_W}x{_DS_SRC_H} -> {out_w}x{out_h} gray4 downscale, "
        f"{len(golden)} B golden (sha256 {sha_hex})\n"
    )
    return 0


# Synthetic colour-parity source: a 16x16 RGB grid whose channels advance by
# co-prime steps, so pure primaries and mixed hues all appear -- including many
# triples where PIL's ITU-R 601-2 convert("L") and the divergent gray8 quantiser
# values would disagree with the device's stb decode. The point is a
# COLOUR source: the golden below is the production add_raster_image output (host
# stb_luma8 + gray4_encode), and the firmware test decodes the SAME PNG with
# stb_image and encodes with the SAME kernel -- byte-identity proves host and
# device share one luma and one quantiser, decode included.
_COLOR_W = 16
_COLOR_H = 16
_COLOR_R_STEP = 1
_COLOR_G_STEP = 5
_COLOR_B_STEP = 11
_COLOR_BYTE_MASK = 0xFF


def _color_source_rgb() -> bytes:
    """Deterministic 16x16 RGB source (row-major, 3 bytes/pixel) for the fixture."""
    out = bytearray()
    for i in range(_COLOR_W * _COLOR_H):
        out.append((i * _COLOR_R_STEP) & _COLOR_BYTE_MASK)
        out.append((i * _COLOR_G_STEP) & _COLOR_BYTE_MASK)
        out.append((i * _COLOR_B_STEP) & _COLOR_BYTE_MASK)
    return bytes(out)


def _render_color(png: bytes, golden: bytes, sha_hex: str, crc: int) -> str:
    return (
        "/**\n"
        " * @file rabook_color_parity_fixture.h\n"
        " * @brief Colour-raster host-vs-device byte-identity fixture.\n"
        " * @details Pins a synthetic RGB PNG against the desktop luma and gray4\n"
        " *          pipeline's packed output for firmware parity checks.\n"
        " *\n"
        " * @generated by scripts/gen/rabook_parity_gen.py --color\n"
        " *            (just tools::rabook_golden); do not hand-edit. Bakes a\n"
        " *            synthetic RGB PNG source (s_color_src_png) plus the golden\n"
        " *            4-bpp blob (s_color_golden) the desktop compiler emits for it\n"
        " *            through the shared luma + quantiser (stb_luma8 ->\n"
        " *            gray4_kernel.gray4_encode). test_ra8_rabook_color_parity.c\n"
        " *            decodes the SAME PNG with stb_image and encodes with the SAME\n"
        " *            firmware kernel, asserting byte-identity -- so the no-downscale\n"
        " *            default path is one luma and one quantiser host-vs-device,\n"
        " *            decode included.\n"
        " *\n"
        " * @copyright Copyright (c) 2026 Brighton Sikarskie\n"
        " * SPDX-License-Identifier: MIT\n"
        " * @since 0.1.0\n"
        " */\n"
        "#pragma once\n"
        "\n"
        "#include <stdint.h>\n"
        "\n"
        "/** @brief Synthetic RGB source, PNG-encoded (stb_image / Pillow decodable). */\n"
        f"{_emit_array('s_color_src_png', png)}"
        "\n"
        "/** @brief Golden 4-bpp packed output (host stb_luma8 + gray4_kernel). */\n"
        f"{_emit_array('s_color_golden', golden)}"
        "\n"
        "/** @brief SHA-256 (hex) of s_color_golden -- the host digest. */\n"
        f'static const char s_color_golden_sha256[] = "{sha_hex}";\n'
        "\n"
        "/** @brief Source dimensions, PNG length, golden length, and golden CRC-32. */\n"
        "enum : uint32_t {\n"
        f"  k_color_img_w = {_COLOR_W}U, /**< Source image width in pixels. */\n"
        f"  k_color_img_h = {_COLOR_H}U, /**< Source image height in pixels. */\n"
        f"  k_color_src_png_len = {len(png)}U, /**< Length of s_color_src_png in bytes. */\n"
        f"  k_color_golden_len = {len(golden)}U, /**< Length of s_color_golden in bytes. */\n"
        f"  k_color_golden_crc32 = 0x{crc:08X}U, /**< CRC-32/ISO-HDLC of s_color_golden. */\n"
        "};\n"
    )


def _main_color(argv: list[str]) -> int:
    if len(argv) != 3:  # noqa: PLR2004 -- --color OUT_HEADER
        sys.stderr.write("usage: rabook_parity_gen.py --color OUT_HEADER\n")
        return 2
    out = Path(argv[2])
    repo = Path(__file__).resolve().parents[2]
    sys.path.insert(0, str(repo / "tools" / "epub_compile" / "src"))

    from PIL import Image  # noqa: PLC0415 -- lazy import (Pillow only for this mode)
    from rabook_blob import BlobBuilder  # noqa: PLC0415 -- lazy import (needs sys.path)

    rgb = _color_source_rgb()
    png_buf = io.BytesIO()
    Image.frombytes("RGB", (_COLOR_W, _COLOR_H), rgb).save(png_buf, "PNG")
    png = png_buf.getvalue()

    builder = BlobBuilder()
    idx = builder.add_raster_image("cover.png", png)
    golden = builder.images[idx][4]  # packed 4-bpp bytes (default no-downscale path)
    sha_hex = hashlib.sha256(golden).hexdigest()
    crc = zlib.crc32(golden) & 0xFFFFFFFF
    out.write_text(_render_color(png, golden, sha_hex, crc), encoding="ascii")
    sys.stdout.write(
        f"{out}: {_COLOR_W}x{_COLOR_H} RGB -> {len(golden)} B gray4 golden "
        f"(crc32 {crc:08X}, sha256 {sha_hex})\n"
    )
    return 0


def _main_realbook(argv: list[str]) -> int:
    if len(argv) != 4:  # noqa: PLR2004 -- --realbook SRC_DIR OUT_DIR_OR_HEADER
        sys.stderr.write("usage: rabook_parity_gen.py --realbook SRC_DIR OUT_DIR\n")
        return 2
    src_dir = Path(argv[2])
    out = Path(argv[3])
    epub_bytes = _build_epub(src_dir)
    golden_noimg = _compile_desktop(epub_bytes, no_images=True)
    if out.suffix == ".h":
        out.write_text(_render_realbook(epub_bytes, golden_noimg), encoding="ascii")
    else:
        out.mkdir(parents=True, exist_ok=True)
        (out / "realbook.epub").write_bytes(epub_bytes)
        (out / "realbook_golden_noimg.rabook").write_bytes(golden_noimg)
    sys.stdout.write(
        f"{out}: {len(epub_bytes)} B epub -> {len(golden_noimg)} B --no-images golden blob\n"
    )
    return 0


def main(argv: list[str]) -> int:
    """Generate one of the .rabook byte-identity parity fixtures.

    Four modes -- default, ``--realbook``, ``--downscale`` and ``--color`` -- each
    baking a different input through the compiler and emitting the expected output
    as a C header. The firmware then asserts it reproduces those bytes exactly,
    which is what proves the host compiler and the on-device one agree.

    Returns 0 on success, non-zero on a usage error.
    """
    if len(argv) >= 2 and argv[1] == "--downscale":  # noqa: PLR2004 -- mode flag
        return _main_downscale(argv)
    if len(argv) >= 2 and argv[1] == "--color":  # noqa: PLR2004 -- mode flag
        return _main_color(argv)
    if len(argv) >= 2 and argv[1] == "--realbook":  # noqa: PLR2004 -- mode flag
        return _main_realbook(argv)
    if len(argv) not in (3, 4):
        sys.stderr.write(
            "usage: rabook_parity_gen.py SRC_DIR OUT_HEADER [EXAMPLE_HEADER]\n"
            "       rabook_parity_gen.py --realbook SRC_DIR OUT_HEADER\n"
            "       rabook_parity_gen.py --downscale OUT_HEADER\n"
            "       rabook_parity_gen.py --color OUT_HEADER\n"
        )
        return 2
    src_dir = Path(argv[1])
    out = Path(argv[2])
    epub_bytes = _build_epub(src_dir)
    golden = _compile_desktop(epub_bytes)
    golden_noimg = _compile_desktop(epub_bytes, no_images=True)
    if out.suffix == ".h":
        out.write_text(_render(epub_bytes, golden, golden_noimg), encoding="ascii")
    else:
        out.mkdir(parents=True, exist_ok=True)
        (out / "parity.epub").write_bytes(epub_bytes)
        (out / "parity_golden.rabook").write_bytes(golden)
        (out / "parity_golden_noimg.rabook").write_bytes(golden_noimg)
    sys.stdout.write(
        f"{out}: {len(epub_bytes)} B epub -> {len(golden)} B golden blob "
        f"(+{len(golden_noimg)} B --no-images golden)\n"
    )
    if len(argv) == 4:  # noqa: PLR2004 -- the optional example-header arg
        example = Path(argv[3])
        example.write_text(_render_example(epub_bytes, golden), encoding="ascii")
        sys.stdout.write(f"{example}: example-side header written\n")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
