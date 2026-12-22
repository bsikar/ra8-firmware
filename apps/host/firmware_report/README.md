# Firmware Report

`firmware_report` is a pure-Zig host application that accepts exactly one firmware image of at most 16 MiB and prints byte count, zero-byte count, erased-flash (`0xff`) count, and an FNV-1a 64-bit change-detection digest.

FNV-1a is not a cryptographic authenticity check. Usage, I/O, capacity, ABI, teardown, and output failures return status `2` and write a diagnostic to standard error.

```bash
zig build --build-file apps/host/firmware_report/build.zig
zig build --build-file apps/host/firmware_report/build.zig test
zig build --build-file apps/host/firmware_report/build.zig run -- path/to/firmware.bin
```
