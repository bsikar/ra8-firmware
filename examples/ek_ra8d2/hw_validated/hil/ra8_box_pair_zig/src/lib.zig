//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig freestanding client of the `fw_box` Zig C ABI (`libs/fw_box/inc/fw_box.h`),
//! exercising the shared behavior vectors in `vectors.json`.

const builtin = @import("builtin");

pub const ffi = @import("ffi.zig");
pub const vectors = @import("vectors.zig");
pub const firmware = @import("firmware.zig");

comptime {
    if (builtin.os.tag == .freestanding) {
        _ = firmware.target_entry;
    }
}
