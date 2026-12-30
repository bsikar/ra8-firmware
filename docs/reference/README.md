# Reference Material

Proprietary vendor PDFs (Renesas and Espressif) are **not committed** to this
repository because their vendor copyright notices prohibit redistribution or
reproduction without prior written consent.

To work offline or regenerate `docs/pinouts/` and `docs/reference/CHAPTER_MAP.md`,
download the official vendor documents from the links below, place them in
`docs/reference/` with the exact filenames listed, and verify their SHA-256
checksums (all `docs/reference/*.pdf` files are gitignored).

## Vendor Documents & SHA-256 Checksums

| Local Filename | Vendor Doc # / Revision | SHA-256 | Official Download / Product Page |
|---|---|---|---|
| `ra8d2-datasheet.pdf` | Renesas `R01DS0493EJ0130` (Rev. 1.30, Feb 2026) | `b4a44998f81633a811feb0fa6da6b917f4a9546d0ca1cac2bc7cd3c76fb1a498` | <https://www.renesas.com/en/products/ra8d2> |
| `ra8d2-hardware-user-manual.pdf` | Renesas `R01UH1065EJ0130` (Rev. 1.30, Feb 2026) | `83f5264bc67f6457f7bf9172bbeee5e703c7a2260506ad1d156536ff63785d11` | <https://www.renesas.com/en/products/ra8d2> |
| `ra8d2-technical-brief.pdf` | Renesas `R01TB0104EJ0100` (Rev. 1.00, Jan 2026) | `f7302678cefa1b2142837e83ab0a8090326f546bc6ec19cdfa8218e70d887e58` | <https://www.renesas.com/en/products/ra8d2> |
| `ra8d2-high-temperature-operation.pdf` | Renesas `R01AN8060EJ0100` (Rev. 1.00, Oct 2025) | `de776d9c7c85b17988d3782c1d0bcd5f584db50d34de8127e90a2b77d454b638` | <https://www.renesas.com/en/products/ra8d2> |
| `ek-ra8d2-v1-users-manual.pdf` | Renesas EK-RA8D2 v1 User's Manual (Rev. 1.01, Oct 2025) | `728b7adb07e8bd04ea77e88edc0561908e9a89e21edc3b551519ed5ea4c4579e` | <https://www.renesas.com/en/design-resources/boards-kits/ek-ra8d2> |
| `ra8p1-datasheet.pdf` | Renesas `R01DS0439EJ0130` (Rev. 1.30, Feb 2026) | `2b40dfb896a82301cf7d76ec0d98dcb802423a7f8c879fb31a0c38a509c6d058` | <https://www.renesas.com/en/products/ra8p1> |
| `esp32-c6-datasheet.pdf` | Espressif ESP32-C6 Series Datasheet (Version 1.5) | `372a5b42b2900c83ef4309149c8835e9ae2d1be19244995bf2fb83af4dc5edf1` | <https://www.espressif.com/sites/default/files/documentation/esp32-c6_datasheet_en.pdf> |
| `esp32-c6-trm.pdf` | Espressif ESP32-C6 Technical Reference Manual (Version 1.2) | `e08d5b61ebcfa2a78f9735e3f721817cb1dc2df9cf05096d2f0399eaba9f1734` | <https://www.espressif.com/sites/default/files/documentation/esp32-c6_technical_reference_manual_en.pdf> |

### Document Purposes

- `ra8d2-datasheet.pdf`: Electrical specifications, pin lists, and peripheral summary.
- `ra8d2-hardware-user-manual.pdf`: **Primary register reference.** Cite chapter, section, and page numbers when writing HAL code.
- `ra8d2-technical-brief.pdf`: Handbook and high-level block diagram overview for RA8D2.
- `ra8d2-high-temperature-operation.pdf`: Application note for high-temperature operating conditions.
- `ek-ra8d2-v1-users-manual.pdf`: EK-RA8D2 evaluation kit schematics, pin headers, and jumper configuration.
- `ra8p1-datasheet.pdf`: RA8P1 group (RA8D2 + Ethos-U55 NPU) datasheet used to generate the RA8P1 half of `docs/pinouts/`. The RA8P1 Hardware User's Manual (`R01UH1064EJ0130`) is also available from the RA8P1 product page.
- `esp32-c6-datasheet.pdf` & `esp32-c6-trm.pdf`: ESP32-C6 wireless co-processor datasheet and register reference.

Per-package ball maps for every orderable RA8D2 and RA8P1 part number are
parsed out of the two datasheets above into [`docs/pinouts/`](../pinouts/)
by `ra8_gen pinouts` (`tools/ra8_gen/src/pinouts.zig`), and the chapter index
for `ra8d2-hardware-user-manual.pdf` is generated into
[`CHAPTER_MAP.md`](CHAPTER_MAP.md) by `ra8_gen chapter-map`. When the
proprietary PDFs are not present locally, `--check` verifies the committed
outputs exist and skips PDF re-extraction.

## External Resources

- **FSP source** (for reference only, do not copy code):
  https://github.com/renesas/fsp
- **FSP BSP documentation**:
  https://renesas.github.io/fsp/group___b_s_p___m_c_u.html
- **FSP product page**:
  https://www.renesas.com/en/software-tool/ra-flexible-software-package-fsp
- **RA8D2 product page**:
  https://www.renesas.com/en/products/ra8d2
- **RA8P1 product page**:
  https://www.renesas.com/en/products/ra8p1
- **EK-RA8D2 kit page**:
  https://www.renesas.com/en/design-resources/boards-kits/ek-ra8d2
- **Espressif ESP32-C6 technical documents**:
  https://www.espressif.com/en/products/socs/esp32-c6/resources
- **Keil CMSIS DFP for RA**:
  https://www.keil.arm.com/packs/ra_dfp-renesas/versions/
