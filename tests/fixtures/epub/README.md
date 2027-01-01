# Real-world EPUB test fixtures

Drop real `.epub` files into `real/` for external reader integration testing.
Files placed under `real/` remain git-ignored (`real/*.epub`).

Note: The EPUB parser, reflow engine, and host `epub-probe` diagnostic tool
migrated out of `bsikar/ra8-firmware` into `bsikar/ra8-dap-ereader`. Run EPUB
fixture probes from that repository.
