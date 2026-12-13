// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Combined target archive unit exporting `ble_hci_ra8_ble`, `nimble_npl_threadx`,
//! and `nimble_port_alloc` symbols for CMake target builds.

comptime {
    _ = @import("ble_hci_ra8_ble.zig");
    _ = @import("nimble_npl_threadx.zig");
    _ = @import("nimble_port_alloc.zig");
}
