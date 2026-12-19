//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_ble_host` — First-party freestanding Zig BLE host stack
//! (HCI/H4, L2CAP, ATT, GATT, GAP, SMP LE Secure Connections, Privacy/RPA).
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

// --- tests ---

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
