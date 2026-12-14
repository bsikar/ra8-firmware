//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Paired pure Zig client verifying `ra8_box` Zig C ABI vectors on EK-RA8D2.

const firmware = @import("firmware.zig");

comptime {
    _ = firmware.target_entry;
}
