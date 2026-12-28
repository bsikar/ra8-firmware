//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root of the `fw_arch_armv8m` Armv8-M backend archive.
//!
//! Composes the Armv8-M CPU-core primitives (`scb_abi`, `systick_abi`,
//! `exception_abi`) extracted from `libs/core/fw_core/` under RA8FW-300.

pub const scb = @import("scb_unit");
pub const systick = @import("systick_unit");
pub const exception = @import("exception_unit");

comptime {
    _ = scb;
    _ = systick;
    _ = exception;
}
