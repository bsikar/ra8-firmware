//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_ble_host` — First-party freestanding Zig BLE host stack
//! (HCI/H4, L2CAP, ATT, GATT, GAP, SMP LE Secure Connections).
//! Zero heap allocation; hardware-agnostic; Cortex-M85 & host tested.

pub const types = @import("types.zig");
pub const hci = @import("hci.zig");
pub const l2cap = @import("l2cap.zig");
pub const att = @import("att.zig");
pub const gatt = @import("gatt.zig");
pub const gap = @import("gap.zig");
pub const smp_crypto = @import("smp_crypto.zig");
pub const smp = @import("smp.zig");
pub const host = @import("host.zig");
pub const sim = @import("sim.zig");

// --- tests ---

test {
    _ = hci;
    _ = l2cap;
    _ = gap;
    _ = smp;
}
