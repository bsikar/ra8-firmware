//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_ble_host` -- First-party freestanding Zig BLE host stack
//! (HCI/H4, L2CAP, ATT, GATT, GAP, SMP LE Secure Connections, Privacy/RPA)
//! plus unified pure-Zig NimBLE runtime, NPL, and HCI transport adapters.
//! Zero heap allocation; hardware-agnostic; Cortex-M85 & host tested.

pub const types = @import("types.zig");
pub const hci = @import("hci.zig");
pub const l2cap = @import("l2cap.zig");
pub const att = @import("att.zig");
pub const att_pipeline = @import("att_pipeline.zig");
pub const gatt = @import("gatt.zig");
pub const gatt_table = @import("gatt_table.zig");
pub const gatt_client = @import("gatt_client.zig");
pub const gap = @import("gap.zig");
pub const smp_crypto = @import("smp_crypto.zig");
pub const bond_store = @import("bond_store.zig");
pub const smp = @import("smp.zig");
pub const privacy = @import("privacy.zig");
pub const host = @import("host.zig");
pub const sim = @import("sim.zig");

pub const nimble_abi = @import("nimble_abi_types.zig");
pub const npl = @import("nimble_npl_threadx.zig");
pub const port_alloc = @import("nimble_port_alloc.zig");
pub const runtime = @import("runtime.zig");
pub const hci_ra8_ble = @import("ble_hci_ra8_ble.zig");
pub const hci_c6link = @import("ble_hci_c6link.zig");

test {
    _ = hci;
    _ = l2cap;
    _ = att;
    _ = att_pipeline;
    _ = gatt_table;
    _ = gatt_client;
    _ = gap;
    _ = smp_crypto;
    _ = bond_store;
    _ = smp;
    _ = privacy;
}
