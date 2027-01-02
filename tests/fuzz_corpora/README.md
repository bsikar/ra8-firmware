# Fuzz Seed Corpora (`RA8FW-1938`)

Minimal, deterministic, copyright-free binary seed corpora for Tier-2 CoW fuzz
regression suites (`test-fuzz-regress`) and nightly `zig build fuzz` targets
(RFC 0002 Rev 2 Section 3.3).

All seeds are synthetically generated
with zero PII, zero RFC1918 lab addresses (RFC 5737 `TEST-NET-1` `192.0.2.x`
only), and zero copyrighted assets.

## Corpus Map

| Corpus Directory | Target Libraries / Parsers | Smoke-Test Harness / Suite | Seeds | Coverage |
|---|---|---|---:|---|
| `epub/` | `fw_epub`, `fw_unarch`, `fw_xml` | `zig build test` (`fw_epub`, `fw_unarch`, `fw_xml`) + `test-fuzz-regress` | 5 | Valid minimal EPUB 3, RTL stored, path traversal, deep XHTML, truncated EOCD |
| `fat_exfat/` | `fw_fs` (`ra8_fs_fat_mount`, `ra8_fs_exfat_fmt`, `ra8_fs_dir_walk`) | `zig build test` (`fw_fs`) + `test-fuzz-regress` | 6 | Valid FAT16 image, FAT32 BPB, checksummed exFAT VBR, zero BPS, cluster loop, bad exFAT checksum |
| `webp_jpeg_png_ttf/` | `fw_webp`, `fw_jpeg`, `fw_imgdec`, `fw_ttf` | `zig build test-codecs` + `test-fuzz-regress` | 10 | Valid 2x2 RGB/gray PNG, 1x1 VP8L WebP, 1x1 baseline JPEG, minimal sfnt TTF + overflow/truncated/zero-upem edges |
| `at/` | `fw_modem_at` | `zig build test` (`fw_modem_at`) + `test-fuzz-regress` | 6 | Valid AT/URC/`+IPD` framing + `+CME ERROR`, >1 KiB no-CRLF line, embedded NUL / bare LF |
| `tcpip_tls_ble/` | `ra8_tcpip`, `fw_tls`, `ra8_ble_host` | `zig build test` (`ra8_tcpip`, `fw_tls`, `ra8_ble_host`) + `test-fuzz-regress` | 12 | ARP, DNS + compression loop, HTTP chunked + TE/CL smuggling, WS masked + non-minimal len, TLS 1.3 ClientHello + dup SNI, BLE HCI/ATT/L2CAP PSM=0/SMP |
| `rmod/` | `fw_rtos` (`module_loader`), `fw_app` (`mod_preamble`, `appimg`, `package_v3`) | `zig build test` (`fw_rtos`, `fw_app`) + `test-fuzz-regress` | 8 | Valid 48-byte `RMOD` + `.fwapp` v3 + legacy v2 refusal, bad magic, OOB entry, future `abi_major`, truncated images |

Total corpus size is kept well below the `512 KiB` repository budget.
