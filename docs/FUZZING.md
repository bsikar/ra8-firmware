# Fuzzing

This repository uses **100% pure-Zig native fuzzing** powered by Zig 0.17.0's
in-process coverage-guided fuzzer (`std.testing.fuzz` / `zig build host-tests --fuzz`).
Zero `.c`, `.h`, `.c.in`, or `.h.in` files remain anywhere in the repository, and
neither `clang` nor `libFuzzer` is required.

All standalone fuzz harnesses live in `tests/fuzz/tests/` and are registered in
`tests/zig_host/fuzz_tests.zig` (`fuzz_specs`). Curated, minimized seed corpora
live under `tests/fuzz/corpus/<target>/` and are embedded at comptime through
`tests/fuzz/corpus_seeds.zig`.

## Architecture & Single Source of Truth

- **Registry:** `tests/zig_host/fuzz_tests.zig` (`fuzz_specs`) is the single
  source of truth for all 29 registered fuzz targets under `tests/fuzz/tests/`.
- **Drift checks:** `scripts/checks/run_fuzz.sh --list` cross-checks:
  1. Every `fuzz_specs` entry points to an existing `tests/fuzz/tests/fuzz_*.zig` file.
  2. Every `tests/fuzz/tests/fuzz_*.zig` file on disk is registered in `fuzz_specs`.
  3. Every seed file under `tests/fuzz/corpus/` is referenced by `tests/fuzz/corpus_seeds.zig`
     or `tests/zig_host/fuzz_tests.zig` so no regression input silently escapes CI replay.
- **Dual execution mode:** Every harness exposes both:
  1. A deterministic corpus + seeded-PRNG mutation `test "..."` block (runs in
     `zig build host-tests -Dsuite=fuzz` and `scripts/checks/run_fuzz.sh --replay`).
  2. A native `std.testing.fuzz({}, one, .{ .corpus = &seeds })` block (runs
     under `zig build host-tests -Dsuite=fuzz --fuzz[=limit]`).
- **App-local fuzz targets:** Additional app-local Zig fuzz suites wired under
  `-Dsuite=fuzz` live in `libs/codecs/fw_unarch/tests/` (`fuzz_unarch_{gzip,tar,xz}`);
  e-reader fuzzers (`fuzz_epub`, `fuzz_jof`, `fuzz_jof_produce`, `fuzz_reflow_xml`) moved to `bsikar/ra8-dap-ereader`.

## Registered Targets (`tests/fuzz/tests/`)

### Pure-Zig Native Library Parser Suites (`RA8FW-1711`..`RA8FW-1716`)

| Target | Ticket | Module | Parser / State-Machine Surface |
| --- | --- | --- | --- |
| `fuzz_fw_tls` | `RA8FW-1711` | `fw_tls` | TLS 1.3 record framing & AEAD open, ClientHello/ServerHello/EncryptedExtensions/Certificate/CertificateVerify/Finished/KeyUpdate, ASN.1 DER recursive TLV, X.509 DER/PEM, DNS/IP matching |
| `fuzz_ra8_tcpip` | `RA8FW-1712` | `ra8_tcpip` | Ethernet, ARP, IPv4, ICMP, UDP, TCP wire/state machine, DHCP, DNS name & response decoding, live `Stack.onRxFrame` ingress (including HTTP/1.1-shaped TCP segments; dedicated `ra8_tcpip.http` parser harness follows `RA8FW-1731`) |
| `fuzz_ra8_usb_core` | `RA8FW-1713` | `ra8_usb_core` | Chapter 9 SETUP decoding, all USB descriptor parsers & `DescIter`, `DeviceStack` control routing, MSC BOT CBW/CSW + SCSI on RamDisk, CDC-ACM line coding/bulk, HID control/reports, DFU download/manifest on MemoryFlash |
| `fuzz_ra8_ble_host` | `RA8FW-1714` | `ra8_ble_host` | HCI H4 event/ACL decode & reassembly, L2CAP frames & signaling PDUs, ATT PDUs, GATT Server dispatch, SMP PDU & LESC session state machine, `Host.onH4Rx` |
| `fuzz_fw_deflate` | `RA8FW-1715` | `fw_deflate` | Raw RFC 1951 inflate, RFC 1950 zlib, RFC 1952 gzip, streaming ZIP central directory & entry extraction |
| `fuzz_fw_xz` | `RA8FW-1715` | `fw_xz` | XZ stream / LZMA2 decoding under bounded dictionary & iteration caps, VLI varints, ARM/Thumb BCJ filters |
| `fuzz_fw_webp_core` | `RA8FW-1715` | `fw_webp` (`core`) | RIFF/WEBP container probe & VP8/VP8L/VP8X/ALPH decode with strict `ScratchArena` cursor rewind assertion |
| `fuzz_fw_imgdec_codec` | `RA8FW-1715` | `fw_imgdec` (`codec`) | PNG, JPEG, BMP, and GIF sniff/probe/decode with bounded `ScratchArena` and cursor rewind assertion |
| `fuzz_fw_ttf` | `RA8FW-1715` | `fw_ttf` | SFNT/TTC directory bounds, table parsing, cmap/kern lookups, bounded-scratch glyph rasterization (includes committed `fuzz_ra8_stbtt` crash fixtures) |
| `fuzz_fw_reflow` | `RA8FW-1715` | `fw_reflow` | CSS inline declarations/color/font-size, SVG viewBox/paint/path parsing, HTML entity lookup |
| `fuzz_fw_epub` | `RA8FW-1715` | `fw_epub` | XML `container.xml`, OPF, NCX, NAV parsers and full `epub_open` over untrusted in-memory ZIP/EPUB media |
| `fuzz_ra8_wear_level` | `RA8FW-1716` | `ra8_wear_level` | NOR block header & slot metadata, NAND spare/OOB & anchor pages, `BadBlockTable` deserialization, `SoftwareEcc` verify/correct, `NorStore` open recovery |
| `fuzz_fw_fs` | `RA8FW-1716` | `fw_fs` | FAT12/FAT16/FAT32/exFAT + GPT mount, file open/read over fuzz-backed block device |
| `fuzz_ra8_c6proto` | `RA8FW-1716` | `ra8_c6proto` | ESP-Hosted SPI frame classification, `SerialTlv`, `PrivInit`, protobuf3 `wire.Decoder`, `decodeRpc`, `decodeRpcSpiFrame`, `Transport.processRxFrame` |
| `fuzz_fw_npu` | `RA8FW-1716` | `fw_npu` | FlatBuffer `Reader`, `.tflite` `Model.parse` subgraph/tensor/operator/quantization walk, Vela `COP1` unwrap, Ethos-U55 command-stream validation, `OfflineAlloc`, `NPUB` |

### HAL / Peripheral / Facade Suites (`fuzz_ra8_*`)

The 14 existing pure-Zig facade/peripheral fuzz suites remain registered and
active in `fuzz_specs`: `fuzz_ra8_jpeg_sw`, `fuzz_ra8_jpeg_sw_block`,
`fuzz_ra8_modem_at`, `fuzz_ra8_usb_pal`, `fuzz_ra8_tls`, `fuzz_ra8_canfd`,
`fuzz_ra8_etha`, `fuzz_ra8_fs_fat`, `fuzz_ra8_stb_image`, `fuzz_ra8_stbtt`,
`fuzz_ra8_rar`, `fuzz_ra8_webp`, `fuzz_ra8_decomp_limits`, and
`fuzz_ra8_c6link_rpc`.

## Running

### Deterministic CI Corpus Replay (Recommended for PR Gates)

```bash
# Verify registry & corpus integrity with zero drift:
bash scripts/checks/run_fuzz.sh --list

# Replay all curated seed corpora + deterministic mutation rounds:
bash scripts/checks/run_fuzz.sh --replay

# Replay a single target (e.g. fw_tls or fw_npu):
bash scripts/checks/run_fuzz.sh --replay fuzz_fw_tls

# Direct Zig invocation inside tests/:
zig build host-tests -Dsuite=fuzz -Dfilter=fuzz_fw_tls -j1
```

### Coverage-Guided Native Zig Fuzzing (`--fuzz`)

```bash
# Bounded iteration cap via Zig's native fuzzer:
FUZZ_LIMIT=10K bash scripts/checks/run_fuzz.sh fuzz_fw_tls 60

# Time-bounded continuous native fuzzing (monotonic clock verified):
bash scripts/checks/run_fuzz.sh fuzz_ra8_tcpip 120

# Sweep every registered target:
FUZZ_LIMIT=10K bash scripts/checks/run_fuzz.sh --all 60

# Direct Zig invocation:
zig build host-tests -Dsuite=fuzz -Dfilter=fuzz_fw_npu --fuzz=10K -j1
```

### Monotonic Clock Budget Selftest

```bash
bash scripts/checks/run_fuzz.sh --selftest
```

`run_fuzz.sh` measures elapsed execution time on `CLOCK_MONOTONIC` rather than
relying on wall-clock timestamps, rejecting starved or clock-stepped runs.

## Seed Corpora (`tests/fuzz/corpus/`)

Curated, minimized seeds for each native target live under
`tests/fuzz/corpus/<target>/` and are compiled directly into `fuzz_corpus` via
`tests/fuzz/corpus_seeds.zig` using `@embedFile`. This ensures:

- Deterministic CI replay requires zero external generators or network access.
- Every seed is framed automatically for `std.testing.Smith.slice` via
  `fuzz_common.frameAll(...)` during `--fuzz` sessions.
- `fuzz_corpus_integrity` verifies at test time that every curated seed group
  is populated and non-empty.

## Adding a New Harness or Filing a Crash

### Adding a New Harness

1. Add `tests/fuzz/tests/fuzz_<name>.zig` using `fuzz_common.nextInput`
   and `fuzz_common.frameAll` with column-0 `test` blocks at the bottom of the file.
2. Add minimized seed files under `tests/fuzz/corpus/fuzz_<name>/` and export
   them from `tests/fuzz/corpus_seeds.zig`.
3. Register the target in `fuzz_specs` inside `tests/zig_host/fuzz_tests.zig`.
4. Confirm `bash scripts/checks/run_fuzz.sh --list` passes with zero drift and
   `bash scripts/checks/run_fuzz.sh --replay fuzz_<name>` passes cleanly.

### Filing a Crash

When `--fuzz` or a regression run uncovers a panic or safety failure:

1. Minimize the crashing input and save it under
   `tests/fuzz/corpus/<target>/crash-<short-id>.bin`.
2. Add the file to `tests/fuzz/corpus_seeds.zig` (or the target's embedded
   corpus) so `zig build host-tests -Dsuite=fuzz` reproduces the failure deterministically.
3. Fix the underlying parser and confirm `bash scripts/checks/run_fuzz.sh --replay`
   passes green.
4. Keep the minimized reproducer checked into `tests/fuzz/corpus/<target>/`
   permanently as a regression seed.
