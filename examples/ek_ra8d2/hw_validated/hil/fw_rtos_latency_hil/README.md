# `fw_rtos_latency_hil`

EK-RA8D2 (`R7KA8D2KF_CPU0`, 1 GHz, `001086567198`) Cortex-M85 `DWT->CYCCNT`
characterization of `fw_rtos` (`RA8FW-1756`).

## Live Silicon Result (2026-12-19)

| Metric | min | p50 | p95 | p99 | max | mean (cycles) |
|---|---:|---:|---:|---:|---:|---:|
| `context_switch` | 121 | 121 | 121 | 286 | 286 | 123 |
| `mpu_module_switch` | 628 | 628 | 643 | 1231 | 1231 | 640 |
| `mutex_uncontended` | 190 | 190 | 190 | 918 | 918 | 201 |
| `mutex_pi_boost_unwind` | 982 | 982 | 993 | 1767 | 1767 | 995 |
| `isr_sem_wakeup` | 206 | 206 | 212 | 420 | 420 | 210 |
| `systick_wheel` | 55 | 55 | 68 | 527 | 527 | 66 |
| `ipc_ring_roundtrip` | 40 | 40 | 84 | 130 | 130 | 44 |
