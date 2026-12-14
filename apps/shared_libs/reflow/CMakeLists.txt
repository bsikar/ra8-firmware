# SPDX-License-Identifier: MIT
# Copyright (c) 2026 Brighton Sikarskie
#
# apps/shared_libs/reflow -- HTML/CSS reflow + paginate engine for the ereader.
#
# Domain layer that takes XHTML (typically the per-chapter byte buffer
# returned by epub_load_chapter()) plus a viewport size and a TTF
# font, runs a greedy line-break + page-break pass, and rasterises the
# resulting pages into a caller-owned ra8_gfx framebuffer.
#
# Layout:
#   inc/reflow.h                public API
#   src/reflow_parse_abi.zig    parser entry point (resets pools, dispatches);
#                               built as the ra8_reflow_parse Zig archive
#                               (RA8FW-1212), the C TU is gone
#   src/reflow_tokenize.zig     no-heap streaming HTML-subset tokenizer
#                               (RA8FW-1213 port; the C TU is gone)
#   src/reflow_layout.c         line-break + page-break engine
#   src/reflow_render.zig       glyph rasterise via stb_truetype (RA8FW-1222)
#
# Vendored dependencies (already at apps/shared_libs/third_party/):
#   stb_truetype.h     -- glyph rasteriser
#
# Like the other domain libs in this tree (ra8_fs, epub),
# consumers reach into inc/ + src/ directly. The host unit
# test build in tests/CMakeLists.txt already picks up libs that follow
# this convention and ships them through the ra8_core_hal OBJECT
# library; reflow is wired in next to epub there.
#
#

# =============================================================================
# v1 (ra8_reflow_parse) vs v2 (ra8_reflow_v2 / zig_layout)
# =============================================================================
#
# LiteHTML (third_party/litehtml) and reflow_v2.cpp are retired (RA8FW-1624).
# v1 (ra8_reflow_parse) stays the default for pinned HIL CRC demos, while
# v2 (ra8_reflow_v2) is backed by the freestanding Zig zig_layout engine
# (apps/shared_libs/zig_layout).
