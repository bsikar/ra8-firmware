# RA8FW-1616 Migration Guide: Retiring TFLite-Micro, FlatBuffers, gemmlowp, ruy, and `ra8_ethosu_kernel`

`libs/ra8_zig_npu/` replaces the C++17 SOUP inference stack (`tflite_micro`,
`flatbuffers`, `gemmlowp`, `ruy`, and `libs/ra8_hal/src/ra8_ethosu_kernel.cc`)
with a freestanding, zero-allocation Zig 0.17.0 library and C ABI (`inc/ra8_zig_npu.h`).

## Capability Parity Matrix

| Legacy SOUP / HAL component | `libs/ra8_zig_npu` replacement | Verification |
|---|---|---|
| `flatbuffers` headers (`schema_generated.h`) | `src/flatbuffer.zig` + `src/tflite.zig` (`"TFL3"` v3 reader) | `tests/flatbuffer_test.zig` (prefix truncation, OOB vtables, overflow vectors) |
| `ra8_ethosu_kernel.cc` + COP1 unwrap | `src/vela.zig` + `src/mmio.zig` + `src/runner.zig` | `tests/vela_test.zig`, `tests/mmio_test.zig`, `tests/parity_test.zig` |
| `gemmlowp` fixed-point math | `src/quant.zig` (bit-exact `SaturatingRoundingDoublingHighMul`, `RoundingDivideByPOT`) | `tests/ops_test.zig`, `tests/parity_test.zig` (256/256 bit-exact match on `conv_int8_vela_golden.zig`) |
| `tflite_micro` lean op subset (9 ops) | `src/ops.zig` (`CONV_2D`, `DEPTHWISE_CONV_2D`, `FULLY_CONNECTED`, `RESHAPE`, `SOFTMAX`, `ADD`, `MUL`, `AVERAGE_POOL_2D`, `MAX_POOL_2D`) | `tests/ops_test.zig`, `tests/parity_test.zig` (mirrors all 6 cases of `test_ra8_tflm_interpreter.cc`) |
| `ruy` profiler stubs | Eliminated (no C++ runtime required) | `zig build check-freestanding` (`cortex_m85` thumbv8.1m archive) |

## Post-Train-4 Root Cutover Checklist

Root `build.zig` / `build.zig.zon` / `CMakeLists.txt` edits are intentionally held
until Train 4 lands on `dev`. Once Train 4 is merged:

1. **Wire `libs/ra8_zig_npu` into root `build.zig` & `tests/build.zig`:**
   - Register `ra8_zig_npu` in `libs/ra8_zig_npu` package graph and host test matrix.
2. **Cut over `examples/ra8p1_foundation/npu_infer`:**
   - Replace `USES tflite_micro` with `LIBS ra8_zig_npu`.
   - Replace `#include "ra8_ethosu_kernel.h"` / `ra8_ethosu_kernel_available()` with
     `#include "ra8_zig_npu.h"` / `ra8_zig_npu_ethosu_available(true)`.
   - Remove `examples/ra8p1_foundation/npu_infer/src/abort_trap.c` if only needed for C++ TFLM.
3. **Verify `examples/ek_ra8d2/hw_pending/translate_eval_e2e` and `libs/ra8_translate`:**
   - `translate_eval_e2e` already uses Zig `ra8_translate` (no `tflite_micro` dependency);
     link `ra8_zig_npu` for future Ethos-U55 / quantized `.tflite` OCR/Marian offloading.
4. **Retire SOUP dependencies and legacy C++ tests:**
   - Remove `.tflite_micro`, `.flatbuffers`, `.gemmlowp`, `.ruy` from root `build.zig.zon`.
   - Remove `cmake/tflite_micro.cmake`, `cmake/tflite_micro_sources.cmake`,
     `libs/ra8_hal/inc/ra8_ethosu_kernel.h`, `libs/ra8_hal/src/ra8_ethosu_kernel.cc`,
     and `tests/misc/src/test_ra8_tflm_*.cc` (superseded by `libs/ra8_zig_npu/tests/parity_test.zig`).
   - Update `docs/SOUP/tflite-micro.md` and `tests/zig_build_graph/middleware_soup.zig`.
