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
| NetX Duo | `libs/ra8_tcpip` | [netxduo.md](netxduo.md) |
| USBX | `libs/ra8_usb_core` | [usbx.md](usbx.md) |
| LevelX | `libs/ra8_levelx` | [levelx.md](levelx.md) |
| Mbed TLS & TF-PSA-Crypto | `libs/fw_tls` | [mbedtls.md](mbedtls.md), [tf-psa-crypto.md](tf-psa-crypto.md) |
| Apache NimBLE | `libs/ra8_ble_host` | [nimble.md](nimble.md) |
| esp-hosted host & protobuf-c | `libs/ra8_c6proto` | [esp-hosted-host.md](esp-hosted-host.md) |
| TFLite-micro, FlatBuffers, gemmlowp, ruy | `libs/fw_npu` | [tflite-micro.md](tflite-micro.md), [flatbuffers.md](flatbuffers.md), [gemmlowp.md](gemmlowp.md), [ruy.md](ruy.md) |
| libwebp | `apps/shared_libs/fw_webp` | [libwebp.md](libwebp.md) |
| miniz | `fw_deflate` | [miniz.md](miniz.md), [miniz-evaluation.md](miniz-evaluation.md) |
| XZ Embedded | `fw_xz` | [xz_embedded.md](xz_embedded.md), [xz_embedded-evaluation.md](xz_embedded-evaluation.md) |
| stb | `fw_imgdec`, `fw_ttf` | [stb.md](stb.md), [stb-evaluation.md](stb-evaluation.md) |
