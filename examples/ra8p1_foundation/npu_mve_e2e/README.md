# npu_mve_e2e

End-to-end RA8P1 (`R7KA8P1KFLCAC`) verification application combining Cortex-M85
Helium/MVE vector operations with real Arm Ethos-U55 Vela command-stream
inference:

1. **Helium/MVE preprocessing and requantization (`vqrshl.s32`):** Exercises
   ARMv8.1-M MVE T2 scalar saturating rounding shifts (`vqrshlq_n_s32`) across
   positive saturation and negative round-half-up boundary cases, then
   requantizes 256 fixed-point Q8 samples into the signed 8-bit `[1, 8, 8, 4]`
   input tensor inside the Ethos-U55 runtime SRAM arena.
2. **Ethos-U55 Vela inference (`Conv2D`) and MMIO probes:** Initializes the NPU
   through `ra8_npu`, verifies `NPU_ID` (`0x10060000`), `NPU_CONFIG`
   (`0x00003008`), and `NPU_PROT` (`0x00000000`), loads the distilled Vela
   `.npub` container (`tools/vela/generated/ra8_npu_model_conv_int8_vela.zig`),
   submits `QBASE`/`QSIZE`/`BASEP0..4`, verifies pre-run `QREAD == 0`, executes
   the Vela `Conv2D` command stream, verifies `STATUS.cmd_end`, post-run
   `QREAD == 0x128`, `CMD.clear_irq`, and all 256 output bytes against the
   TFLite-Micro golden (`FNV-1a = 0x54E8D0A4`).
3. **Helium/MVE post-processing (`vmladav.s8`):** Computes a 256-element signed
   int8 dot product over the Ethos-U55 output activations via `vmladavaq_s8`
   and checks bit-exact parity against an independent scalar reference and the
   golden score (`1240` / `0x000004D8`).

## Build and Run

```sh
just apps::build npu_mve_e2e
ra8_emulator examples/ra8p1_foundation/npu_mve_e2e/build/npu_mve_e2e.elf \
  --part ra8p1 --console --until "verdict=" --ms 3000
```

Expected console output:

```text
npu-mve-e2e: id=0x10060000 cfg=0x00003008 prot=0x00000000 qread=0x00000128 mve=OK npu=OK dot=0x000004D8 out=0x54E8D0A4 verdict=PASS
```
