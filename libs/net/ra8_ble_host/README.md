# ra8_ble_host

First-party freestanding Bluetooth Low Energy (Core v5.3/v5.4) host stack
(`RA8FW-1634`, `RA8FW-1743..1749`). See [`libs/README.md`](../../README.md) for
build/test conventions.

## Modules

- `src/types.zig`, `src/hci.zig`, `src/l2cap.zig` -- Core BLE types, H4 framing, HCI commands/events/ACL flow control, L2CAP signaling and Credit-Based CoC.
- `src/att.zig`, `src/att_pipeline.zig`, `src/gatt.zig`, `src/gatt_table.zig`, `src/gatt_client.zig` -- ATT PDU codec (long/signed writes), pipelined notifications/indications, static GATT server/builder, and paginated GATT client discovery.
- `src/gap.zig`, `src/smp_crypto.zig`, `src/bond_store.zig`, `src/smp.zig`, `src/privacy.zig` -- Dual-role GAP, BLE crypto toolbox, CRC-32 bond persistence, LESC pairing, and RPA privacy rotation.
- `src/host.zig`, `src/sim.zig` -- Unified zero-heap `Host` + `fw_c6link`/`ra8_c6proto` H4 adapter and deterministic loopback / 3-node virtual HCI controllers.

## ESP32-C6 on EK-RA8D2 BLE HIL Checklist (`RA8FW-1749`)

> **Status: PENDING PHYSICAL HARDWARE.** Host/virtual `ra8_c6proto` SPI-HCI
> bridge tests pass (`src/ble_hci_c6link.zig`, `c6proto_bridge_tests`); live ESP32-C6 RF HIL on
> EK-RA8D2 (`star-hil`) remains pending physical bench execution.

- [ ] SPI link + `ESP_PRIV_EVENT_INIT` + `Req_FeatureControl(BT_INIT, BT_ENABLE)`
- [ ] HCI sync sequence (`HCI_Reset` through `LE_Read_Local_Supported_Features`)
- [ ] Advertising, GATT discovery, and ATT MTU exchange (`>= 185` B)
- [ ] LESC Numeric Comparison / Passkey pairing + flash bond persistence & reconnect
- [ ] Long/signed writes (`0xD2`), pipelined notifications, and serialized indications
- [ ] Dual-role concurrent Peripheral + Central connections and RPA rotation
- [ ] 30-minute RF soak with Wi-Fi coexistence over `ra8_c6proto`
