//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root of the GENERAL fw_core archive: the ported TUs that export ordinary
//! `ra8_*` names and so collide with nothing a host test already links.
//!
//! The freestanding primitives are deliberately NOT here; they are their own
//! archive (`src/freestanding_root.zig`) because they export bare libc names.
//! Referencing each membrane is what pulls its exports into the archive.

comptime {
    _ = @import("pin_validator_unit");
    _ = @import("time_interface_systick_unit");
    _ = @import("time_unit");
    _ = @import("log_unit");
    _ = @import("decomp_unit");
    _ = @import("crashlog_unit");
    _ = @import("error_sink");
    _ = @import("infrastructure_unit");
    _ = @import("sbrk_trap_unit");
    _ = @import("boot_region_unit");
    _ = @import("secure_unit");
}
