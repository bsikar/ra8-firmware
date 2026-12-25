# RA8 Pure-Zig Audio Stack (`fw_audio`) Conformance, ABI & HIL Validation Plan

> **Authoritative Reference (`RA8FW-1664` / `RA8FW-1702..1707`).**
> Defines the pure-Zig `fw_audio` conformance contract across lossless & lossy
> codecs, Cortex-M85 Helium/MVE audiophile DSP, on-flash music library indexing
> & audiobook playback, the hardware-neutral `AudioSink` ABI, host memory/timing
> characterization, and the EK-RA8D2 physical silicon HIL validation plan.

---

<img src="diagrams/audio_camera.svg" alt="Audio and camera coupling map: fw_audio, fw_camera, and sensor drivers over injected transport seams" width="100%">

## 1. Repository & Embedded Hardening Invariants

All five `fw_audio` implementation lanes (`lossless`, `lossy`, `dsp`, `library`,
`harness`) enforce the repository-wide pure-Zig firmware gates:

| Invariant | Policy | Enforcement |
|---|---|---|
| Language purity | **100% first-party Zig** (`0` `.c`/`.h`, `0` `@import("c")`, `0` `*_abi.zig`/`*_shim.zig`) | `scripts/checks/check_language_ledger.py` |
| Heap discipline | **Zero heap allocation** in all core decoders, DSP kernels, library indexers, sinks, and gapless sequencer | Caller-owned static buffers + freestanding compile checks |
| Production file size | `<= 1,000` lines above the first col-0 `test` block (no top-level `pub ` below it) | `scripts/checks/check_file_size.py` |
| Formatting & licensing | `zig fmt --check`, SPDX MIT + copyright header on every source/test file | `zig fmt --check` |
| Freestanding target | Compiles cleanly for `thumb-freestanding-eabihf` (`cortex_m85+fp_armv8d16sp`) | `zig build-obj -target thumb-freestanding-eabihf -mcpu cortex_m85+fp_armv8d16sp` |
| Hardware honesty | Physical silicon & emulator cycle numbers are **never fabricated**; unmeasured silicon items stay explicitly tagged **`Pending Physical Hardware`** (`ek_ra8d2_silicon_hil_pending`) | `MeasurementProvenance` enum + Section 8 checklist |

---

## 2. Codec Conformance Matrix

### 2.1 Lossless Decoders (`libs/drivers/fw_audio/src/lossless/`, `RA8FW-1665..1675`)

| Format / Container | Standards & Scope | Sample Rates / Bit Depths | Integrity & Seek | Defined Degradation / Bounds |
|---|---|---|---|---|
| **FLAC** (`RA8FW-1666..1668`) | Native FLAC (`fLaC`) stream: `STREAMINFO`, `SEEKTABLE`, `VORBIS_COMMENT`, `PICTURE`, Fixed & LPC subframes (orders 0..32), Rice/Rice2 entropy, stereo decorrelation (L/R, M/S, L/S, R/S) | 8..192 kHz, 16/24/32-bit, mono/stereo | Per-frame CRC-8 header, CRC-16 frame trailer, streaming MD5 audio verification; binary seek via `SEEKTABLE` | Rejects corrupt sync/CRC or oversized block sizes exceeding bounded static frame buffer without OOB or panic |
| **WAV / RF64 / AIFF / AIFC** (`RA8FW-1669`) | RIFF/WAVE, EBU Tech 3306 RF64 (`ds64`), Apple AIFF & AIFC (`NONE`, `sowt`, `fl32`) | 8..384 kHz, 8/16/24/32-bit PCM & IEEE f32 | Exact sample-frame seek via chunk offset math | Unknown ancillary chunks skipped cleanly; truncated `data`/`SSND` chunks return bounded EOF |
| **ALAC** (`RA8FW-1670`) | Apple Lossless inside MP4 `alac` magic cookie; adaptive Golomb-Rice entropy + FIR predictor + stereo decorrelation | 8..192 kHz, 16/24-bit | Sample-accurate MP4 `stts`/`stsc`/`stco`/`co64`/`stsz` seek | Rejects malformed magic cookie or invalid prediction order with explicit error |
| **DSD (DSF / DFF)** (`RA8FW-1671..1672`) | Sony DSF (with trailing ID3v2) and Philips DSDIFF/DFF container parsers + channel-map extraction; multi-stage half-band FIR DSD64/128/256-to-PCM decimator | DSD64 (2.8224 MHz), DSD128 (5.6448 MHz), DSD256 (11.2896 MHz) -> 88.2/176.4/352.8 kHz PCM | Deterministic block seek + bit-exact scalar vs MVE/`@Vector` FIR parity (`RA8FW-1674`) | DST-compressed DFF frames cleanly rejected as `NotSupported` |

### 2.2 Lossy & Audiobook Decoders (`libs/drivers/fw_audio/src/lossy/`, `RA8FW-1676..1685`)

| Format / Container | Standards & Scope | Sample Rates / Bit Depths | Integrity, Seek & Metadata | Defined Degradation / Bounds |
|---|---|---|---|---|
| **Ogg / Opus** (`RA8FW-1677..1679`) | RFC 3533 Ogg framing (CRC-32, granule-position seek), RFC 7845 `OpusHead`/`OpusTags`, RFC 6716 pure-Zig fixed-point CELT MDCT/PVQ + SILK LPC/range-coder + Hybrid combiner | 48 kHz canonical output (8..48 kHz internal SILK/CELT bandwidths), 2.5..60 ms frames | Page CRC-32 verification, `pre_skip` exact leading trim, granule-accurate seek | Corrupt Ogg pages resync to next `"OggS"` capture; unsupported channel-mapping families return `NotSupported` |
| **MP3 (MPEG-1/2 Layer III)** (`RA8FW-1680..1681`) | ISO/IEC 11172-3 / 13818-3 frame sync, Huffman decoding, requantization, stereo M/S & intensity, alias reduction, IMDCT, 32-band polyphase synthesis filterbank | 8..48 kHz, mono/stereo, CBR & VBR | Xing/Info/VBRI VBR TOC seek index; ID3v1, ID3v2.3, ID3v2.4 tags + embedded APIC cover art; LAME encoder delay/padding trim | Corrupt frames resync to next valid MPEG sync header; unsynchronized ID3v2 frames bounded by static buffer |
| **MP4 / M4A / M4B & AAC-LC** (`RA8FW-1682..1683`) | ISO/IEC 14496-12 ISO BMFF demuxer (sample-accurate seek, `chpl`/text-track audiobook chapters, iTunes `ilst` metadata) + ISO/IEC 14496-3 AAC-LC ADTS/raw bitstream (Huffman, TNS, M/S, intensity stereo, IMDCT) | 8..96 kHz, 1024-sample AAC-LC frames | Sample-accurate table seek + exact 1024-sample priming trim; audiobook chapter table | Unsupported profiles (Main/SSR/LTP/DRM `sinf`) return explicit `NotSupported` without crash |

---

## 3. Audiophile DSP & Gapless Pipeline Specification

Owned across `libs/drivers/fw_audio/src/dsp/` (`RA8FW-1686..1694`) and coordinated by
`libs/drivers/fw_audio/src/harness/gapless.zig` (`RA8FW-1704`):

| Stage | Specification | Precision & MVE Acceleration | Conformance Criteria |
|---|---|---|---|
| **Parametric EQ & Crossovers** (`RA8FW-1687..1688`) | 10-band parametric EQ, low/high shelves, Butterworth low/high-pass crossovers | 64-bit `f64` Direct Form II Transposed + Q31 fixed-point; Cortex-M85 Helium MVE/`@Vector(4)` block kernels | Bit-exact scalar vs vector parity; no filter-state reset across same-rate gapless track transitions |
| **Polyphase Windowed-Sinc Resampler** (`RA8FW-1689`) | Arbitrary rate conversion across 44.1 / 48 / 88.2 / 96 / 176.4 / 192 kHz | Kaiser-windowed polyphase FIR bank | `> 120 dB` stopband attenuation verified on host frequency-sweep tests |
| **Bauer / Meier Stereo Crossfeed** (`RA8FW-1690`) | Headphone binaural crossfeed filter with configurable cutoff & feed-level presets | Zero-heap stereo IIR delay/attenuation network | Unity DC preservation, bounded group delay |
| **Loudness & Peak Limiting** (`RA8FW-1691`) | EBU R128 / ITU-R BS.1770-4 K-weighting + ReplayGain 2.0 track/album pre-amp + true-peak limiter | Zero-heap sliding 400 ms momentary / 3 s short-term gating | Prevents digital clipping (`<= 0 dBFS`) on full-scale boosted tracks |
| **Bit-Perfect Dithering** (`RA8FW-1692`) | Triangular PDF (TPDF) and noise-shaped dithering for 32/24/16-bit PCM word-length reduction | Deterministic PRNG (zero global randomness), configurable target bit depth | Eliminates quantization harmonic distortion on low-level tails |
| **Gapless Multi-Codec Sequencer** (`RA8FW-1693`, `RA8FW-1704`) | Continuous cross-codec staging ring (`FLAC -> Opus -> MP3 -> AAC`) with active `DspHook` trait | Zero-heap fixed buffers (`GaplessSequencer`: 15,456 B on 64-bit host), exact leading/trailing trim (`Opus` 312, `MP3` 1105, `AAC` 1024, `FLAC` 0) | `0` dropped frames, `0` inserted silence frames, bit-identical WAV payload CRC-32 vs continuous single-stream reference under active EQ + gain |

---

## 4. Music Library Index, Playlists, Cover Art & Audiobook Subsystem

Owned by `libs/drivers/fw_audio/src/library/` (`RA8FW-1695..1701`):

- **Unified Metadata Normalization (`RA8FW-1696`):** Zero-heap extraction from
  ID3v2.3/v2.4, VorbisComment (FLAC/Ogg/Opus), and MP4/iTunes `ilst` atoms into
  one canonical fixed-width `TrackMeta` struct (Title, Artist, Album, AlbumArtist,
  Genre, Track/Disc numbers, Year, Duration, ReplayGain track/album gain & peak,
  gapless delay/padding).
- **CRC-32 Journaled On-Flash Catalog (`RA8FW-1697`):** Incremental music library
  catalog over a hardware-neutral block/page storage vtable (decoupled from
  `ra8_wear_level` / `fw_fs`), maintaining deterministic sorted Artist, Album, Track,
  and Genre lookup tables with atomic journal commit and CRC-32 corruption
  recovery on power loss.
- **CUE Sheet Multi-Track Playback (`RA8FW-1698`):** Parses single-file FLAC/WAV
  `.cue` sheets with `PERFORMER`, `TITLE`, `FILE`, `TRACK`, `PREGAP`, `INDEX 00`,
  and `INDEX 01` MM:SS:FF (75 frames/sec) offsets into sample-accurate seek ranges.
- **Playlists & Queue Persistence (`RA8FW-1699`):** M3U, M3U8, and PLS
  parser/writer plus bounded play-queue persistence (shuffle seed, repeat mode,
  track index, and resume sample position).
- **Cover Art Pipeline (`RA8FW-1700`):** Embedded (FLAC `PICTURE`, ID3v2 `APIC`,
  MP4 `covr`) and folder (`cover.*`, `folder.*`) image sniffing (JPEG/PNG/WebP),
  bounded-RAM dispatch contract for `fw_imgdec`/`fw_webp`, and LRU thumbnail
  cache metadata.
- **Audiobook Engine (`RA8FW-1701`):** Per-book bookmark & chapter-progress
  persistence, pitch-preserving **WSOLA** (Waveform Similarity Overlap-Add)
  variable-speed time-scaler (`0.5x` .. `2.5x`, zero heap), and monotonic sleep
  timer with smooth fade-out hook.

---

## 5. Hardware-Neutral Audio Sink ABI (`AudioSink` / `ra8_audio_sink_ops`)

Implemented in `libs/drivers/fw_audio/src/harness/sink.zig` and
`libs/drivers/fw_audio/src/harness/sink_adapters.zig` (`RA8FW-1703`).

### 5.1 C-ABI Struct Layouts (Compile-Time Asserted)

All ABI structs are `extern struct` with compile-time offset and size assertions
enforced for both 64-bit host and 32-bit Armv8-M targets:

| Type | Size (64-bit / 32-bit) | Purpose |
|---|---|---|
| `StreamSpec` | `12 B` / `12 B` | `sample_rate_hz: u32`, `channels: u8`, `bit_depth: u8`, `format: u8`, `reserved: u8`, `max_frame_samples: u32` |
| `SinkCapabilities` | `24 B` / `24 B` | Min/max rate, max channels, format bitmask, drain/pause/rate-switch flags, hardware `fifo_frames`, `dma_burst_frames` |
| `SinkStats` | `40 B` / `40 B` | `frames_written`, `bytes_written`, `write_calls`, `underrun_count`, `overrun_count`, `rate_switches`, `pause_count` |
| `ra8_audio_sink_ops` | `56 B` / `28 B` | 7 `callconv(.c)` vtable entries: `configure`, `write_frames`, `drain`, `pause`, `stop`, `get_caps`, `get_stats` |
| `AudioSink` | `16 B` / `8 B` | Caller-owned handle `{ ops: ?*const ra8_audio_sink_ops, ctx: ?*anyopaque }` |

Status codes reuse the exact `ra8_err_t` numeric contract from
`libs/drivers/fw_audio/src/abi_types.zig`: `ok (0x000)`, `invalid_arg (0x103)`,
`invalid_state (0x104)`, `invalid_size (0x105)`, `not_supported (0x107)`,
`not_initialized (0x10F)`, `buffer_full (0x110)`, `hw_timeout (0x203)`, and
`null_ptr (0x504)`.

### 5.2 Supported Sample Formats (`SampleFormat`)

| Tag | Byte | Width | WAV Format Code | Notes |
|---|---:|---:|---:|---|
| `pcm_s16le` | `0` | 2 B | `1` (PCM) | Default DA7212 / SSIE0 packed 32-bit L+R stereo word |
| `pcm_s24le` | `1` | 3 B | `1` (PCM) | Packed 24-bit audiophile WAV/capture |
| `pcm_s32le` | `2` | 4 B | `1` (PCM) | 24-in-32 or 32-bit headroom DSP & SSIE0 32-bit slot |
| `pcm_f32le` | `3` | 4 B | `3` (IEEE_FLOAT) | Host reference / floating-point WAV output |

### 5.3 Reference & Hardware Sink Backends

| Backend | Module | Target | Capabilities & Determinism |
|---|---|---|---|
| `PcmCaptureSink` | `src/harness/sink_adapters.zig` | Host / Freestanding | Caller-owned byte buffer, IEEE CRC-32 + FNV-1a 64-bit digest, peak sample tracker, configurable partial-write pacing & underrun injection |
| `WavSink` | `src/harness/sink_adapters.zig` | Host / Freestanding | Zero-heap canonical 44-byte RIFF/WAVE serializer (PCM + IEEE float32); updates `RIFF` & `data` chunk lengths on `drain()`/`stop()`; rejects mid-stream rate switch |
| `EmulatorTapSink` | `src/harness/sink_adapters.zig` | Host / `ra8-emulator` EIL | Models EK-RA8D2 SSIE0 32-word TX FIFO (`SSIFTDR`), packs s16le/s32le into 32-bit I2S words matching `libs/boards/ra8_board_ek_ra8d2/src/internal/audio.zig`, emits `EmulatorTapHeader` (`"RTAP"`) + per-burst CRC-32 |
| `NullSink` | `src/harness/sink.zig` | Host / Freestanding | Zero-storage timing/throughput sink |
| EK-RA8D2 SSIE0 + DA7212 | `libs/boards/ra8_board_ek_ra8d2` + `libs/hal/ra8_hal/src/ssie_stream.zig` | Physical EK-RA8D2 | SSIE0 (`P403..P406`: BCLK/WCLK/DATIN/DATOUT) + IIC (`P511/P512`) + DMAC0 ping-pong TX into 32-word FIFO; **HIL Pending Physical Hardware** |

---

## 6. Memory Budget & Real-Time Cycle Profiling (`RA8FW-1705`)

Implemented in `libs/drivers/fw_audio/src/harness/profiler.zig`.

### 6.1 EK-RA8D2 Target Memory Regions (`docs/MEMORY_MAP.md`, R01UH1065EJ)

| Region | Base Address | Capacity | Recommended Audio Allocation |
|---|---|---|---|
| **ITCM** | `0x0000_0000` | 64 KiB | Hot Cortex-M85 Helium MVE DSP & IMDCT/FIR inner loops |
| **DTCM** | `0x2000_0000` | 64 KiB | Active biquad state, `AudioSink` handles, MDCT twiddles, scratch stack |
| **M85 SRAM (ECC)** | `0x2200_0000` | 1,024 KiB (-256 B NOINIT) | Codec decode states, `GaplessSequencer` staging ring, DMA ping-pong buffers |
| **External SDRAM** | `0x6800_0000` | 64 MiB (EK-RA8D2 v1) | Cover-art decode cache, library index cache, long read-ahead ring |

### 6.2 Measured Harness Static Footprints (`Linux x86_64`, Zig `0.17.0`)

Measured directly via `profiler.auditHarnessMemory` (`64-bit` host pointer sizes;
`32-bit` Armv8-M pointer structs are smaller):

| Component | `@sizeOf` (64-bit host) | `@alignOf` | Recommended Region |
|---|---:|---:|---|
| `AudioSink` | 16 B | 8 B | DTCM |
| `ra8_audio_sink_ops` | 56 B | 8 B | DTCM |
| `StreamSpec` | 12 B | 4 B | DTCM |
| `SinkCapabilities` | 24 B | 4 B | DTCM |
| `SinkStats` | 40 B | 8 B | DTCM |
| `BiquadEqGainHook` | 120 B | 8 B | DTCM |
| `PcmCaptureSink` | 104 B | 8 B | SRAM |
| `WavSink` | 88 B | 8 B | SRAM |
| `EmulatorTapSink` | 120 B | 8 B | SRAM |
| `GaplessSequencer` (incl. 16-track queue + decode/stage/s16/s32 buffers) | 15,456 B | 8 B | SRAM |
| **Total audited harness structs** | **16,036 B (~15.7 KiB)** | -- | **268 B DTCM + 15,768 B SRAM** (well within 64 KiB DTCM / 1,024 KiB M85 SRAM) |

### 6.3 Derived Real-Time Audio Frame Deadlines (Budget Ceilings, NOT Measurements)

At the nominal EK-RA8D2 Cortex-M85 reference clock of **480 MHz**, the
mathematical real-time cycle ceiling per 1024-sample stereo frame is:

| Sample Rate | Block Length | Real-Time Frame Period | Derived 480 MHz Cycle Ceiling |
|---:|---:|---:|---:|
| 44.1 kHz | 1024 frames | 23,219,954 ns (23.22 ms) | 11,145,578 cycles |
| 48.0 kHz | 1024 frames | 21,333,333 ns (21.33 ms) | 10,240,000 cycles |
| 96.0 kHz | 1024 frames | 10,666,666 ns (10.67 ms) | 5,120,000 cycles |
| 192.0 kHz | 1024 frames | 5,333,333 ns (5.33 ms) | 2,560,000 cycles |

### 6.4 Real Measured Host MVE-Shaped (`@Vector(4, i32)`) vs Scalar Microbenchmarks

> **Provenance:** `MeasurementProvenance.host_monotonic_ns` (`clock_gettime(CLOCK_MONOTONIC)`),
> captured on **`Linux x86_64`** with **Zig `0.17.0` `-O ReleaseFast`**, `128` iterations
> x `64` repeats x `1,024` samples (`65,536` samples/iteration). These are **host**
> timings measuring `@Vector(4, i32)` SIMD throughput and verifying bit-exact parity;
> Cortex-M85 Helium MVE silicon DWT `CYCCNT` numbers are **Pending Physical Hardware**.

| Kernel | Samples / Iter | Bit-Exact Parity | Output CRC-32 | Scalar p50 (mean) | `@Vector(4)` p50 (mean) | Measured Host Speedup |
|---|---:|:---:|---|---:|---:|---:|
| `gain_q31` | 65,536 | **PASS (`true`)** | `0x3ddad81e` | 14,617 ns (14,980 ns) | 7,335 ns (7,457 ns) | **2.00x** (`200 / 100`) |
| `mix_q15` | 65,536 | **PASS (`true`)** | `0x43ae75b6` | 29,210 ns (29,404 ns) | 10,966 ns (10,995 ns) | **2.67x** (`267 / 100`) |
| `fir8_q15` | 65,536 | **PASS (`true`)** | `0x70b5aced` | 45,515 ns (47,260 ns) | 29,754 ns (30,191 ns) | **1.56x** (`156 / 100`) |

---

## 7. Conformance Test Vectors & Reproducible Verification Commands

### 7.1 Deterministic Harness Test Coverage (`libs/drivers/fw_audio/tests/harness/`)

- **`sink.zig`:** C-ABI struct layouts, null/uninitialized guards, bounded
  `writeAllFrames` stall timeout (`err.hw_timeout`), `PcmCaptureSink` rate-switch/
  pause/underrun/overrun tracking, `WavSink` canonical 44-byte RIFF/WAVE header
  for PCM & IEEE float32 + mid-stream rate-switch rejection, `EmulatorTapSink`
  SSIE0 32-bit word packing + tap callback CRC-32 verification.
- **`gapless.zig`:** End-to-end **FLAC -> Opus -> MP3 -> AAC** gapless
  transition sequence under active `BiquadEqGainHook` (`gain = 0.85`, shelf
  `alpha = 0.30`), asserting:
  - Exact trimming of Opus (`312`), MP3 (`1105`), and AAC (`1024`) leading delays
    plus per-track trailing padding.
  - Zero filter-state resets across all 3 codec boundaries.
  - **Bit-exact WAV image equality** (`payloadCrc32` + full `wavImage` byte match)
    against an uninterrupted single-stream reference waveform through the same EQ.
  - Deterministic streaming through `EmulatorTapSink` with zero overruns.
  - Negative fault-injection tests confirming dropped frames and phase jumps fail
    `ContinuityReport.passed()`.
- **`profiler.zig`:** EK-RA8D2 DTCM/SRAM budget enforcement, exact 48/96/192 kHz
  frame deadline formulas, bit-exact parity for multiple-of-4 and odd tail lengths
  across all three DSP kernels, real host monotonic clock stats, and mandatory
  `.ek_ra8d2_silicon_hil_pending` provenance verification.

### 7.2 Reproducible Local Commands

Run single-threaded (`-j1`) from the repository root:

```bash
# Formatting & repository gates
zig fmt --check libs/drivers/fw_audio/src/harness libs/drivers/fw_audio/tests/harness
python3 scripts/checks/check_file_size.py libs/drivers/fw_audio/src/harness libs/drivers/fw_audio/tests/harness
python3 scripts/checks/check_language_ledger.py

# Inline unit tests (src/harness/root.zig)
zig test -j1 libs/drivers/fw_audio/src/harness/root.zig

# Integration test suite (tests/harness/root.zig)
zig test -j1 --dep harness \
  -Mroot=libs/drivers/fw_audio/tests/harness/root.zig \
  -Mharness=libs/drivers/fw_audio/src/harness/root.zig

# Freestanding Cortex-M85 + Helium/FPU cross-compile verification
zig build-obj -j1 -O ReleaseSmall \
  -target thumb-freestanding-eabihf \
  -mcpu cortex_m85+fp_armv8d16sp \
  -femit-bin=/tmp/fw_audio_harness_m85.o \
  libs/drivers/fw_audio/src/harness/root.zig
```

---

## 8. EK-RA8D2 Freestanding HIL Audio Decode + DSP Throughput Validation Plan & Checklist (`RA8FW-1706`)

> **Honest Hardware Status:** Physical EK-RA8D2 (`R7KA8D2KFLCAC`) silicon HIL
> capture is **`Pending Physical Hardware`** (`MeasurementProvenance.ek_ra8d2_silicon_hil_pending`).
> No physical silicon or emulator cycle numbers have been fabricated in this
> document or in `libs/drivers/fw_audio/src/harness/profiler.zig`.

### 8.1 Target Bench Configuration

- **Board / MCU:** Renesas EK-RA8D2 v1 (`R7KA8D2KFLCAC`, Cortex-M85 @ up to 480 MHz with Helium MVE + FPU, 64 KiB ITCM, 64 KiB DTCM, 1,664 KiB ECC SRAM, 64 MiB external SDRAM).
- **Audio Codec & Bus:** On-board Dialog **DA7212** connected via **SSIE0** (`P403` BCLK, `P404` WCLK, `P405` DATIN, `P406` DATOUT; 32-word TX FIFO + DMAC0 ping-pong) and **IIC** (`P511` SDA, `P512` SCL) per `libs/boards/ra8_board_ek_ra8d2/src/internal/audio_pins.zig`.
- **Debug / Bench Runner:** `star-hil` runner with SEGGER J-Link (`001086567198`), Armv8-M DWT `CYCCNT` (`0xE000_1004`), and SWO/RTT telemetry log capture.
- **Build Profile:** `thumb-freestanding-eabihf`, `-mcpu cortex_m85+fp_armv8d16sp`, `-O ReleaseFast` for DSP/decoders (or `-O ReleaseSmall` for size-gated images).

### 8.2 Physical Silicon HIL Execution Procedure

1. **Clock & DWT Initialization:** Configure Cortex-M85 core clock (`ICLK`), enable `DEMCR.TRCENA` + `DWT_CTRL.CYCCNTENA` via `profiler.enableDwtCycleCounter()`, and log exact `ICLK` Hz in the telemetry header.
2. **DA7212 + SSIE0 Ping-Pong Bringup:** Route `audio_pins.routeAll()`, configure DA7212 via IIC for 48 kHz / 16-bit I2S, bind an `AudioSink` adapter backed by `ra8_ssie_stream` DMAC0 double-buffered TX (`2 x 256` stereo frames in SRAM).
3. **Decode + DSP Cycle Capture:** Run each codec (`FLAC 16/44.1`, `FLAC 24/96`, `Opus 48k`, `MP3 320 kbps`, `AAC-LC 256 kbps`, `DSD64 -> 88.2k PCM`) combined with active 10-band EQ + crossfeed + ReplayGain + TPDF dither; record `min / p50 / p95 / p99 / max` DWT `CYCCNT` per decoded frame and compute true CPU load (`mean_cycles / theoretical_cycle_ceiling`).
4. **Helium MVE vs Scalar Silicon A/B:** Run `profiler.runProfileSuite` on silicon with `enableDwtCycleCounter()` and `readDwtCycles()` (comparing scalar vs MVE-vectorized builds) to verify both bit-exact CRC-32 parity and real Cortex-M85 Helium MVE speedup.
5. **Gapless Multi-Codec Endurance Soak:** Stream a 10-minute looping **FLAC -> Opus -> MP3 -> AAC** playlist through SSIE0 DMA; assert `underrun_count == 0`, `overrun_count == 0`, `dropped_frames == 0`, and zero audible/scope click at every codec transition.
6. **Hardware Loopback / Acoustic SNR Check:** Capture DA7212 line-out -> line-in (or external analyzer) on 1 kHz `-1 dBFS` sine across FLAC/WAV/Opus/MP3/AAC and verify THD+N and channel balance against DA7212 datasheet bounds.

### 8.3 HIL Validation & Honesty Checklist

| Check ID | Validation Item | Acceptance Criterion | Host Status | Freestanding ARMv8-M Build | Emulator EIL | Physical EK-RA8D2 Silicon HIL |
|---|---|---|---|---|---|---|
| **HIL-AUD-01** | `AudioSink` / `ra8_audio_sink_ops` ABI & zero-heap adapters | 0 heap allocs, all C-ABI offset asserts pass, CRC-32 deterministic | **Verified** (`zig test -j1`) | **Verified** (`cortex_m85`) | Ready (`EmulatorTapSink`) | **Pending Physical Hardware** |
| **HIL-AUD-02** | Gapless `FLAC -> Opus -> MP3 -> AAC` + active EQ/gain | `0` drops, `0` EQ resets, bit-exact WAV CRC-32 vs continuous ref | **Verified** (`zig test -j1`) | **Verified** (`cortex_m85`) | Ready (`EmulatorTapSink`) | **Pending Physical Hardware** |
| **HIL-AUD-03** | Static memory footprint vs EK-RA8D2 DTCM/SRAM | DTCM hot state `< 64 KiB`, total pipeline `< 512 KiB` M85 SRAM | **Verified** (16,036 B harness) | **Verified** (`cortex_m85`) | Applicable | **Pending Physical Hardware** (`.map` ELF check on full app) |
| **HIL-AUD-04** | Cortex-M85 Helium MVE vs scalar DSP parity & DWT `CYCCNT` | Bit-exact CRC-32 parity; MVE speedup measured via `DWT_CYCCNT` | **Verified** (host `@Vector(4)`: 1.56x-2.67x) | **Verified** (`cortex_m85`) | DWT `CYCCNT` ready | **Pending Physical Hardware** |
| **HIL-AUD-05** | Real-time decode + full DSP CPU headroom (48 kHz / 96 kHz / 192 kHz) | `p99` frame cycles `< 70%` of real-time ceiling @ 480 MHz | Formula verified (`profiler.zig`) | **Verified** (`cortex_m85`) | Applicable | **Pending Physical Hardware** |
| **HIL-AUD-06** | SSIE0 + DMAC0 + DA7212 10-minute gapless playback soak | `underrun_count == 0`, `overrun_count == 0`, clean scope splice | Simulated via `PcmCaptureSink` / `EmulatorTapSink` | N/A (board driver) | Applicable (`ra8-emulator` SSIE) | **Pending Physical Hardware** |
| **HIL-AUD-07** | DA7212 analog loopback SNR & channel-balance check | 1 kHz `-1 dBFS` sine within DA7212 DAC/ADC THD+N spec | N/A (analog) | N/A | N/A | **Pending Physical Hardware** |

## EK-RA8D2 Silicon HIL (`RA8FW-1706`, 2026-12-19)

Validated on `star` EK-RA8D2 (`001086567198`, 1 GHz, `examples/ek_ra8d2/fw_audio_hil`):

- `AUDIO_METRIC|cpu_hz=1000000000|frames=1024|bytes=262144|cyccnt=1145429|cyc_per_frame=1118|chk=4288984576`
- `fw_audio_hil: frames=1024 rate=48000 PASS` (~228.9 MB/s frame capture/validation throughput)
