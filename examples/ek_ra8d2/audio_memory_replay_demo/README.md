# audio_memory_replay_demo

fw_audio in-memory PCM replay.

Replays PCM from memory through the `fw_audio` source seam with no audio peripheral or DMA armed.

## Verification

The gate is the app-root `verify.zon`; pass banner on the console: `audio_memory_replay_demo: memory replay PASS`.

## Build

`just zig::arm` cross-builds every registered ARM image, including this one (`app.zon`, `src/main.zig`).
