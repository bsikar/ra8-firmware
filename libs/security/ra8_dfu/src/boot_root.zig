//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for everything except the USB host driver.
//!
//! `root.zig` carries every membrane and is what an ARM app links: there the
//! host driver's `ra8_usb_host_*` seam is resolved by `ra8_hal`. Off target
//! that seam has no implementation, so the host suites
//! (the DFU boot/launch/program host tests) import this root instead: the boot, launch and
//! program exports, whose only externs the host HAL already provides.

pub const program = @import("compat_exports.zig").boot_program;

comptime {
    _ = @import("dfu_boot");
    _ = @import("launch");
    _ = @import("program");
    _ = @import("boot_state");
}
