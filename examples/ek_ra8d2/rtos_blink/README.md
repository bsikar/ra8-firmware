# rtos_blink

`fw_rtos` bring-up on the EK-RA8D2: two same-priority threads blinking LED1 and
LED2 at different rates. It exercises the project's port glue under
`libs/os/fw_rtos/` (pure-Zig Cortex-M85 RTOS),
driving the same GPIO paths `blink_hal` uses but from RTOS threads rather than
a busy-wait.

**Bring the CGC up before starting the kernel.** The SysTick reload is
computed for the 1 GHz clock. If the chip is
still on the boot-default MOCO (~8.4 MHz) when the scheduler starts, that same
reload takes about 119 ms of wallclock per tick instead of 1 ms, so a
half-second sleep stretches to about a minute and the LED looks frozen in any
reasonable observation window. A wrong clock here reads as a dead board, not as
a slow one.

`src/main.zig` exports `SysTick_Handler`, `PendSV_Handler`, and `SVC_Handler`
via `Port.exportHandlers()`, displacing the weak aliases in the board layer's
vector table automatically.

LED1 / LED2 are P600 / P303 per EK-RA8D2 v1 UM Table 24 p 31.
