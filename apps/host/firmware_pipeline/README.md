# Firmware Pipeline

`firmware_pipeline` is a C23-and-Zig host application. `firmware_pipeline_zig_main` starts in Zig, calls the C-owned argument and bounded-file support, and executes the pure Zig public C23 ABI stage (`inc/firmware_pipeline.h`).

The command accepts exactly one non-empty firmware image of at most 16 MiB. Its output reports byte count, zero-byte count, erased-flash (`0xff`) count, FNV-1a 64-bit digest, XOR-8, and stage marker (`0x5a`). FNV-1a is not a cryptographic authenticity check.

```bash
zig build --build-file apps/host/firmware_pipeline/build.zig
zig build --build-file apps/host/firmware_pipeline/build.zig test
zig build --build-file apps/host/firmware_pipeline/build.zig run -- path/to/firmware.bin
```
