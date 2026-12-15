//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exports the Eclipse USBX C-ABI compatibility symbols backed by `ra8_usb_core`.

pub const types = @import("ux_compat_types.zig");
pub const system = @import("ux_compat_system.zig");
pub const device = @import("ux_compat_device.zig");
pub const cdc_hid = @import("ux_compat_cdc_hid.zig");
pub const dfu = @import("ux_compat_dfu.zig");
pub const msc = @import("ux_compat_msc.zig");

comptime {
    _ = types;
    _ = system;
    _ = device;
    _ = cdc_hid;
    _ = dfu;
    _ = msc;
}
