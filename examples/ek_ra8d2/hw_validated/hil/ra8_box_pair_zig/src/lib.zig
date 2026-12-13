//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Zig freestanding client of the `ra8_box` Zig C ABI (`libs/ra8_box/inc/ra8_box.h`),
//! exercising the shared behavior vectors in `tests/zig_abi_pairs/ra8_box_pair/vectors.json`.

const builtin = @import("builtin");

pub const ffi = @import("ffi.zig");
pub const vectors = @import("vectors.zig");
pub const firmware = @import("firmware.zig");

comptime {
    if (builtin.os.tag == .freestanding) {
        _ = firmware.target_entry;
    }
}
