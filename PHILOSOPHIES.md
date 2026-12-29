<!--
Copyright (c) 2026 Brighton Sikarskie
SPDX-License-Identifier: MIT
-->

# Philosophies

> [!NOTE]
> **Historical framing.** This essay was originally written when the tree was
> freestanding C with vendored third-party SOUP. First-party code is now 100%
> pure Zig built by `build.zig` (see
> [`docs/adr/0023-first-party-zig-module-boundary.md`](docs/adr/0023-first-party-zig-module-boundary.md)
> through [`docs/adr/0027-portable-libraries-fw-prefix.md`](docs/adr/0027-portable-libraries-fw-prefix.md)
> and [`docs/third_party/`](docs/third_party/)), and portable libraries now carry the explicit
> `fw_` prefix enforced by `tools/check_portability.py`. The underlying
> architectural principles -- logic versus mechanism, library over framework,
> ports and adapters, and safety-driven ownership -- remain the design core.

## What this codebase actually is

At first glance the repository name looks single-chip, but architecturally
**this is a chip-agnostic library platform born on one microcontroller.**
Point any audit at "which libraries touch a hardware register?" and the answer
is lopsided: register coupling lives inside `libs/hal/ra8_hal/` and board/chip
adapters (`ra8_*`, `if_ra8_*`), while the majority of the tree (portable `fw_*`
packages and `libs/core/if/`) touches no silicon register at all and
runs unchanged on a development host. Code that runs on a laptop cannot, by
construction, be chip-bound.

This document records the durable principles behind that structure -- written
in terms of architectural roles and enforcing gates rather than snapshots of
counts or file paths. Operational coding rules and style gates live in
[`AGENTS.md`](AGENTS.md), [`CONTRIBUTING.md`](CONTRIBUTING.md), and
[`docs/STYLE_GUIDE.md`](docs/STYLE_GUIDE.md).

---

## The three layers: logic versus mechanism

Every package in the tree plays one of three roles:

1. **Agnostic logic (portable `fw_*` packages under `libs/`, `libs/core/if/`).**
   Freestanding pure-Zig logic solving a problem over an interface without
   naming a peripheral: text reflow, book/PDF/comic readers, 2D graphics,
   FAT/exFAT filesystem, FTL, memory arenas, codecs, RTOS, TLS 1.3, audio DSP,
   and bus-agnostic sensor drivers. These move to another MCU or Linux host
   with a recompile.
2. **The port / HAL seam (`libs/hal/ra8_hal/`, `libs/security/ra8_nsc/`,
   `libs/boards/ra8_board_*`, `libs/hal/if_ra8_*`).** Code that programs *this* silicon's registers, boots
   *this* core, and binds chip peripherals onto neutral ports. This is the thin
   skin rewritten when changing chips.
3. **External / SOUP boundary (`docs/third_party/`, `coprocessor/`).** Historically a
   vendored C layer, now reduced to strictly excluded off-MCU components
   (ESP32-C6 co-processor firmware and host-side Vela model compiler) with
   written qualification records.

The distinction that matters is **logic versus mechanism**. Putting portable
logic behind `fw_*` and neutral `if` seams, while isolating register access in
`ra8_hal` and `if_ra8_*`, turns portability from an aspiration into a visible
dependency boundary.

---

## The intellectual lineage

This architecture is a deliberate synthesis of seven established traditions,
each tied to a concrete check so it cannot decay into a slogan.

### Library, not framework -- the Hollywood Principle

> "Don't call us, we'll call you." -- the Hollywood Principle

Ralph Johnson and Brian Foote (["Designing Reusable Classes"](https://www.laputan.org/drc/drc.html),
1988) and Martin Fowler (["Inversion of Control"](https://martinfowler.com/bliki/InversionOfControl.html),
2004) drew the bright line: **a library is code you call; a framework is code
that calls you.** A framework owns `main()`, the build, initialization order,
and the device model -- trading ownership for breadth.

This tree takes the opposite bargain everywhere. Each application owns `main()`
and may override boot and linker files; libraries are only ever called downward
through the ring hierarchy ([`docs/RING_AND_WORLD.md`](docs/RING_AND_WORLD.md)).

### The Unix philosophy -- do one thing well

> "Make each program do one thing well. To do a new job, build afresh rather
> than complicate old programs by adding new features." -- M. D. McIlroy, 1978

Applied to firmware modules (Kernighan & Pike, *The Unix Programming
Environment*, 1984; Raymond, [*The Art of Unix Programming*](http://www.catb.org/~esr/writings/taoup/),
2003): one package owns one concern, oversized files split along real
responsibility boundaries (`scripts/checks/check_file_size.py`), and I/O is
composed from small single-purpose seams (stream, block device, SPI bus, I2C
bus) rather than one monolithic god-object.

### Mechanism, not policy -- the X11 maxim

> "Provide mechanism rather than policy. In particular, place user interface
> policy in the clients' hands." -- Scheifler and Gettys, X Window System (1986)

From CMU's [Hydra](https://en.wikipedia.org/wiki/Hydra_(operating_system))
kernel (1974) to X11 ([*ACM TOG*](https://dl.acm.org/doi/10.1145/22949.24053)):
lower rings supply raw mechanism (scan a framebuffer, clock out SPI bytes, arm
a timer), PAL seams negotiate access, and applications supply policy. The
display PAL pushes pixels; the reader decides what pixels mean.

### Freestanding minimalism -- the stb, SQLite, and musl tradition

Sean Barrett's [`stb`](https://github.com/nothings/stb), D. Richard Hipp's
[SQLite](https://www.sqlite.org/testing.html) (100% branch coverage built in
part toward DO-178B), Rich Felker's [musl](https://musl.libc.org/), and
[Lua](https://www.lua.org/) prove that code assuming almost nothing about its
host -- no ambient OS, no hidden heap, configuration by explicit structs and
callbacks -- is both maximally portable and naturally testable. Our host build
and `scripts/checks/check_freestanding_runtime.py` hold every portable library
to that same standard in freestanding Zig.

### Worse is better -- Gabriel, and the suckless instinct

> "It is better to get half of the right thing available so that it spreads
> like a virus. Once people are hooked on it, take the time to improve it to
> 90% of the right thing." -- Richard P. Gabriel (["Worse Is Better"](https://www.dreamsongs.com/WorseIsBetter.html), 1990)

Paired with the [suckless](https://suckless.org/philosophy/) preference for
simple, ownable implementations: hand-writing the HAL directly against the
Hardware User's Manual instead of adopting Renesas FSP does less on day one,
but every line is read, cited, and auditable.

### Own your core -- positive NIH and bounded SOUP

> "If it's a core business function -- do it yourself, no matter what." -- Joel
> Spolsky (["In Defense of Not-Invented-Here Syndrome"](https://www.joelonsoftware.com/2001/10/14/in-defense-of-not-invented-here-syndrome/), 2001)

In safety engineering (IEC 62304 / IEC 61508 / DO-178C), external code is
**SOUP** (Software Of Unknown Provenance): every external dependency must be
minimized, pinned hermetically, and justified. This codebase owns its core
firmware stacks end-to-end in first-party Zig and limits SOUP to explicitly
excluded off-MCU tools and co-processor firmware documented in
[`docs/third_party/`](docs/third_party/).

### Ports and Adapters -- Hexagonal Architecture

> "Allow an application to equally be driven by users, programs, automated test
> or batch scripts, and to be developed and tested in isolation from its
> eventual run-time devices and databases." -- Alistair Cockburn ([Hexagonal Architecture](https://alistair.cockburn.us/hexagonal-architecture/), 2005)

Dependencies point inward at narrow ports (`libs/core/if/`, block-device and bus
vtables) while concrete peripherals and host mocks plug in as adapters
([`docs/PORTS.md`](docs/PORTS.md)). A driver is generic when it talks to a port
and chip-tied when it talks to a register; the boundary is unambiguous.

### The synthesis -- freestanding hexagonal firmware

Compressed into three words, this codebase is **freestanding hexagonal
firmware**: portable zero-heap logic cores speaking only to narrow ports,
filled by thin per-chip adapters that we own completely.

---

## Vocabulary ladder -- BSP, HAL, FSP, and libs

- **BSP (Board Support Package):** Board, package, and pinout specifics --
  vector table, boot init, linker map, and pin tables (`libs/boards/ra8_board_*`,
  `libs/hal/ra8_hal/src/boot/`). Answers *"what board am I on?"*
- **HAL (Hardware Abstraction Layer):** Register layouts and peripheral drivers
  (`libs/hal/ra8_hal/`). Answers *"how do I drive this silicon?"*
- **FSP (Flexible Software Package):** Renesas's vendor SDK bundling BSP + HAL
  + middleware + code generation. Explicitly declined and used as reference
  material only.
- **libs (portable `fw_*` packages, `libs/core/if/`):** Chip-blind logic above the HAL that
  survives a silicon change untouched.

---

## Why not Zephyr

Zephyr is a mature framework in the full Hollywood-Principle sense: it owns
`main()`, the build, devicetree, driver models, and memory management, trading
ownership for extraordinary board and subsystem breadth. For many products that
is the right trade. Here, ownership is not a preference -- it is imposed by the
safety bar.

---

## The forcing function -- safety certification

Targeting **DO-178C Level B** and **IEC 61508 SIL 3** turns every tradition
above from taste into necessity:

- **Library over framework** keeps the certification boundary strictly around
  code we authored and control.
- **Own your core** bounds the SOUP surface so every line inside the target
  image is accountable.
- **Hand-written HAL** makes register-level HUM citations auditable in a way
  generated vendor packages cannot match.
- **Ports and adapters** enable off-target host testing and MC/DC verification
  of logic without silicon.
- **Freestanding zero-heap** eliminates unbounded dynamic-memory failure modes.
- **Unix small units** make inspection, stack-budget analysis, and unit testing
  tractable.

---

## Where portability matters most

Moving from bare-metal Cortex-M85 to a companion Cortex-M33, another MCU, or a
Linux-class host does not merely swap Layer 2 -- on an OS-hosted target, the
mechanism layer largely *evaporates* into host OS primitives
([`docs/ARCH_HOSTED.md`](docs/ARCH_HOSTED.md)). What survives untouched is
Layer 1: reflow, readers, filesystem, graphics, codecs, and protocol cores.

---

## Keeping this document honest

A rule nothing enforces quietly decays. Each principle above maps to a concrete
role and an automated gate:

| Principle | Where it lives (by role) | What keeps it true |
|---|---|---|
| Library, not framework | Apps own `main()` and boot; libraries are only called downward | Ring boundaries ([`docs/RING_AND_WORLD.md`](docs/RING_AND_WORLD.md)) and `tools/check_portability.py` |
| Unix: one thing well | Small single-purpose `libs/` packages and `libs/core/if/` seams | `scripts/checks/check_file_size.py` and narrow vtable seams |
| Mechanism, not policy | HAL drivers vs PAL seams vs application policy | Ring/world tags and injected PAL/port vtables |
| Freestanding minimalism | Zero-heap pure-Zig cores + thin target/host adapters | Host test suite and `scripts/checks/check_freestanding_runtime.py` |
| Worse is better / own HAL | Hand-written `ra8_hal` registers and drivers (no FSP) | HUM citation policy ([`docs/CITATION_POLICY.md`](docs/CITATION_POLICY.md)) |
| Own your core / bounded SOUP | First-party pure-Zig firmware + excluded off-MCU SOUP | `scripts/checks/check_language_ledger.py`, SBOM, and [`docs/third_party/`](docs/third_party/) |
| Ports and adapters | `libs/core/if/` seams filled by `if_ra8_*`, `fw_board_*`, `ra8_posix` | `scripts/checks/check_portability_gate.py` and `tools/check_portability.py` |
