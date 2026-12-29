# Binary Format Specifications -- Overview

This section specifies every **first-party binary format** this firmware
produces or consumes. It exists because the code alone is a poor teacher: you
can read a parser and learn *what* the bytes are without ever learning *why*
they are arranged that way, and the "why" is where all the device constraints
live.

Each specification is written for a **competent engineer who is new to that
particular format**. Every page follows the same progression, so you can stop
at whatever depth you need:

| Section | What it answers | Stop here if... |
|---------|-----------------|-----------------|
| 1. Synopsis | What is it, what problem does it solve? | you just need to hold a conversation about it |
| 2. Design rationale | Why this and not an off-the-shelf format? | you are reviewing a design decision |
| 3. Wire format | Exact bytes: offsets, widths, ranges | you are writing a parser |
| 4. Algorithms | How producing and consuming actually work | you are changing the producer or reader |
| 5. Memory behaviour | What is resident, what streams, what it costs | you are budgeting SRAM |
| 6. Worked example | Real bytes from a real file, annotated | you are debugging a specific file |
| 7. Failure modes | What a malformed or hostile file can do | you are threat-modelling |
| 8. Versioning | How revisions are detected and rejected | you are adding a field |

---

## The inventory

Confirmed by sweeping the tree for four-byte magic constants. The table
separates **content formats** (a file or blob that carries data across a
trust or time boundary, and therefore earns a full specification) from
**internal markers** (a tag that identifies an in-memory or build-time
artifact, and only earns an entry here).

### Content formats -- full specifications

| Magic | Format | Home | Producer | Specification |
|-------|--------|------|----------|---------------|
| `NPU1` | `.npub` Ethos-U55 model container | `libs/core/fw_npu`, `libs/hal/ra8_hal` | `tools/vela/src/vela_gen.py` | [`NPU1.md`](NPU1.md) |
| `ROT1` | Root-of-trust signed-image trailer | `libs/security/ra8_dfu` | `tools/ra8_dfu_tool` (`rot-sign`) | [`ROT1.md`](ROT1.md) |
| `NSR1` | Non-Secure image RoT header | `libs/security/ra8_tz_secure_boot` | `examples/ek_ra8d2/secure_boot_ns_hil/scripts/sign_and_merge.py`, `libs/boards/ra8_board_ek_ra8d2/ld/ns_image.ld.in` | [`NSR1.md`](NSR1.md) |
| `FWAP` | `.fwapp` signed RTOS module container | `libs/os/fw_app` | `libs/os/fw_app/tools/fwapp_pack.zig` | [`FWAP.md`](FWAP.md) |

Suggested dependency reading order: `ROT1` (authenticated images) -> `NSR1`
(TrustZone boundary) -> `FWAP` (signed loadable RTOS modules) -> `NPU1`
(offline-compiled Ethos-U55 command streams).

Related out-of-repo format families:
- Translation containers (`TRN1`, `TMNT`) live in [`bsikar/fw-translate`](https://github.com/bsikar/fw-translate).
- E-reader product formats (e.g., `.RDIC` offline dictionary) live in [`bsikar/ra8-dap-ereader`](https://github.com/bsikar/ra8-dap-ereader).

### Internal markers -- no separate specification

These are deliberately **excluded** from the full treatment. Each is a tag on
an artifact that never crosses a trust boundary as a standalone file, so there
is nothing to parse defensively and no wire contract to pin down. Documenting
them as "formats" would imply a stability guarantee none of them has.

| Magic | What it actually is | Why no spec |
|-------|--------------------|-------------|
| `NPUQ` | A four-character tag on the NPU quantisation helper (`tag` in `libs/hal/ra8_hal/src/npu_quant.zig`) | A logging/identification string in one translation unit. It is never serialised to a file. |
| `SE55` | "Emu-Ethos-U55" marker in the high bits of an emulated NPU command word (`libs/hal/ra8_hal/src/internal/npu.zig`) | A *register-level convention* between the firmware and `ra8_emulator`, not an on-disk format. It exists so a host test can distinguish an emulated command from noise. Specified where it belongs, in `libs/hal/ra8_hal/src/internal/npu.zig`. |

Two more four-character strings turn up in a naive grep and are **not** magics
at all, recorded here so the next person does not re-investigate them:
`RAIO` is a FAT volume label used by the `ra8_io` demo apps, and `BLEN` is the
backlight-enable **signal name** in the EK-RA8D2 board pin table.

---

## Why bespoke containers exist here

Every first-party container in this tree moves a **variable, input-dependent,
or signing/compilation cost** off the microcontroller permanently, paying it
once on a host with an operating system and gigabytes of RAM:

- `NPU1` moves Ethos-U55 graph compilation and SRAM arena scheduling to Vela on the host.
- `ROT1` and `NSR1` bind signed firmware images to Cortex-M85 TrustZone boot boundaries.
- `FWAP` binds Ed25519 signatures, capability masks, and memory budgets to loadable RTOS modules.

The binding constraint behind all of them: a bare-metal microcontroller with
**zero dynamic allocation** (NASA Power of 10 Rule 3) and bounded static RAM,
facing untrusted inputs from removable media, USB DFU, or network transports.
Where standard formats work cleanly on-device (EPUB, ZIP/DEFLATE, PNG, JPEG,
WebP, TrueType `.ttf`/`.otf`, FLAC, Opus, MP3, AAC, JSON), this tree uses the
standard format directly rather than inventing a custom container.

---

## Conventions shared by every format

### Endianness

**Every multi-byte integer in every first-party format is little-endian.** The
Cortex-M85 runs little-endian, so this is a zero-cost choice on device and the
producers (Zig and Python host tools) match it explicitly. There is no
byte-swapping anywhere in the read paths.

### Two kinds of magic -- and why `uint32` bytes can look reversed

This trips people up in a hexdump, so it is worth being explicit:

| Magic | Declaration | Little-endian bytes | ASCII column | Reads |
|-------|-------------|--------------------|--------------|-------|
| `FWAP` | 4-byte ASCII / `u32` | see [`FWAP.md`](FWAP.md) | `FWAP` | byte-order specified in `FWAP.md` |
| `NPU1` | `0x3155504E` (`u32`) | `4e 50 55 31` | `NPU1` | **forwards** |
| `NSR1` | `0x3152534E` (`u32`) | `4e 53 52 31` | `NSR1` | **forwards** |
| `ROT1` | `0x524F5431` (`u32`) | `31 54 4f 52` | `1TOR` | **reversed** |

`NPU1` and `NSR1` were deliberately spelled so the flashed image reads its own
marker in order -- convenient when inspecting a hexdump of an NS image or a
`.npub` blob. `ROT1` was written in natural ASCII-hex order, so its bytes
appear reversed on disk. Neither is a bug; both compare identically with `==`.
Do not "fix" `1TOR` when you see it.

### Explicit versioning

`NPU1`, `ROT1`, and `FWAP` carry explicit `version` fields alongside their
four-byte magic. Readers reject any unknown magic or unsupported version
immediately rather than attempting best-effort parsing.

### Validation posture: fail-closed

Every reader in this tree is **fail-closed**: a field is validated before it is
used, never after, and any failed check aborts the whole operation with an
explicit error rather than clamping and continuing.

Three mechanisms do most of that work:

1. **Bounds are derived, then checked against the container size.** A reader
   never trusts an offset because it was in the file; it re-derives the legal
   window and confirms the offset lies inside it.
2. **Loops are bounded by a validated count** (NASA Power of 10 Rule 2), and
   the count itself is range-checked before the loop is entered.
3. **Zero dynamic allocation** (NASA Power of 10 Rule 3): no parser in this
   section allocates from a heap. Callers supply fixed buffers or read-only
   slices so the working set is statically knowable.

---

## Inline Format Diagrams

Inline format layout diagrams in this section stay as plain-text Graphviz
`@dot` blocks so byte-field edits diff cleanly in pull requests without
requiring external renderers (do not add `@startuml` blocks). System-level
subsystem architecture diagrams live in [`docs/diagrams/`](../diagrams/).

---

## Where the authority lives

For each format the **wire contract is owned by this specification section**
alongside the single authoritative Zig parser in `libs/`. When you change a
format:

1. Update the authoritative parser constants and structs in `libs/`.
2. Update the specification page here (including rationale and failure modes).
3. Update the producer tool (`tools/vela`, `libs/os/fw_app/tools/fwapp_pack.zig`,
   or `zig build dfu-tool && ./zig-out/bin/ra8_dfu_tool rot-sign`) and host unit/fuzz tests in the same commit.

@dot
digraph fmt_layers {
  bgcolor="transparent";
  rankdir=LR;
  node [shape=box, style="rounded,filled", fontname="Helvetica", fontsize=10,
        fillcolor="#e8eef7", color="#5a7ca6"];
  edge [fontname="Helvetica", fontsize=9, color="#5a7ca6"];

  src   [label="Source artifacts\n(.tflite, .elf,\nmodule .bin)"];
  host  [label="Host producer\n(vela_gen, ra8_dfu_tool,\nfwapp_pack)", fillcolor="#dff0e4", color="#5f9e72"];
  fmt   [label="First-party\nbinary format\n(NPU1/ROT1/\nNSR1/FWAP)", fillcolor="#fbf0d9", color="#b8913f"];
  dev   [label="On-device reader\n(bounded RAM,\nzero alloc,\nfail-closed)", fillcolor="#f7e4e4", color="#b06a6a"];

  src -> host [label="compile / sign\noff device"];
  host -> fmt [label="pack"];
  fmt -> dev  [label="MRAM / OSPI /\nSD / DFU"];
}
@enddot
