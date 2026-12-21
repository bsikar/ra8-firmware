//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root of the `fw_arch_armv8m` Armv8-M backend archive.
//!
//! Composes the portable `arch/arch.h` MUST contract (`arch_abi`) with the
//! Armv8-M CPU-core primitives (`scb_abi`, `systick_abi`, `exception_abi`)
//! extracted from `libs/fw_core/` under RA8FW-300.

comptime {
    _ = @import("arch_unit");
    _ = @import("scb_unit");
    _ = @import("systick_unit");
    _ = @import("exception_unit");
}
