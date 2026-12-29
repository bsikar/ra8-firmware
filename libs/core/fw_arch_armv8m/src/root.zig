//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig root of the `fw_arch_armv8m` Armv8-M backend (`scb`, `systick`,
//! `exception`). Only permanent ARMv8-M ISR exception entry points and
//! debugger SRAM snapshot symbols are exported by `exception`.

pub const scb = @import("scb_unit");
pub const systick = @import("systick_unit");
pub const exception = @import("exception_unit");
