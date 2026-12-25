# ereader_ui chrome golden images

Pinned reference renders of the `ereader_ui` example's **chrome** (the Library
and Reading screens), used as a regression gate.

`ra8_emulator` boots the real cross-built `ereader_ui.elf` on the emulated
RA8D2 and renders the GLCDC framebuffer deterministically. Each golden is that
framebuffer for one screen, cropped to the panel region -- the emulator's debug
sidebar is removed so the golden depends only on firmware output -- and gzipped,
which flat 16-level grayscale chrome takes to very well.

| file              | screen  | how it is reached            |
|-------------------|---------|------------------------------|
| `library.ppm.gz`  | Library | initial screen               |
| `reading.ppm.gz`  | Reading | a synthetic click into the reader |

`scripts/emu/smoke.sh ereader_ui` cross-builds, renders and compares;
`zig build gen-tool && ./zig-out/bin/ra8_gen ereader-golden update --elf examples/ek_ra8d2/hw_validated/hil/ereader_ui/build/ereader_ui.elf --emulator "$(/bin/bash -p scripts/emu/resolve_emulator.sh)" --golden-dir tests/golden/ereader_chrome`
regenerates after an INTENTIONAL chrome change. The same
comparison runs in CI through `scripts/emu/smoke.sh`, and a failing check writes
the actual render out for inspection. The comparison logic lives in
`tools/ra8_gen/src/ereader_golden.zig`. Always review the new images in the diff before
committing a regeneration.
