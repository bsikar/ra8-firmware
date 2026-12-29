# fw_fonts

Curated font assets for the rendering stack: **Literata Regular**,
**RA8UISans** (regular and bold), and their redistribution notices. See
[`libs/README.md`](../../README.md) and
[`THIRD_PARTY_LICENSES.md`](../../../THIRD_PARTY_LICENSES.md) for licensing and
SBOM provenance.

- Outlines are rasterized at runtime by the pure-Zig `libs/codecs/fw_ttf/` engine
  (no offline bitmap conversion step required for `.ttf` assets).
- Display atlases (38, 68, and 120 px) are generated and drift-checked by
  `scripts/gen/display_atlases.py --check`.
