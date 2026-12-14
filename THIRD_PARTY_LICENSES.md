# Third-Party License Inventory

This file is the aggregated attribution artifact for every third-party code
and data component referenced by the `ra8-firmware` tree. It accompanies the
CycloneDX 1.5 SBOM at [`docs/sbom/ra8-firmware.cdx.json`](docs/sbom/ra8-firmware.cdx.json)
and the qualification catalog under [`docs/SOUP/`](docs/SOUP/).

All previously vendored C/C++ middleware, RTOS, layout, and codec packages
(`threadx`, `litehtml`, `miniz`, `xz_embedded`, `stb`, `libwebp`,
`tflite-micro`, `flatbuffers`, `gemmlowp`, `ruy`, `mbedtls`, `tf_psa_crypto`,
`levelx`, `netxduo`, `usbx`, `nimble`, `esp_hosted`, `protobuf_c`) have been
retired in favor of first-party MIT-licensed Zig libraries under `libs/` and
`apps/shared_libs/` (`RA8FW-1621`, `RA8FW-1635`, `RA8FW-1639`, `RA8FW-1589`,
`RA8FW-1591`).

---

## Scope

- **Covered here:** Bundled open font assets under `libs/ra8_fonts/`,
  co-processor firmware (`esp-hosted-mcu`), and pinned host build tools
  (`ethos-u-vela`, `uv`). Zero external C/C++ packages remain in
  `build.zig.zon` or `apps/shared_libs/third_party/`.
- **First-party (MIT):** All code under `libs/`, `apps/`, `examples/`,
  `port/`, `tools/`, `tests/`, and `scripts/` is first-party MIT software
  covered by [`LICENSE.txt`](LICENSE.txt).

---

## License verdict

The active tree is permissive-only (**MIT**, **Apache-2.0**, **OFL-1.1**,
**Bitstream-Vera**).

---

## Active Inventory

| Component | Version | License (SPDX) | In-tree / Pin | Upstream |
|---|---|---|---|---|
| Literata (**bundled font**) | 3.103 | OFL-1.1 | `libs/ra8_fonts/Literata-Regular.ttf` | <https://github.com/googlefonts/literata> |
| DejaVu Sans (**bundled font**) | 2.37 | Bitstream-Vera | `libs/ra8_fonts/RA8UISans/*.ttf` | <https://github.com/dejavu-fonts/dejavu-fonts> |
| esp-hosted-mcu (`scope: excluded`) | 2.12.11 (`949bb30`) | Apache-2.0 | `coprocessor/esp32c6/pins.env` | <https://github.com/espressif/esp-hosted-mcu> |
| Arm Ethos-U Vela (`scope: excluded`) | 5.1.0 | Apache-2.0 | `pyproject.toml` / `uv.lock` | <https://gitlab.arm.com/artificial-intelligence/ethos-u/ethos-u-vela> |

---

## Attribution

- **Literata** -- SIL OFL 1.1. "Copyright 2017 The Literata Project Authors."
  Text: [`libs/ra8_fonts/Literata-OFL.txt`](libs/ra8_fonts/Literata-OFL.txt).
- **DejaVu Sans (`RA8UISans`)** -- Bitstream Vera. "Copyright (c) 2003 by Bitstream, Inc."
  Text: [`libs/ra8_fonts/DejaVu-LICENSE.txt`](libs/ra8_fonts/DejaVu-LICENSE.txt).
- **Espressif `esp-hosted-mcu`** -- Apache-2.0. Companion ESP32-C6 co-processor firmware
  (not linked into the RA8 image). Recipe in `coprocessor/esp32c6/`; qualification in
  [`docs/SOUP/esp-hosted.md`](docs/SOUP/esp-hosted.md).
- **Arm Ethos-U Vela** -- Apache-2.0. Host-side offline model compiler (`pyproject.toml` / `uv.lock`).
  Qualification in [`docs/SOUP/vela.md`](docs/SOUP/vela.md).
- **uv 0.12.5** -- `Apache-2.0 OR MIT`. Host environment tool (`scripts/dev/uv_release.json`).

---

## Regenerating and verifying

Regenerate [`docs/sbom/ra8-firmware.cdx.json`](docs/sbom/ra8-firmware.cdx.json)
via `./tools/ra8_gen/zig-out/bin/ra8_gen sbom` (after `zig build gen-tool`) and
verify freshness via `ra8_gen sbom --check`.
