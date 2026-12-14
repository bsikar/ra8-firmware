# Application Third-Party Libraries

All third-party libraries previously vendored in this directory (`litehtml`,
`libwebp`, `miniz`, `stb`, `xz_embedded`) have been retired in favor of
first-party MIT-licensed Zig implementations under `libs/` and
`apps/shared_libs/`.

Vendor governance, open-asset tracking, and archived qualification notes remain
in `tools/ra8_gen/src/sbom_registry.zig`, `docs/sbom/upstream/`, and
`docs/SOUP/`.
