# if_stub

Minimal target-neutral proof binding implementing `libs/core/if` ports (`clock`,
`rng`, `gpio`, `uart`) to verify that portable `fw_*` libraries compile and
test cleanly without any Renesas/RA8 adapter (see
[`libs/README.md`](../README.md) and [`docs/PORTS.md`](../../docs/PORTS.md)):

| Member | Port | Behavior |
|---|---|---|
| `clock` | `fw_if_clock` | Fixed core/UART0/SPI0 profile; no-op gating; `not_found` for unknown IDs. |
| `rng` | `fw_if_rng` | Deterministic `(i + N) mod 256` fill pattern (never cryptographic entropy). |
| `gpio` | `fw_if_gpio` | 4-pin dense model (indices `0..3`); rejects writes to input pins. |
| `uart` | `fw_if_uart` | 2 lines (`0..1`, default `115200 8N1`); captures TX into rings and drains primed RX queues. |
