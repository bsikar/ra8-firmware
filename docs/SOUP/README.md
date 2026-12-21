# SOUP (Software Of Unknown Provenance) Catalog

Per IEC 61508-3 Section 7.4.2.12 and DO-178C Section 12.1.4, every
third-party library shipped in this firmware must have a written
qualification basis.

## Active SOUP

Zero external C/C++ packages remain in `build.zig.zon` or
`apps/shared_libs/third_party/` linked into the RA8 firmware image.

Host build tool (`scope: excluded`, not linked into firmware):
**Arm Ethos-U Vela** -- [vela.md](vela.md) (pinned by `pyproject.toml` / `uv.lock`).

Co-processor firmware (`scope: excluded`, runs on ESP32-C6):
**Espressif esp-hosted-mcu** -- [esp-hosted.md](esp-hosted.md) (pinned in `coprocessor/esp32c6/pins.env`).

## Retired SOUP (`RA8FW-1621`, `RA8FW-1635`, `RA8FW-1639`, `RA8FW-1589`, `RA8FW-1591`)

All external C/C++ packages below have been retired from `build.zig.zon`,
`apps/shared_libs/third_party/`, and `port/` in favor of first-party
MIT-licensed Zig implementations under `libs/` and `apps/shared_libs/`:

| Retired Library | Replacement | Archived Doc |
| --- | --- | --- |
| ThreadX | `libs/fw_rtos` (`RA8FW-1621`) | Retired |
| litehtml | `apps/shared_libs/fw_reflow` (`RA8FW-1635`) | Retired |
| NetX Duo | `libs/ra8_tcpip` | [retired/netxduo.md](retired/netxduo.md) |
| USBX | `libs/ra8_usb_core` | [retired/usbx.md](retired/usbx.md) |
| LevelX | `libs/ra8_wear_level` | [retired/levelx.md](retired/levelx.md) |
| Mbed TLS & TF-PSA-Crypto | `libs/fw_tls` | [retired/mbedtls.md](retired/mbedtls.md), [retired/tf-psa-crypto.md](retired/tf-psa-crypto.md) |
| Apache NimBLE | `libs/ra8_ble_host` | [retired/nimble.md](retired/nimble.md) |
| esp-hosted host & protobuf-c | `libs/ra8_c6proto` | [retired/esp-hosted-host.md](retired/esp-hosted-host.md) |
| TFLite-micro, FlatBuffers, gemmlowp, ruy | `libs/fw_npu` | [retired/tflite-micro.md](retired/tflite-micro.md), [retired/flatbuffers.md](retired/flatbuffers.md), [retired/gemmlowp.md](retired/gemmlowp.md), [retired/ruy.md](retired/ruy.md) |
| libwebp | `apps/shared_libs/fw_webp` | [retired/libwebp.md](retired/libwebp.md) |
| miniz | `fw_deflate` | [retired/miniz.md](retired/miniz.md), [retired/miniz-evaluation.md](retired/miniz-evaluation.md) |
| XZ Embedded | `fw_xz` | [retired/xz_embedded.md](retired/xz_embedded.md), [retired/xz_embedded-evaluation.md](retired/xz_embedded-evaluation.md) |
| stb | `fw_imgdec`, `fw_ttf` | [retired/stb.md](retired/stb.md), [retired/stb-evaluation.md](retired/stb-evaluation.md) |
