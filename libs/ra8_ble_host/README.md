# `ra8_ble_host` — First-Party Freestanding Zig BLE Host Stack

Hardware-agnostic, zero-heap-allocation Bluetooth Low Energy (Core v5.3/v5.4)
host stack written in pure Zig 0.17.0 (`RA8FW-1634`, `RA8FW-1743`..`1749`).

## Architecture

- `src/types.zig` — Core BLE types (`BdAddr`, `Uuid`, `BleError`, `FixedQueue`, `StaticBuf`, transport/RNG traits).
- `src/hci.zig` — H4 UART framing, HCI Command/Event/ACL codecs (including `LE_Connection_Update`), ACL fragmentation/reassembly, LE credit flow control.
- `src/l2cap.zig` — L2CAP basic framing, fixed LE CIDs (`0x0004` ATT, `0x0005` Signaling, `0x0006` SMP), role-checked LE Signaling (`Connection Parameter Update Req/Rsp`) & Credit-Based CoC channels.
- `src/att.zig` — ATT PDU codec with strict MTU/bounds validation, `ATT_SIGNED_WRITE_CMD` (`0xD2`), and `Prepare/Execute Write`.
- `src/att_pipeline.zig` — Zero-heap ATT Prepare/Execute Write queue & per-connection pipelined Notification / serialized Indication TX queue.
- `src/gatt.zig` — Static GATT attribute database (GAP/GATT/BAS + custom/secondary/included services, CCCD per-connection table) & ATT/GATT Server engine.
- `src/gatt_table.zig` — Declarative zero-heap GATT Server table builder with atomic rollback on overflow.
- `src/gatt_client.zig` — GATT Client PDU builders/parsers & full multi-step paginated Discovery state machine (16-bit & 128-bit services, characteristics, CCCDs, custom descriptors).
- `src/gap.zig` — AD/Scan-Response builder & parser, controller sync sequence, advertising, scanning, dual-role multi-connection state machine, connection parameter updates, and safe random address updates.
- `src/smp_crypto.zig` — BLE Cryptographic Toolbox (`ah`, `f4`, `f5`, `f6`, `g2`, `h6`, `h7`, ATT data signing CMAC, AES-128, P-256 ECDH) over Zig `std.crypto`.
- `src/bond_store.zig` — Static zero-heap Bonding Store (LTK, IRK, identity address, CSRK, monotonic signing counters, RPA resolution lookup, CRC-32 binary serialization for non-volatile persistence).
- `src/smp.zig` — SMP PDU codec (including IRK/IdentityAddr/CSRK key distribution and Security Request) and LESC initiator/responder pairing state machine (Just Works, Numeric Comparison, Passkey Entry).
- `src/privacy.zig` — LE Privacy Resolvable Private Address (RPA) generator, constant-time IRK resolver, and periodic rotation scheduler (`TGAP(private_addr_int)`).
- `src/host.zig` — Unified zero-heap `Host` orchestrator + `ra8_ble`/`fw_c6link` H4 transport adapter.
- `src/sim.zig` — Deterministic two-peer `Loopback` (with fault injection) and 3-node `DualRoleHub` virtual HCI controllers.

## Build & Test

```sh
zig build test -j1
zig build check-freestanding -j1
```

## ESP32-C6 on EK-RA8D2 BLE HIL Verification Checklist (`RA8FW-1749`)

> **Status: PENDING PHYSICAL HARDWARE**
> Host/virtual `ra8_c6proto` SPI-framed HCI bridge testing is automated and passing
> in `tests/c6proto_bridge_test.zig`. Live physical ESP32-C6 co-processor HIL on
> EK-RA8D2 has **not** yet been executed and remains pending physical hardware bench
> availability (`star-hil`, SEGGER J-Link + EK-RA8D2 + ESP32-C6 SPI header).

### Prerequisites

- [ ] EK-RA8D2 board connected to `star-hil` over J-Link (`SWD`) with ESP32-C6 co-processor powered and wired on SPI + `HANDSHAKE` + `DATA_READY` + `RESET` GPIOs.
- [ ] ESP32-C6 running pinned `esp-hosted-mcu` firmware with BLE HCI over SPI (`IfType.hci = 4`, H4 octet 11) enabled.
- [ ] Secondary BLE peer (phone or Nordic/Linux BlueZ central/peripheral) within RF range.

### Physical HIL Procedure

1. [ ] **SPI Link & BT Bring-Up**: Boot EK-RA8D2 firmware; verify `ESP_PRIV_EVENT_INIT` capabilities frame received, `Req_FeatureControl(BT_INIT, BT_ENABLE)` succeeds, and `ble_hci_c6link_init` binds transport without handshake timeout.
2. [ ] **HCI Controller Sync**: Verify `HCI_Reset` -> `Read_Local_Version` -> `Read_BD_ADDR` -> `LE_Set_Event_Mask` -> `LE_Read_Buffer_Size` -> `LE_Read_Local_Supported_Features` complete with non-zero BD_ADDR and valid LE ACL buffer credits.
3. [ ] **Advertising & Discovery**: Enable advertising (`EK-RA8D2` + BAS `0x180F`); verify peer scanner detects advertisement and completes full GATT Service/Characteristic/Descriptor discovery & ATT MTU exchange (`>= 185` bytes).
4. [ ] **LESC Pairing & Bonding Persistence**: Pair via LESC Numeric Comparison and Passkey Entry; confirm matching 6-digit display, encrypted link (`Encryption_Change` status 0x00, level 4), bond serialization to flash, reboot/reconnect, and direct `encryptWithBond` re-encryption without re-pairing.
5. [ ] **ATT Long/Signed Writes & Streaming**: Execute multi-chunk Prepare/Execute Long Write, Authenticated Signed Write (`0xD2`, verify replay rejection), and sustained pipelined Notifications + serialized Indications under real RF link latency.
6. [ ] **Dual-Role & RPA Privacy Rotation**: Hold concurrent Peripheral + Central connections, complete Peripheral-initiated L2CAP and Central-initiated HCI Connection Parameter Updates, and verify periodic RPA rotation resolves via stored peer IRK.
7. [ ] **Soak & Fault Recovery**: Run 30-minute RF soak with intentional peer disconnects and Wi-Fi co-existence traffic over `ra8_c6proto`; confirm zero leaked connections/CCCDs/buffers and automatic advertising recovery.
