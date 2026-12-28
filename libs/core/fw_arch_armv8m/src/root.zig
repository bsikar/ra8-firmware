//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root of the `fw_arch_armv8m` Armv8-M backend archive.
//!
//! Composes the Armv8-M CPU-core primitives (`scb_unit`, `systick_unit`,
//! `exception_unit`) extracted from `libs/core/fw_core/` under RA8FW-300,
//! plus temporary C-ABI compatibility exports isolated in `compat_exports.zig`.

pub const scb = @import("scb_unit");
pub const systick = @import("systick_unit");
pub const exception = @import("exception_unit");
const compat = @import("compat_exports.zig");

comptime {
    _ = scb;
    _ = systick;
    _ = exception;
    _ = compat.Export(scb, systick, exception);
}
