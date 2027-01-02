# rtos_systick_retune

Proves the `fw_rtos` kernel tick stays 1 ms whatever CPUCLK0 the app happened to
boot at.

If SysTick.LOAD were programmed from a compile-time clock assumption -- the
post-CGC CPUCLK0 target -- entering the kernel on the boot-default MOCO
instead would scale the nominal 1 ms tick by the clock ratio, two orders of
magnitude slow, silently stretching every sleep and timer.

Instead, `Port.initLowLevel` / `rtos.timer.systickReloadFor` derives
SysTick.LOAD from the *live* CPUCLK0 rate reported by `ra8_cgc_get_clock_hz`,
so the tick is right regardless of clock. A live clock too fast for the 24-bit
SYST_RVR returns an error rather than truncating.

A worker thread toggles LED1 (P600, EK-RA8D2 v1 UM Table 24 p 31) and bumps a
liveness counter. The app also recomputes the expected reload independently and
reads SYST_RVR back, raising a failure flag if the two disagree; `ra8_probe memprobe`
watches both. The SYST_RVR write lands in the emulated System Control
Space as well, so the emulator runs the identical ARM path and its verdict
matches the on-hardware one.

`Port.exportHandlers()` exports `SysTick_Handler`, `PendSV_Handler`, and
`SVC_Handler` from `libs/os/fw_rtos`.
