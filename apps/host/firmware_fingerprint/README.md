# Firmware Fingerprint

`firmware_fingerprint` is a standalone pure Zig host CLI that computes a deterministic byte count and FNV-1a 64-bit change-detection digest over a firmware image. FNV-1a is not a cryptographic authenticity check.

```bash
zig build --build-file apps/host/firmware_fingerprint/build.zig
zig build --build-file apps/host/firmware_fingerprint/build.zig test
zig build --build-file apps/host/firmware_fingerprint/build.zig run -- path/to/firmware.bin
```

Usage or I/O failures write a diagnostic to `stderr` and exit with status `2`.
