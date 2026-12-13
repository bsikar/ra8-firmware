# Firmware Report

`firmware_report` is a mixed C23-and-Zig host application with a Zig-owned `main`. C owns the deterministic command-line policy (`src/firmware_report_cli.c`); Zig owns process startup, bounded file I/O, diagnostics, presentation, and the fixed-capacity C23 ABI provider (`inc/firmware_report.h`).

The command accepts exactly one firmware image of at most 16 MiB and prints byte count, zero-byte count, erased-flash (`0xff`) count, and an FNV-1a 64-bit change-detection digest. FNV-1a is not a cryptographic authenticity check. Usage, I/O, capacity, ABI, teardown, and output failures return status `2` and write a diagnostic to standard error.

```bash
zig build --build-file apps/host/firmware_report/build.zig
zig build --build-file apps/host/firmware_report/build.zig test
zig build --build-file apps/host/firmware_report/build.zig run -- path/to/firmware.bin
```
