//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary Wave 1 C-ABI bridge exports for `fw_ov5640`.
//! Delete once `libs/hal/ra8_hal/src/camera_ov5640_open.zig` switches its
//! `extern fn fw_ov5640_{probe,configure}` calls to direct `@import("fw_ov5640")`.

const driver = @import("ov5640.zig");

pub export fn fw_ov5640_probe(dev: ?*driver.Device, out_id: ?*u16) callconv(.c) u16 {
    return driver.fw_ov5640_probe(dev, out_id);
}

pub export fn fw_ov5640_configure(dev: ?*driver.Device, mode: u8) callconv(.c) u16 {
    return driver.fw_ov5640_configure(dev, mode);
}
