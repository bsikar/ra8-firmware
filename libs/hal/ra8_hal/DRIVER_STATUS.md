# RA8 HAL Driver & Secondary Mode Status

Tracks hardware-verified peripheral blocks and intentionally out-of-scope or
sacrificial-silicon-gated modes in `libs/hal/ra8_hal` (`RA8FW-2467`, `RA8FW-2474`, `RA8FW-2475`).

| Peripheral / Feature | Status | Notes |
| --- | --- | --- |
| Ethos-U55 NPU (`npu.zig`, `ethosu.zig`) | Implemented | Privileged Secure reset (`RESET=1`), `QCONFIG`/`REGIONCFG`, `NPUCLK` init, PMU cycle counter, D-cache clean/invalidate, optional IRQ wait. |
| Bus Master MPU (`rmpu.zig`) | Implemented | All 8 bus masters (DMAC0/1, EDMAC/GWCA, GLCDC, DRW, MIPI-DSI, MIPI-CSI/VIN, CEU) + `MMPUSARA`/`MMPUSARB`. |
| CPU1 CM33 `CACHE`, `TCM`, `CPU_OCD` | Implemented | 16 KB C-Cache/S-Cache (`0x4001_C000`), TCM ECC/wait-states/TZ (`0x4001_C800`), CoreSight `CPU_OCD` (`0x4001_1000`). |
| External Bus Controller (`bus.zig`) | Implemented | `CS0..CS7`, `BUSSAR`, bus arbitration, `BUSERRADD`/`BUSERRSTAT` fault diagnostics (`0x4000_3000`). |
| `DMAC0/1` (ch 0..15) & `DTC0/1` + `periph_dma` | Implemented | CPU0+CPU1 DMA + optional transfer wiring for SDHI (`SD_DMAEN`), OSPI, ADC16H, PDM-IF, I2C, I3C, CANFD, DAC_B. |
| `USBHS` FIFO & `D0FIFO`/`D1FIFO` DMA | Implemented | Dynamic 128-block (8 KB) `FifoAllocator`, bounded `pipebufWord`, and `D0FIFO`/`D1FIFO` DMA config. |
| `ESWM` L3 Switch & GWCA Async TX | Implemented | MFWD L3 table MMIO (`HwState`) + pipelined multi-descriptor `AsyncTxRing` with IRQ completion. |
| `GPT_OPS` (BLDC 3-phase) & 52 ps `HR-PWM` (`GPT_ODC`) | Implemented | `OPSCR` (`0x4032_3F00`) and `GTDLYCR`/`GTDLYR`/`GTDLYF` (`0x4032_4000`) for GPT320..3. |
| `AGT` IRQ Dispatch | Implemented | Built-in `IrqTable` with `attachHandler`/`detachHandler`/`dispatchIrq` (W0C flag clear). |
| `ADC16H` Left-Align, Differential & PGA | Implemented | Left/right alignment + differential pair & PGA gain (`x1..x32`). |
| `RA8E1`/`RA4T1` Shared HAL (`faci`, `sci_classic`, `adc12`, `etherc0`, `tfu`, `fcache`, `device_map`) | Implemented | Pure-Zig registers and drivers parameterized via `regs/device_map.zig`. |
| `SCI_B` SmartCard ISO7816 / Manchester | Intentionally Unimplemented | Async UART, Simple SPI, and LIN modes are supported; SmartCard ISO7816 and Manchester are out of scope for current hardware targets. |
| `bscan.zig` (JTAG Boundary Scan) | External TAP Only | IEEE 1149.1 TAP registers (`JTIR`/`JTIDR`) are externally driven via JTAG pins, not CPU MMIO (HUM Ch 50.2.3); `bscan.zig` maintains CPU-side fixture bookkeeping only. |
| `DLM` Lifecycle Transition & Factory Debug Auth | Fail-Closed (`err_not_supported`) | Fails closed with `not_supported` until validated on sacrificial silicon (`RA8FW-2467`). |
