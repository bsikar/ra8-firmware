# fw_os_audio

Standalone pure-Zig Cortex-M33 (`cpu1`) always-running audiophile Audio Daemon,
versioned zero-allocation `fw_rpc` wire protocol, real `fw_audio` DSP pipeline
backend, WAV/DSD/DoP & FLAC/MP3/AAC/Opus streaming decoders, ID3v2/FLAC/CUE
metadata parsers, TLV320ADC5120 WAV recorder, dual-oscillator clock bank
switcher, DC-offset/underrun watchdog, offline EBU R128 / ReplayGain 2.0
scanner, unified `AudioSessionEngine`, hardware-sink adapter, lock-free
mini-player snapshot channel, and `fw_os` `AudioClient` library.

## Architecture

`fw_os_audio` keeps music, audiobook playback, and microphone capture running
on `cpu1` while `cpu0` (`fw_os`) switches apps, suspends foreground views, or
refreshes the E-Ink display:

- `src/protocol.zig`: Versioned (`protocol_version = 1`) canonical `fw_rpc`
  command/event payloads (`play`, `pause`, `stop`, `seek`, `next`, `prev`,
  `set_queue`, `set_volume_db`, `set_output_route`, `set_amp_mode`, `set_eq`,
  `set_crossfeed`, `set_loudness_norm`, `set_playback_modes`, `get_state`,
  `save_bookmark`, `restore_bookmark`, `state_event`, `fault_event`).
- `src/queue.zig`: Fixed-capacity zero-heap playback queue with CUE sheet track
  spans, deterministic Fisher-Yates shuffle, gapless pre-roll lookahead, and a
  CRC-32 protected audiobook bookmark store with spoken-word smart rewind.
- `src/routing.zig`: Break-before-make mute-before-switch relay and headphone
  amplifier rail controller enforcing DAC mute settle, strict desktop
  high-voltage (`+/-12V` / `+/-8.5V`) lockout on 3.5 mm SE / BT / USB-DAC,
  USB-C PD & thermal automatic muted foldback, and critical fault shutdown.
- `src/dsp_pipeline.zig`: Zero-heap `AudioPipeline` backed by real `fw_audio`
  DSP kernels (`GaplessPipeline` trim ring, 10-band ISO `ParametricEq10F64`,
  Bauer/Meier `CrossfeedF64`, EBU R128 `ReplayGainPreamp` + `-1.0 dBFS` limiter,
  clickless `SoftMuteRamp`, and `StereoDither` 16/24/32-bit quantization).
- `src/decoder.zig`: Zero-heap streaming `AudioDecoder` trait, RIFF/WAVE PCM
  decoder (16/24/32-bit int + 32-bit IEEE float, sample-accurate seek), DSF and
  DFF DSD64..512 header parser + DoP v1.1 (`0x05`/`0xFA`) framer, and
  compressed-codec gapless metadata hooks feeding `DspAudioPipeline`.
- `src/codec_bridge.zig`: Zero-heap adapters (`FlacBridge`, `Mp3Bridge`,
  `AacBridge`, `OpusBridge`) wiring real `fw_audio` lossless/lossy decoders
  directly into `AudioDecoder` and `DspAudioPipeline`.
- `src/clock_bank.zig`: Dual-oscillator `45.1584 MHz` vs `49.152 MHz`
  (`XU_CLK_SEL`) clock-family switcher enforcing mandatory soft-mute settle
  before oscillator/divider changes and PLL lock timeout protection.
- `src/dc_watchdog.zig`: Real-time stereo DC-offset and rail-stuck fault
  detector plus DMA underrun recovery supervisor firing emergency relay mute
  on `RouteController`.
- `src/loudness_scan.zig`: Zero-heap EBU R128 / ReplayGain 2.0 offline track
  and album scanner (ITU-R BS.1770-4 K-weighting, -70/-10 LU gating, 4x true
  peak ceiling, and peak-safe ReplayGain offset).
- `src/session_engine.zig`: Unified `AudioSessionEngine` composing decoder,
  DSP pipeline, clock-bank switcher, DC/underrun watchdog, hardware sink,
  BBM router, and `AudioDaemon` into one deterministic `step()` loop.
- `src/metadata.zig`: Zero-alloc ID3v2.3/2.4, FLAC `STREAMINFO` /
  `VORBIS_COMMENT` / `PICTURE` zero-copy offset locator, and single-file CUE
  sheet parser with UTF-8-safe bounded strings.
- `src/recorder.zig`: Lock-free `TLV320ADC5120` SPSC capture ring buffer,
  real-time peak/RMS/clip metering, and streaming RIFF/WAVE writer with safe
  header patching on stop.
- `src/hw_adapter.zig`: Pure-Zig `HardwareSinkAdapter` bridging
  `RouteController` + `DspAudioPipeline` soft-mute to `fw_drv_audio` DAC
  (`Es9039q2m`) and relay (`AmpRelays`) drivers.
- `src/snapshot.zig`: Lock-free single-writer (`cpu1`) / multi-reader (`cpu0`)
  SeqLock `SharedSnapshot` carrying `AudioStatus` (aligned with `fw_os`) and
  `TelemetrySnapshot`.
- `src/daemon.zig` & `src/client.zig`: `AudioDaemon` RPC/tick state machine and
  ergonomic `AudioClient` with comptime `bindAudioBackend(fw_os.AudioBackend)`.

## Verification

```sh
zig fmt --check src tests build.zig build.zig.zon
zig build test
zig build check-m33
```
