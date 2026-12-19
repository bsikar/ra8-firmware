> **Status: RETIRED (RA8FW-1639)** -- Upstream SOUP removed from `build.zig.zon` / `apps/shared_libs/third_party/` and replaced by first-party `fw_npu`.

# SOUP Justification: FlatBuffers

Per IEC 61508-3 Section 7.4.2.12 and DO-178C Section 12.1.4, this document
records the qualification basis for accepting FlatBuffers into this firmware
as Software Of Unknown Provenance (SOUP).

## Component identity

- **Name**: FlatBuffers
- **Version**: 25.9.23 (`include/flatbuffers/base.h`
  `FLATBUFFERS_VERSION_MAJOR/MINOR/REVISION = 25/9/23`), pinned to upstream tag
  `v25.9.23` (commit `187240970746d00bbd26b0f5873ed54d2477f9f3`). The pin
  previously recorded `edbe17738352418245d7228e7fd9f12c3ddc34c4`, which is the
  annotated *tag object* rather than the commit it points at -- a distinction
  that matters because the weekly OSV scan materialises each pin as a commit
  and would have queried an oid that is not one.
- **Upstream URL**: https://github.com/google/flatbuffers
- **Local path**: none. Pinned in `build.zig.zon` as package `flatbuffers`; the build uses only these files of it:
  - Files used: `include/flatbuffers/*.h` (18 headers) and `LICENSE`.
    Headers only, and only the read/verify path: no `flatc` compiler, no
    codegen, no schema parser, no reflection or gRPC headers, and no library
    sources are vendored. The snapshot was the complete upstream
    `include/flatbuffers/` directory until it was trimmed; the twelve
    flatc/codegen/schema-parser/reflection/gRPC headers it carried were
    unreachable from any consumer and their implementations
    (`idl_parser.cpp`, `reflection.cpp`, `util.cpp`,...) were never
    vendored, so an include of one compiled and then failed at link.

## Provenance

- **Origin**: Google.
- **License**: Apache-2.0 (`LICENSE`).
- **How it entered our tree**: vendored header set from the upstream `v25.9.23`
  release. The exact tag and resolved commit are recorded by
  `tools/ra8_gen/src/sbom_registry.zig` and
  `docs/sbom/upstream/flatbuffers.manifest`, so the checked-in header subset and
  generated SBOM share one provenance authority.

## Use case in this firmware

- The `.tflite` model format is a FlatBuffer. TFLite-micro's
  `schema_generated.h` and `flatbuffer_utils` consume these headers to read the
  model (operators, tensors, quantization params) at load time.
- Integrity claim category: data-handling (model deserialization of trusted,
  locally staged models).

## Qualification basis

Accepted as-is per IEC 61508-3 Section 7.4.2.12 and DO-178C Section 12.1.4:

- **Service history**: FlatBuffers is a mature, widely deployed zero-copy
  serialization library from Google, used in production across mobile, games,
  and the entire TensorFlow Lite ecosystem since 2014.
- **Open-source community process**: active Google-led project with CI, a
  published release cadence, and a versioned schema-evolution contract.
- **Version matching**: pinned to the same tag TFLite-micro vendors, eliminating
  schema/runtime skew.

## Risk mitigation

- Only the read path is used, on trusted locally staged models.
- Compiled behind the SOUP boundary as part of the `tflite_micro` object library
  (`tests/zig_build_graph/middleware_soup.zig`), never pulled into first-party include paths
  except through that interface target.
- Exempt from the first-party gates as SOUP pinned in `build.zig.zon`.

## Deviations / patches

None. The vendored headers are unmodified.

## Last review date

- Reviewed: 2026-07-10
- Expected re-review by: 2027-07-10
