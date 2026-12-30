# Third-Party License Inventory

This file is the aggregated attribution artifact for every third-party code
and data component referenced by the `ra8-firmware` tree. It accompanies the
CycloneDX 1.5 SBOM at [`docs/sbom/ra8-firmware.cdx.json`](docs/sbom/ra8-firmware.cdx.json)
and the component qualification notes under [`docs/third_party/`](docs/third_party/).

---

## Scope

- **Covered here:** Bundled open font assets under `libs/os/fw_fonts/` and
  `tests/fixtures/ahem.ttf`, ESP32-C6 co-processor firmware (`esp-hosted-mcu`),
  and pinned host build tools (`ethos-u-vela`, `uv`).
- **First-party (MIT):** All firmware, application, tool, test, and script
  code under `libs/`, `apps/`, `examples/`, `tools/`, `tests/`, and
  `scripts/` is first-party MIT software covered by [`LICENSE.txt`](LICENSE.txt).
  Zig wrapper files that `@embedFile` third-party font data carry dual SPDX
  identifiers (`MIT AND OFL-1.1` or `MIT AND CC0-1.0`).

---

## License verdict

The active tree is permissive-only (**MIT**, **Apache-2.0**, **OFL-1.1**,
**Bitstream-Vera**, **CC0-1.0**).

---

## Active Inventory

| Component | Version | License (SPDX) | In-tree / Pin | Upstream |
|---|---|---|---|---|
| Literata (**bundled font**) | 3.103 | OFL-1.1 | `libs/os/fw_fonts/Literata-Regular.ttf`, `libs/os/fw_fonts/literata_latin1.ttf`, `libs/os/fw_fonts/literata_latin1.zig` (`MIT AND OFL-1.1`), `libs/os/fw_gfx/src/internal/font_literata.zig` (`MIT AND OFL-1.1`) | <https://github.com/googlefonts/literata> |
| DejaVu Sans (**bundled font**) | 2.37 | Bitstream-Vera | `libs/os/fw_fonts/RA8UISans/*.ttf` | <https://github.com/dejavu-fonts/dejavu-fonts> |
| W3C Ahem (**test fixture font**) | WPT | CC0-1.0 | `tests/fixtures/ahem.ttf`, `tests/fixtures/ahem_fixture.zig` (`MIT AND CC0-1.0`) | <https://github.com/web-platform-tests/wpt/tree/master/fonts/Ahem> |
| esp-hosted-mcu (`scope: excluded`) | 2.12.11 (`949bb30`) | Apache-2.0 | `coprocessor/esp32c6/pins.env` | <https://github.com/espressif/esp-hosted-mcu> |
| Arm Ethos-U Vela (`scope: excluded`) | 5.1.0 | Apache-2.0 | `pyproject.toml` / `uv.lock` | <https://gitlab.arm.com/artificial-intelligence/ethos-u/ethos-u-vela> |
| uv (host tool) | 0.12.5 | Apache-2.0 OR MIT | `scripts/dev/uv_release.json` | <https://github.com/astral-sh/uv> |

---

## Attribution

- **Literata** -- SIL OFL 1.1. "Copyright 2017 The Literata Project Authors."
  Applies to `Literata-Regular.ttf`, `literata_latin1.ttf`, the embedded data in
  `libs/os/fw_fonts/literata_latin1.zig`, and the derived glyph atlas in
  `libs/os/fw_gfx/src/internal/literata_atlas.bin` (`font_literata.zig`).
  Text: [`libs/os/fw_fonts/Literata-OFL.txt`](libs/os/fw_fonts/Literata-OFL.txt).
- **DejaVu Sans (`RA8UISans`)** -- Bitstream Vera / Arev / DejaVu license.
  "Copyright (c) 2003 by Bitstream, Inc. All Rights Reserved."
  "Glyphs imported from Arev fonts are Copyright (c) 2006 by Tavmjong Bah. All Rights Reserved."
  "DejaVu changes are in public domain."
  Text: [`libs/os/fw_fonts/DejaVu-LICENSE.txt`](libs/os/fw_fonts/DejaVu-LICENSE.txt).
- **W3C Ahem (`tests/fixtures/ahem.ttf`)** -- CC0 1.0 Universal (Public Domain Dedication).
  W3C CSS Test Suite font used strictly in host-side layout/font unit tests (`scope: excluded`).
- **Espressif `esp-hosted-mcu`** -- Apache-2.0. Companion ESP32-C6 co-processor firmware
  (not linked into the RA8 image). Recipe in `coprocessor/esp32c6/`; notes in
  [`docs/third_party/esp-hosted.md`](docs/third_party/esp-hosted.md).
- **Arm Ethos-U Vela** -- Apache-2.0. Host-side offline model compiler (`pyproject.toml` / `uv.lock`).
  Notes in [`docs/third_party/vela.md`](docs/third_party/vela.md).
- **uv 0.12.5** -- `Apache-2.0 OR MIT`. Host environment tool (`scripts/dev/uv_release.json`).

---

## Excluded Proprietary Vendor Documents

Proprietary Renesas (RA8D2/RA8P1/EK-RA8D2) and Espressif (ESP32-C6) reference
PDFs are **not** distributed in this repository due to vendor non-reproduction
terms. Official download links, document numbers, and SHA-256 verification
checksums are recorded in [`docs/reference/README.md`](docs/reference/README.md).

---

## Regenerating and verifying

Regenerate [`docs/sbom/ra8-firmware.cdx.json`](docs/sbom/ra8-firmware.cdx.json)
via `./tools/ra8_gen/zig-out/bin/ra8_gen sbom` (after `zig build gen-tool`) and
verify freshness via `ra8_gen sbom --check`.
