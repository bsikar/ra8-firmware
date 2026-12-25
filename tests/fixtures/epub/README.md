# Real-world EPUB test fixtures + probe

Drop real `.epub` files into `real/` and probe them against the `epub`
pipeline (parse / spine / TOC / cover / chapter-inflate) on the host. This is
how real-world EPUB compatibility gaps get caught -- the synthetic baked
fixtures under `tests/` only exercise what someone already thought to write.

## Copyright

`real/*.epub` is **git-ignored** -- the books are copyrighted and used for
local testing only; they are never committed or published. Copy your own EPUBs
in. If a redistributable fixture is ever needed in the repo, use a public-domain
EPUB (Project Gutenberg, say), not a copyrighted book.

## Probe

`run_probe.sh` builds and runs `zig build epub-probe` on the host against a
book you name, opening the `.epub` through `fw_epub` and printing what the
pipeline extracts.

Probing real sideloaded books is what surfaced the pipeline's static-buffer
ceilings: on device there is no heap, so every EPUB the reader can open is
bounded by fixed arenas -- the ZIP/DEFLATE pool (`epub_miniz_alloc`) and the
shared OPF/NCX scratch in `apps/shared_libs/fw_epub/`. A book that exceeds either fails
`no_mem`, and the failure surfaces as a missing TOC or a book that will not
open at all rather than as anything that names a buffer. When a real book
fails here, check those two sizes first.
