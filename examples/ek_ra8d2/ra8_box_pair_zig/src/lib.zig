//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig freestanding client of `libs/core/fw_box/src/`,
//! exercising the shared behavior vectors in `vectors.json`.

const builtin = @import("builtin");

pub const ffi = @import("ffi.zig");
pub const vectors = @import("example_helpers").box_vectors;
pub const firmware = @import("firmware.zig");

comptime {
    if (builtin.os.tag == .freestanding) {
        _ = firmware.target_entry;
    }
}
