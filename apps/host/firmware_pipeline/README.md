# Firmware Pipeline

`firmware_pipeline` is a pure-Zig host application that reads a bounded firmware image (at most 16 MiB) and prints its byte count, zero-byte count, erased-flash (`0xff`) count, FNV-1a 64-bit change-detection digest, XOR-8 checksum, and stage marker.

FNV-1a is not a cryptographic authenticity check. Usage, I/O, capacity, ABI, and output failures return status `2` and write a diagnostic to standard error.

```bash
zig build --build-file apps/host/firmware_pipeline/build.zig
zig build --build-file apps/host/firmware_pipeline/build.zig test
zig build --build-file apps/host/firmware_pipeline/build.zig run -- path/to/firmware.bin
```
