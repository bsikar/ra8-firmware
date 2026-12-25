# rtos_stkof

`fw_rtos` on CPU0 (Cortex-M85) with one thread that overflows its stack on
purpose. It's the firmware image behind the emulator's RTOS stack-limit
check, and the first example with a Zig entry instead of a
C `main`.

## What it does

1. `main` brings up the clocks and the SCI8 console, prints `stkof: start`
   and enters `fw_rtos`.
2. `main` initializes the `fw_rtos` kernel and creates one
   thread with a 1 KiB stack.
3. The thread recurses well past that stack. The port has PSPLIM set to the
   stack start, so the first push below it raises a UsageFault with
   UFSR.STKOF.
4. The image's `UsageFault_Handler` catches UFSR.STKOF and branches into
   `ra8_rtos_on_stkof`, which reports the caught overflow. Any other
   UsageFault still goes to the board's fault reporter.

## Expected console

```
stkof: start
stkof: thread=overflow caught
stkof: PASS
```

If the recursion returns without a fault, the thread prints `stkof: FAIL`
instead. The image parks after its verdict either way.

## Build

`zig build arm` builds it with the rest of the cross table. An app with a Zig entry exists only in the Zig graph.
