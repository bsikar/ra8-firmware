<!--
Copyright (c) 2026 Brighton Sikarskie
SPDX-License-Identifier: MIT
-->

# cbz2jof

A pure-Zig host CLI that converts a CBZ archive into the repository's JOF
page-atlas format, one worker invocation per image entry. The `cbz2jof` CLI
(`src/cbz2jof.zig`, `src/cbz2jof_main.zig`) owns archive policy; the
`jof-worker` binary (`src/jof_worker.zig`, `src/main.zig`) owns pixels, running
the firmware's own `jof_produce()` pipeline so a page converted here is
byte-identical to one the RA8 would produce from the same source bytes.

```text
cbz2jof [--worker PATH] input.cbz output-directory
```

The worker resolves from `--worker`, then `CBZ2JOF_WORKER`, then an
executable `jof-worker` beside the CLI. Explicit and environment paths must
contain a separator, so neither can smuggle in a `PATH` lookup.

## What `--worker` is (and when you need it)

The CLI never touches pixels itself. For each image it shells out to the
separate `jof-worker` binary, which drives the firmware's own `jof_produce()`
pipeline under the codebase's image-decoder bounds. One adversarial image may
fail a worker process without crashing the archive converter or losing earlier
pages.

## Building and running

```text
zig build --prefix build                      # builds cbz2jof and jof-worker in build/bin/
zig build test                                # runs worker and cbz2jof unit + integration tests
zig build run -- book.cbz out-dir
```

Installed beside one another in `zig-out/bin/`, `cbz2jof` resolves the sibling
`jof-worker` automatically. You can also override the worker explicitly:

```text
cbz2jof --worker /abs/path/jof-worker book.cbz out-dir
CBZ2JOF_WORKER=/abs/path/jof-worker cbz2jof book.cbz out-dir
```

## Layout

- `src/cbz2jof.zig` -- reusable conversion library: argument grammar, worker
  resolution, entry selection, limits, atomic page publication.
- `src/cbz2jof_main.zig` -- CLI process entry; resolves sibling worker and
  translates exit status (`0` ok, `1` conversion failure, `2` usage error).
- `src/jof_worker.zig`, `src/main.zig` -- the `jof-worker` executable; reads one
  JPEG/PNG/WebP file and writes one JOF atlas using `jof_produce()`.
- `tests/cbz2jof_test.zig`, `tests/worker_test.zig` -- unit and real-worker
  integration suites.

## Behavior

Only regular `.jpg`, `.jpeg`, `.png`, and `.webp` entries convert, matched
case-insensitively and ordered by byte-wise filename, then ZIP index.
Each successful page publishes atomically as `page-0001.jof`,
`page-0002.jof`, and so on through a temporary file plus rename; a failed
page leaves no trace but earlier pages survive it. Reruns replace only the
pages they convert; stale higher-numbered pages are kept, never deleted.

Named limits, refused rather than truncated: 256 MiB input CBZ, 65,536 ZIP
entries, 1,024-byte entry names, 65,536 selected images, 256 MiB per
extracted image, 256-pixel worker tile height.
