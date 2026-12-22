# ra8-firmware Documentation

Reference shelf for `bsikar/ra8-firmware`: pure-Zig bare-metal firmware for
Renesas RA microcontrollers (EK-RA8D2, FPB-RA8E1, FPB-RA4T1, and emulated
RA8P1). Every first-party library is documented inline with Zig `//!` / `///`
doc comments (`zig build-lib -femit-docs` -> `/api/zig/<lib>/`; doc helpers
live in `just/docs.just`).

## Where to Start

- **New to the tree:** [`ARCHITECTURE.md`](ARCHITECTURE.md) ->
  [`MODULES.md`](MODULES.md) -> [`RING_AND_WORLD.md`](RING_AND_WORLD.md)
- **Machine setup:** [`TOOLCHAIN.md`](TOOLCHAIN.md),
  [`PYTHON_ENVIRONMENTS.md`](PYTHON_ENVIRONMENTS.md), [`IDE.md`](IDE.md)
- **Board bring-up & debugging:** [`HARDWARE_BRINGUP.md`](HARDWARE_BRINGUP.md),
  [`DEBUG.md`](DEBUG.md)
- **Changing shipping code:** [`STYLE_GUIDE.md`](STYLE_GUIDE.md),
  [`STACK_USAGE.md`](STACK_USAGE.md), [`ZIG_ABI.md`](ZIG_ABI.md)

## Architecture and Platform

- [`ARCHITECTURE.md`](ARCHITECTURE.md) -- system layers, boot sequence, clock tree, freestanding runtime
- [`ARCH_HOSTED.md`](ARCH_HOSTED.md) -- hosted architecture backend vs `libs/ra8_posix/`
- [`MODULES.md`](MODULES.md) -- library tour and loadable RTOS module lifecycle
- [`RING_AND_WORLD.md`](RING_AND_WORLD.md) -- architectural rings and TrustZone worlds
- [`MEMORY_MAP.md`](MEMORY_MAP.md) -- MRAM, SRAM, ITCM, DTCM, SDRAM, and peripheral bases
- [`PORTS.md`](PORTS.md) -- hardware-neutral interfaces (`libs/if/`) and platform adapters
- [`APP_SDK.md`](APP_SDK.md) -- `.ra8app` v3 format, capability sandbox, installer, watchdog, and syscall ABI
- [`APP_API.md`](APP_API.md) -- low-level `fw_app_api_t` trap dispatch and struct layout contract
- [`DUAL_CORE.md`](DUAL_CORE.md) -- Cortex-M85 and Cortex-M33 coordination
- [`ROOT_OF_TRUST.md`](ROOT_OF_TRUST.md) -- secure boot and key-storage architecture
- [`ENCRYPTED_DFU_BOOTLOADER.md`](ENCRYPTED_DFU_BOOTLOADER.md) -- encrypted DFU scheme, provisioning, and flash budget
- [`NPU_MVE_SCOPE.md`](NPU_MVE_SCOPE.md) -- Cortex-M85 Helium/MVE vs RA8P1 Ethos-U55 inference scope
- [`DRIVER_STATUS.md`](DRIVER_STATUS.md) -- generated peripheral driver maturity ledger
- [`VENDOR_BLOBS.md`](VENDOR_BLOBS.md) -- vendor binary policy

## Subsystems, Formats, and Conformance

- [`READER_FORMATS.md`](READER_FORMATS.md) -- unified e-reader pipeline, formats, typography, tile cache, and `RAD1` dictionary
- [`EPUB_CONFORMANCE.md`](EPUB_CONFORMANCE.md) -- EPUB supported subset and degradation contract
- [`AUDIO_CONFORMANCE.md`](AUDIO_CONFORMANCE.md) -- pure-Zig `fw_audio` codecs, DSP, `AudioSink` ABI, and HIL plan
- [`STACK_CONFORMANCE.md`](STACK_CONFORMANCE.md) -- fuzzing, TLS/crypto, TCP/IP, USB, BLE, RTOS, and flash hardening matrix
- [`formats/BINARY_FORMATS.md`](formats/BINARY_FORMATS.md) -- first-party binary format overview (`JOF`, `RBKC`, `NPU1`, `ROT1`, `NSR1`, `RA8A`, `TRN1`, `TMNT`, `RAD1`)

## Style, Tooling, and Policies

- [`STYLE_GUIDE.md`](STYLE_GUIDE.md) -- pure-Zig style guide, inline test marker, and file-size rules
- [`ZIG_ABI.md`](ZIG_ABI.md) -- `callconv(.c)` boundary representation and safety contract
- [`TOOLCHAIN.md`](TOOLCHAIN.md) -- pinned compilers, environment matrix, and local validation
- [`PYTHON_ENVIRONMENTS.md`](PYTHON_ENVIRONMENTS.md) -- repository-local `uv`/`.venv` lock ownership
- [`IDE.md`](IDE.md) -- VS Code and CLion integration
- [`DEBUG.md`](DEBUG.md) -- J-Link, OpenOCD, and `ra8-emulator` debugging workflows
- [`HARDWARE_BRINGUP.md`](HARDWARE_BRINGUP.md) -- EK-RA8D2 hardware bring-up notes
- [`PAIRED_HIL_EXAMPLES.md`](PAIRED_HIL_EXAMPLES.md) -- paired HIL example conventions
- [`STACK_USAGE.md`](STACK_USAGE.md) -- static stack-frame budgets
- [`FUZZING.md`](FUZZING.md) -- host fuzzing harnesses
- [`PERFORMANCE.md`](PERFORMANCE.md) -- benchmark methodology and honesty rules
- [`CITATION_POLICY.md`](CITATION_POLICY.md) -- hardware manual and symbol citations
- [`AI_ATTRIBUTION_POLICY.md`](AI_ATTRIBUTION_POLICY.md) -- authorship provenance policy
- [`CONTENT_LICENSING.md`](CONTENT_LICENSING.md) -- third-party content licensing
- [`ACRONYMS.md`](ACRONYMS.md) -- glossary of acronyms

## Subdirectories

- [`adr/`](adr/README.md) -- Architectural Decision Records (ADRs)
- [`SOUP/`](SOUP/README.md) -- third-party SOUP qualification records
- [`reference/`](reference/README.md) -- committed datasheets, Hardware User's Manuals, and generated `CHAPTER_MAP.md`
- [`diagrams/`](diagrams/) -- pure-Zig architectural and subsystem blueprint SVGs
- [`formats/`](formats/BINARY_FORMATS.md) -- first-party binary wire specifications
- [`pinouts/`](pinouts/README.md) -- generated RA8D2/RA8P1 pinout matrices
- [`sbom/`](sbom/patches/README.md) -- CycloneDX SBOM and patch registry
