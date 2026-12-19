# `tools/translate_eval`

License-clean multilingual (`ja`, `zh`, `ko` -> `en`) evaluation set and host
benchmarking harness for `libs/fw_translate`.

## Evaluation Set Provenance & Licensing

`tools/translate_eval/corpus/eval_corpus.json` contains **12 author-original
synthetic comic/webtoon pages** (4 per language, 24 labeled speech bubbles)
authored under `MIT` specifically for this repository. Zero third-party or
academic-only manga dataset images or annotations are included.

## What It Measures

1. **Detection (`Det P`, `Det R`, `Det F1`)**:
   Greedy 1-to-1 bounding-box matching at `IoU >= 0.50`, executing
   `fw_translate_det_post_f32` (`float`) vs `fw_translate_det_post_i8`
   (`host_i8`, including furigana suppression).
2. **OCR (`OCR CER`)**:
   Codepoint-level Levenshtein Character Error Rate (`edits / ref_codepoints`)
   over UTF-8 scalar values, executing `fw_translate_ctc_decode_f32` vs
   `fw_translate_ctc_decode_i8` on `TCHR` charsets.
3. **Translation (`NMT chrF`)**:
   Character n-gram F-score (`chrF6`, `n = 1..6`, `beta = 2.0`, reported in
   percent `0..100`) comparing pre-quant float32 scoring (`float`) vs quantized
   `TMNT` `fw_translate_marian_greedy_decode` + `fw_translate_tok_decode`
   (`host_i8`) and reporting total weight bytes read.

## Running From One Command

```sh
zig build --build-file tools/translate_eval/build.zig run
```

Additional CLI flags:

- `--json` -- emit machine-readable JSON metrics
- `--corpus <path>` -- evaluate an external corpus JSON matching schema 1
- `--emu-bin <bin>` + `--emu-elf <elf>` -- build a `TPAK.BIN` SD pack, boot
  `translate_eval_e2e.elf` on `ra8_emulator`, and score the live target output
- `--emu-log <path>` -- extract `EMU_TRACE_BEGIN..EMU_TRACE_END` JSON from a
  saved `ra8_emulator` UART capture and score `emulator` metrics
- `--emu-results <path>` -- score pre-extracted emulator trace JSON alongside
  `float` and `host_i8`
- `--emit-tpak <path>` -- write the deterministic `TPAK` v1 bundle for a corpus

Host test suite:

```sh
zig build --build-file tools/translate_eval/build.zig test --summary all
```

## Baseline Results (Synthetic Evaluation Set)

| Lang | Mode | Pages | Bubbles | Det P | Det R | Det F1 | OCR CER | NMT chrF | Furigana Dropped | Weight Bytes |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| `ja` | `float` | 4 | 8 | 1.000 | 1.000 | 1.000 | 0.0000 | 100.00 | 2 | 0 |
| `zh` | `float` | 4 | 8 | 1.000 | 1.000 | 1.000 | 0.0000 | 100.00 | 0 | 0 |
| `ko` | `float` | 4 | 8 | 1.000 | 1.000 | 1.000 | 0.0000 | 100.00 | 0 | 0 |
| `overall` | `float` | 12 | 24 | 1.000 | 1.000 | 1.000 | 0.0000 | 100.00 | 2 | 0 |
| `ja` | `host_i8` | 4 | 8 | 1.000 | 0.875 | 0.933 | 0.0263 | 96.94 | 2 | 139496 |
| `zh` | `host_i8` | 4 | 8 | 1.000 | 0.875 | 0.933 | 0.0278 | 95.05 | 0 | 147772 |
| `ko` | `host_i8` | 4 | 8 | 1.000 | 0.875 | 0.933 | 0.0185 | 93.97 | 0 | 206680 |
| `overall` | `host_i8` | 12 | 24 | 1.000 | 0.875 | 0.933 | 0.0234 | 95.31 | 2 | 493948 |
| `ja` | `emulator` | 4 | 8 | 1.000 | 0.875 | 0.933 | 0.0263 | 96.94 | 2 | 139496 |
| `zh` | `emulator` | 4 | 8 | 1.000 | 0.875 | 0.933 | 0.0278 | 95.05 | 0 | 147772 |
| `ko` | `emulator` | 4 | 8 | 1.000 | 0.875 | 0.933 | 0.0185 | 93.97 | 0 | 206680 |
| `overall` | `emulator` | 12 | 24 | 1.000 | 0.875 | 0.933 | 0.0234 | 95.31 | 2 | 493948 |

Note: standalone `translate_eval` runs (without `--emu-bin`, `--emu-log`, or
`--emu-results`) report `Emulator: n/a` with `has_emulator=false`; passing
`--emu-bin <ra8_emulator> --emu-elf <translate_eval_e2e.elf>` executes the full
Cortex-M85 quantized pipeline over `TPAK` and matches `host_i8` metrics
identically.

## Live `ra8_emulator` + BLEU-4 Verification (2026-12-19)

- Added corpus/sentence **BLEU-4** (`metrics.BleuAccum` / `computeBleu4`, Papineni et al. 2002 with add-1 smoothing for higher-order n-grams and brevity penalty).
- Verified end-to-end target execution via `zig build arm -Dapp=translate_eval_e2e` + `translate_eval --emu-bin ra8_emulator --emu-elf zig-out/arm/translate_eval_e2e.elf`: `emulator` matches `host_i8` identically (`Det F1 0.933`, `OCR CER 0.0234`, `NMT chrF 95.31`, `weight_bytes 493948`).
- Physical `star` HX6538 probe (`/dev/ttyACM6`, 921600 baud): confirmed live Himax WE2 bootloader (`1st BL Modem Build DATE=Nov 30 2023, 0x0002000b`) running pre-flashed `HX6538_PARITY_START` (`cpuid=0x411fd221`). Left unmodified because no vetted WE2 image signer/restore package is present in-repo (`RA8FW-1663` remains blocked pending WE2 image packaging/restore tooling).
