# fw_os_audio

Standalone pure-Zig Cortex-M33 (`cpu1`) always-running audiophile Audio Daemon,
versioned zero-allocation `fw_rpc` wire protocol, real `fw_audio` DSP pipeline
backend, hardware-sink adapter, lock-free mini-player snapshot channel, and
`fw_os` `AudioClient` library.

## Architecture

`fw_os_audio` keeps music and audiobook playback uninterrupted on `cpu1` while
`cpu0` (`fw_os`) switches apps, suspends foreground views, or refreshes the
E-Ink display:

- `src/protocol.zig`: Versioned (`protocol_version = 1`) canonical `fw_rpc`
  command/event payloads (`play`, `pause`, `stop`, `seek`, `next`, `prev`,
  `set_queue`, `set_volume_db`, `set_output_route`, `set_amp_mode`, `set_eq`,
  `set_crossfeed`, `set_loudness_norm`, `set_playback_modes`, `get_state`,
  `save_bookmark`, `restore_bookmark`, `state_event`, `fault_event`).
- `src/queue.zig`: Fixed-capacity zero-heap playback queue with CUE sheet track
  spans, deterministic Fisher-Yates shuffle, gapless pre-roll lookahead, and a
  CRC-32 protected audiobook bookmark store with spoken-word smart rewind.
- `src/routing.zig`: Break-before-make mute-before-switch relay and headphone
  amplifier rail controller enforcing:
  - DAC mute settle before amplifier rail power-down or relay switching.
  - Strict desktop high-voltage (`+/-12V` / `+/-8.5V`) lockout on 3.5 mm SE,
    Bluetooth, and USB-DAC outputs.
  - Automatic muted foldback to portable rails on USB-C PD loss or thermal trip
    and immediate hardware shutdown on critical thermal or DC-offset/OCP faults.
- `src/dsp_pipeline.zig`: Zero-heap `AudioPipeline` backed by real `fw_audio`
  DSP kernels (`GaplessPipeline` delay/padding trim ring, 10-band ISO
  `ParametricEq10F64`, Bauer/Meier `CrossfeedF64`, EBU R128/ReplayGain
  `ReplayGainPreamp` with peak ceiling limiter, clickless `SoftMuteRamp`, and
  `StereoDither` 16/24/32-bit quantization).
- `src/hw_adapter.zig`: Pure-Zig `HardwareSinkAdapter` bridging
  `RouteController` + `DspAudioPipeline` soft-mute to `fw_drv_audio` DAC
  (`Es9039q2m`) and relay (`AmpRelays`) drivers via zero-overhead traits.
- `src/snapshot.zig`: Lock-free single-writer (`cpu1`) / multi-reader (`cpu0`)
  SeqLock `SharedSnapshot` carrying `AudioStatus` (field-aligned with
  `fw_os.AudioService.AudioStatus`) and `TelemetrySnapshot`.
- `src/daemon.zig`: `AudioDaemon` state machine tying `fw_rpc.Server`,
  `AudioPipeline`, `PlaybackQueue`, `BookmarkStore`, `RouteController`, and
  `SharedSnapshot` together in a deterministic `tick`.
- `src/client.zig`: Ergonomic `AudioClient` for `cpu0` with a comptime
  `bindAudioBackend(fw_os.AudioBackend)` adapter for one-line `fw_os` wiring.

## Quick Usage

```zig
const audio = @import("fw_os_audio");

// cpu0: bind AudioClient straight into fw_os.AudioService
var client = audio.AudioClient.init(rpc_wire, &rx_buf, &tx_buf, &shared_snapshot);
try client.greet();
os.services.audio.attachBackend(client.bindAudioBackend(fw_os.AudioBackend));
```

## Verification

```sh
zig fmt --check src tests build.zig build.zig.zon
zig build test
zig build check-m33
```
