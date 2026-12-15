# `ra8_ble_host` — First-Party Freestanding Zig BLE Host Stack

Hardware-agnostic, zero-heap-allocation Bluetooth Low Energy (Core v5.3/v5.4)
host stack written in Zig 0.17.0 to retire Apache NimBLE on RA8 targets
(`RA8FW-1634`).

## Architecture

- `src/types.zig` — Core BLE types (`BdAddr`, `Uuid`, `BleError`, `FixedQueue`, transport/RNG traits).
- `src/hci.zig` — H4 UART framing, HCI Command/Event/ACL codecs, ACL fragmentation/reassembly, LE credit flow control.
- `src/l2cap.zig` — L2CAP basic framing, fixed LE CIDs (`0x0004` ATT, `0x0005` Signaling, `0x0006` SMP), LE Signaling & Credit-Based CoC channels.
- `src/att.zig` — ATT PDU codec with strict MTU and bounds validation.
- `src/gatt.zig` — Static GATT attribute database (GAP/GATT/BAS + custom services, CCCD per-connection table), ATT/GATT server & client.
- `src/gap.zig` — AD/Scan-Response builder & parser, controller sync sequence, advertising, scanning, multi-connection state machine.
- `src/smp_crypto.zig` — BLE Cryptographic Toolbox (`f4`, `f5`, `f6`, `g2`, `h6`, `h7`, AES-CMAC, P-256 ECDH) over Zig `std.crypto`.
- `src/smp.zig` — SMP PDU codec and LE Secure Connections (LESC) initiator/responder pairing state machine + static bond store.
- `src/host.zig` — Unified zero-heap `Host` orchestrator + `ra8_ble`/`fw_c6link` H4 transport adapter.
- `src/sim.zig` — Deterministic dual-peer simulated HCI controller loopback for host testing.

## Build & Test

```sh
zig build test
zig build check-freestanding
```
