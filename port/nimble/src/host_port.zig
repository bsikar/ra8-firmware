// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Combined host-test object unit exporting both `ble_hci_ra8_ble` and
//! `nimble_port_alloc` symbols in one archive member.

comptime {
    _ = @import("ble_hci_ra8_ble.zig");
    _ = @import("nimble_port_alloc.zig");
}
