//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root of the `ra8_arch` Armv8-M backend archive.
//!
//! Composes the portable `arch/arch.h` MUST contract (`arch_abi`) with the
//! Armv8-M CPU-core primitives (`scb_abi`, `systick_abi`, `exception_abi`)
//! extracted from `libs/ra8_core/` under RA8FW-300.

comptime {
    _ = @import("arch_abi");
    _ = @import("scb_abi");
    _ = @import("systick_abi");
    _ = @import("exception_abi");
}
