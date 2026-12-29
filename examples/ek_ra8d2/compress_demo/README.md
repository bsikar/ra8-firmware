# compress_demo

Drives the `ra8_io` fabric with the opt-in DEFLATE compression layer
on a stock EK-RA8D2 with no external hardware: build an in-SRAM RAM block
device, bridge it to `fw_fs`, format and mount a FAT12 volume and register it in
the VFS, then compress a payload, write the compressed blob through the VFS,
read it back, inflate it, and require the result to be byte-identical to the
original. This mirrors the firmware's real compress-on-write /
decompress-on-read path -- bounded streaming DEFLATE payloads via `fw_compress` -- routed entirely
through the unified fabric.

**The compression is heap-free.** This firmware traps `_sbrk`, so the compressor
state is a caller-provided scratch buffer in SRAM rather than anything the
library allocates for itself.

## Compression is opt-in on purpose

`fw_compress` is deliberately **not** part of the `ra8_io` umbrella,
so plain `ra8_io` consumers such as `ra8_io_demo` do not pull in the
DEFLATE codec (`fw_deflate`). Apps that need compression opt in explicitly
in `app.zon`, as this one does.
