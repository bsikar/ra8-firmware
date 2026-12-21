//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exports the Eclipse USBX C-ABI compatibility symbols backed by `ra8_usb_core`.

pub const types = @import("usb_types");
pub const system = @import("usb_system.zig");
pub const device = @import("usb_device.zig");
pub const cdc_hid = @import("usb_cdc_hid.zig");
pub const dfu = @import("usb_dfu.zig");
pub const msc = @import("usb_msc.zig");

comptime {
    _ = types;
    _ = system;
    _ = device;
    _ = cdc_hid;
    _ = dfu;
    _ = msc;
}
