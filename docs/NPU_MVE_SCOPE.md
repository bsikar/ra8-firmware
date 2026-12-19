# Cortex-M85 Helium/MVE vs RA8P1 Ethos-U55 Inference Scope

This architecture decision document defines the division of responsibilities
between the **EK-RA8D2** (Cortex-M85 without an NPU) and the **RA8P1**
(Cortex-M85 + Arm Ethos-U55-256 NPU) across DSP, graphics, and offline machine
learning workloads, and records the current silicon-validation boundary.

## 1. Decision Summary

1. **EK-RA8D2 shipping images are explicitly scoped non-AI.**
   - On `R7KA8D2KFLCAC`, the Cortex-M85 Helium / M-profile Vector Extension
     (MVE) is dedicated to deterministic DSP, display/graphics acceleration,
     and RTOS vector-context integrity -- **not** heavy on-device neural
     network inference.
   - Shipping RA8D2 applications (such as `apps/board/stand_alone/ereader`)
     remain free of on-device neural inference runtimes and NPU driver code;
     any translation UI on RA8D2 consumes precomputed sidecar data rather than
     running neural models on CPU0.
2. **RA8P1 owns the offline ML inference pipeline.**
   - On `R7KA8P1KFLCAC`, offline machine learning splits cleanly across both
     compute engines:
     - **Cortex-M85 Helium/MVE** executes image preprocessing, fixed-point
       tensor quantization/requantization, post-processing, and CPU-side
       fallback kernels (`vqrshl`, `vmladav`, vector gather/pack).
     - **Arm Ethos-U55-256 NPU** executes offline-compiled Arm Vela command
       streams (`Conv2D`, `DepthwiseConv2D`, `FullyConnected`, pooling, and
       elementwise operators) out of shared system SRAM.
3. **Device separation is enforced at compile time and in emulation.**
   - Device capabilities (`libs/ra8_target_model/` and build options) gate all NPU code behind `RA8_HAS_NPU`
     and `RA8_HAS_NPUCLK`, which are enabled only when building with
     `-DRA8_DEVICE_RA8P1` (`tests/zig_build_graph/device.zig` or an `ra8p1` board
     entry in `tests/zig_build_graph/app_table.zig`).
   - `tools/ra8_emulator` mirrors this separation: the default RA8D2 profile
     leaves the `0x40140000` NPU window unmapped, while `--part ra8p1` (alias
     `--device ra8p1`) exposes the Ethos-U55 APB registers and command-stream
     executor.

## 2. Responsibility Matrix

| Platform | Compute Engine | Approved Responsibilities | Out of Scope |
| --- | --- | --- | --- |
| **EK-RA8D2** (`R7KA8D2KFLCAC`) | Cortex-M85 + Helium/MVE (no NPU) | Pixel format conversion and DRW staging (`libs/ra8_hal/src/internal/drw_mve.zig`), DSP helpers, ThreadX MVE `Q0-Q7` / `VPR` context preservation (`apps/board/threadx_modules/txm_helium_m85`), reader UI and rendering | Shipping on-device neural inference workloads, NPU drivers, TFLite-Micro Ethos-U runtime |
| **RA8P1** (`R7KA8P1KFLCAC`) | Cortex-M85 + Helium/MVE | OCR image preprocessing (crop, rotation, Q16.16 bilinear resize, affine int8 quantization in `libs/fw_translate`), requantization and scalar-shift scaling (`vqrshl`), int8 dot-product reductions and post-processing (`vmladav`), CPU fallback kernels (`marian_ops.zig`) | Executing full CNN/RNN layers on CPU when Ethos-U55 supports them |
| **RA8P1** (`R7KA8P1KFLCAC`) | Arm Ethos-U55-256 NPU (`0x40140000`) | Offline-compiled Vela command-stream execution (`Conv2D`, `DepthwiseConv2D`, `FullyConnected`, pooling, elementwise ops) via `.npub` containers (`libs/ra8_hal/src/internal/npu_loader.zig`, `internal/npu.zig`, and `libs/fw_npu/`) | Dynamic graph compilation on target, unquantized FP32 inference |

## 3. Existing In-Tree Components

### 3.1 Cortex-M85 Helium/MVE (Shared Across RA8D2 and RA8P1)

- **Graphics pixel conversion (`libs/ra8_hal/src/drw_mve_abi.zig`,
  `libs/ra8_hal/src/internal/drw_mve.zig`):** Predicated MVE gather-and-pack loops
  (`vctp16q`, `vshrq_n_u16`, `vshlq_n_u16`, `vstrhq_p_u16`) converting
  `gray8`, `rgb888`, and `rgba8888` bands to RGB565 for DRW blitting, with a
  bit-identical scalar fallback on host builds.
- **RTOS Helium context integrity (`apps/board/threadx_modules/txm_helium_m85`):**
  Proves that preemptive ThreadX module switches on Cortex-M85 preserve both
  kernel and module `Q0-Q7` (`S0-S31`) vector lanes and `VPR.P0` predication
  state across exception return.
- **Translation preprocessing and int8 vector ops (`libs/fw_translate`):**
  Freestanding Zig OCR preprocessing (`ocr_preprocess.zig`) and quantized int8
  dot-product / linear projection kernels (`marian_ops.zig`) targeting M85 MVE
  with bit-exact scalar parity on host.

### 3.2 RA8P1 Ethos-U55 Inference Pipeline (`RA8_HAS_NPU`)

- **Register window (`libs/ra8_soc/src/npu.zig`):** Ethos-U55 APB interface
  at `0x40140000` (4 KiB), module-stop `MSTPCRA` bit 16, clock domain `NPUCLK`
  (`SCKDIVCR2[11:8]`), and interrupt event `ELC_EVENT_NPU_IRQ = 0x067`.
- **Command/queue driver (`libs/ra8_hal/src/npu_abi.zig`,
  `libs/ra8_hal/src/internal/npu.zig`):** Soft-reset (`NPU_RESET`), identity/status
  probing (`NPU_ID`, `NPU_STATUS`, `NPU_PROT`, `QREAD`), queue and AXI region
  programming (`QBASE`, `QSIZE`, `BASEP0..7`), job launch (`NPU_CMD`), and both
  bounded-poll and IRQ-driven completion (`ra8_npu_wait`, `ra8_npu_wait_irq`).
- **Model container and offline compiler (`libs/ra8_hal/src/internal/npu_loader.zig`,
  `libs/ra8_hal/src/internal/npu_loader.zig`, `tools/vela/`):** Offline Vela
  (`ethos-u-vela==5.1.0`, see `docs/SOUP/vela.md`) compiles quantized `.tflite`
  models into `.npub` containers with FNV-1a integrity verification and static
  16-byte-aligned SRAM arena planning.
- **TFLite-Micro adapter (`libs/ra8_hal/src/ra8_ethosu_kernel.cc`):** Wires
  `tflite::Register_ETHOSU()` onto `ra8_npu` for models requiring mixed
  NPU/CPU graphs (`examples/ra8p1_foundation/npu_infer`).

### 3.3 RA8P1 Executable Verification Applications

Under `examples/ra8p1_foundation/`:

- `blink_ra8p1`: RA8P1 board layer and boot liveness.
- `npu_smoke`, `npu_vela`, `npu_infer`: Driver protocol, `.npub` loader,
  quantize/dequantize helpers, IRQ completion, and TFLite-Micro Ethos-U
  registration against the deterministic stand-in command convention.
- `npu_vela_conv`: Zig-entry RA8P1 image executing the real Vela-compiled
  `conv_int8` `.npub` model (`1x1` int8 `Conv2D`, 8x8x4 -> 8x8x4) and checking
  all 256 output bytes against TFLite-Micro goldens.
- `npu_mve_e2e`: End-to-end RA8P1 pipeline combining Cortex-M85 Helium/MVE
  preprocessing/requantization (including MVE T2 scalar saturating rounding
  shift `vqrshl` and signed 8-bit dot-product reduction `vmladav`) with real
  Ethos-U55 Vela command-stream inference (`Conv2D`) and APB MMIO register
  verification (`RESET`, `PROT`, `QBASE`, `QSIZE`, `BASEP`, `CMD`, `STATUS`,
  `QREAD`).

## 4. Silicon Verification Status and Honest Boundaries

### 4.1 What Is Validated Today

- **Functional Vela command-stream and MVE ISA parity:** The `tools/ra8_emulator`
  Ethos-U55 and ARMv8.1-M MVE execution engines are cross-validated against
  physical **HX6538 (Cortex-M55 + Ethos-U55-64)** silicon goldens covering
  14 Vela 5.3.0 int8 kernels and 20 MVE instruction groups (including MVE T2
  scalar shifts, padded `AvgPool`, and Ethos-U55 MMIO register semantics).
- **End-to-end RA8P1 firmware execution in emulation:** `npu_mve_e2e`,
  `npu_vela_conv`, `npu_smoke`, `npu_vela`, `npu_infer`, and `blink_ra8p1`
  cross-compile cleanly under `-DRA8_DEVICE_RA8P1` (passing freestanding
  runtime checks) and execute bit-exact against reference goldens under
  `ra8_emulator --part ra8p1`.
- **EK-RA8D2 MVE hardware context:** Cortex-M85 is physically validated on the
  EK-RA8D2 bench (`R7KA8D2KFLCAC`) for non-AI firmware; `RA8_HAS_NPU` remains
  undefined on all RA8D2 builds.

### 4.2 What Remains Hardware-Gated on Physical RA8P1 Silicon

No physical `R7KA8P1KFLCAC` (RA8P1) evaluation kit is currently on the bench.
Consequently, the following properties are **not yet silicon-verified** and
require physical RA8P1 hardware bring-up before claiming production readiness:

1. **`NPUCLK` clock tree and reset timing:** PLL1-to-`NPUCLK` divider behavior
   up to 500 MHz (`SCKDIVCR2[11:8]`) and real `NPU_STATUS.reset` settle cycles.
2. **AXI coherency and L1 D-cache maintenance:** On physical RA8P1 silicon with
   M85 L1 D-cache enabled, the CPU must clean input/command-stream lines before
   `ra8_npu_run()` and invalidate output lines after completion (or place NPU
   arenas in MPU-configured Normal Non-cacheable SRAM). Emulated runs are
   cache-coherent by construction and do not catch missing cache maintenance.
3. **256-MAC throughput and shared-SRAM contention:** HX6538 silicon goldens
   validate functional bit-exactness on an Ethos-U55-64 configuration; real
   RA8P1 Ethos-U55-256 cycle counts, SRAM arbitration alongside CPU0/CPU1/DRW,
   and power/thermal budgets require on-board measurement.
4. **Physical `ELC_EVENT_NPU_IRQ` latency and board pinout:** End-to-end NVIC
   routing latency for event `0x067` and final RA8P1 board pin assignments in
   `libs/ra8_board_ra8p1`.

## 5. Related Documentation

- [`docs/reference/ra8p1_vs_ra8d2.md`](reference/ra8p1_vs_ra8d2.md) --
  register-level, memory-map, FPU, and pinout comparison between RA8P1 and RA8D2
- [`docs/ARCHITECTURE.md`](ARCHITECTURE.md) -- layered firmware architecture
  and freestanding runtime rules
- [`docs/SOUP/vela.md`](SOUP/vela.md) and
  [`docs/SOUP/retired/tflite-micro.md`](SOUP/retired/tflite-micro.md) -- offline compiler and
  on-target runtime qualification records
- [`docs/formats/NPU1.md`](formats/NPU1.md) -- `.npub` model container format
