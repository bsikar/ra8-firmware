# ra8-firmware Documentation

This directory holds the firmware architecture, style, toolchain, hardware,
and third-party reference documentation for `bsikar/ra8-firmware`.

## Firmware Documentation Index

- **Architecture and platform**
  - [`ARCHITECTURE.md`](ARCHITECTURE.md) -- system architecture and tier boundaries
  - [`MODULES.md`](MODULES.md) -- library and module structure
  - [`RING_AND_WORLD.md`](RING_AND_WORLD.md) -- architectural rings and TrustZone worlds
  - [`MEMORY_MAP.md`](MEMORY_MAP.md) -- MRAM, SRAM, ITCM, DTCM, and flash layout
  - [`PORTS.md`](PORTS.md) -- hardware-neutral interfaces (`libs/if/`) and platform adapters
  - [`APP_API.md`](APP_API.md) -- public application boundary
  - [`DUAL_CORE.md`](DUAL_CORE.md) -- Cortex-M85 and Cortex-M33 coordination
  - [`ROOT_OF_TRUST.md`](ROOT_OF_TRUST.md) -- secure boot and key-storage architecture
  - [`ENCRYPTED_DFU_BOOTLOADER.md`](ENCRYPTED_DFU_BOOTLOADER.md) -- encrypted DFU scheme, key provisioning, and bootloader flash budget
  - [`NPU_MVE_SCOPE.md`](NPU_MVE_SCOPE.md) -- Cortex-M85 Helium/MVE vs RA8P1 Ethos-U55 inference scope and silicon-validation boundaries
  - [`DRIVER_STATUS.md`](DRIVER_STATUS.md) -- peripheral driver maturity
  - [`VENDOR_BLOBS.md`](VENDOR_BLOBS.md) -- vendor binary policy
- **Language, style, and tooling**
  - [`STYLE_GUIDE.md`](STYLE_GUIDE.md) -- pure-Zig style guide, inline test marker, and file-size rules
  - [`ZIG_ABI.md`](ZIG_ABI.md) -- Zig cross-unit and ABI boundary rules
  - [`PAIRED_HIL_EXAMPLES.md`](PAIRED_HIL_EXAMPLES.md) -- paired HIL example conventions
  - [`TOOLCHAIN.md`](TOOLCHAIN.md) -- pinned compilers and build tools
  - [`PYTHON_ENVIRONMENTS.md`](PYTHON_ENVIRONMENTS.md) -- repository-local Python setup
  - [`IDE.md`](IDE.md) -- editor integration
  - [`DEBUG.md`](DEBUG.md) -- flashing and debug workflows
  - [`HARDWARE_BRINGUP.md`](HARDWARE_BRINGUP.md) -- EK-RA8D2 hardware bring-up notes
  - [`STACK_USAGE.md`](STACK_USAGE.md) -- static stack-frame budgets
  - [`FUZZING.md`](FUZZING.md) -- host fuzzing harnesses
  - [`PERFORMANCE.md`](PERFORMANCE.md) -- benchmark methodology
  - [`EPUB_CONFORMANCE.md`](EPUB_CONFORMANCE.md) -- reader book format conformance
  - [`CITATION_POLICY.md`](CITATION_POLICY.md) -- hardware manual and symbol citations
  - [`AI_ATTRIBUTION_POLICY.md`](AI_ATTRIBUTION_POLICY.md) -- authorship provenance policy
  - [`CONTENT_LICENSING.md`](CONTENT_LICENSING.md) -- third-party content licensing
  - [`ACRONYMS.md`](ACRONYMS.md) -- glossary of acronyms
  - [`index.md`](index.md) -- documentation landing summary
- **Scope and subdirectories**
  - [`adr/`](adr/) -- Architectural Decision Records (ADRs)
  - [`SOUP/`](SOUP/) -- third-party software-of-unknown-provenance records
  - [`reference/`](reference/) -- committed datasheets and Hardware User's Manual PDFs
  - [`diagrams/`](diagrams/), [`formats/`](formats/), [`pinouts/`](pinouts/), [`sbom/`](sbom/)

