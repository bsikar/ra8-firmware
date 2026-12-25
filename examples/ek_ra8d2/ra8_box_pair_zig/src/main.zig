//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Paired pure Zig client verifying `fw_box` Zig C ABI vectors on EK-RA8D2.

const firmware = @import("firmware.zig");

pub const main = firmware.target_entry.main;
comptime {
    _ = firmware.target_entry;
}
