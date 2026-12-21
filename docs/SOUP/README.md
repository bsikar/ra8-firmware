# Third-Party Components Catalog

Per IEC 61508-3 Section 7.4.2.12 and DO-178C Section 12.1.4, this catalog
documents the qualification basis for external components used by this project.

## External Components

No external C/C++ packages are linked into the RA8 firmware image. All runtime
stacks under `libs/` and `apps/shared_libs/` are first-party MIT-licensed Zig.

Two external components are tracked with `scope: excluded` (not linked into the
RA8 firmware image):

- **Arm Ethos-U Vela** (host-side offline model compiler, pinned by
  `pyproject.toml` / `uv.lock`) -- [vela.md](vela.md).
- **Espressif `esp-hosted-mcu`** (ESP32-C6 co-processor firmware, pinned in
  `coprocessor/esp32c6/pins.env`) -- [esp-hosted.md](esp-hosted.md).

Bundled font assets (`Literata` and `DejaVu Sans`) and the pinned `uv` host
tool are inventoried in [`../../THIRD_PARTY_LICENSES.md`](../../THIRD_PARTY_LICENSES.md).
