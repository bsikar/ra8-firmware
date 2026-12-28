//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module root for `fw_ov5640`.

pub const core = @import("internal/root.zig");
pub const driver = @import("ov5640.zig");
pub const binder = @import("ov5640_bind.zig");
pub const framing = @import("internal/i2c_bind.zig");

pub const JpegStatus = core.JpegStatus;
pub const Device = driver.Device;
pub const Bus = driver.Bus;
pub const I2cCtx = binder.I2cCtx;
pub const BusOps = binder.BusOps;
pub const DelayFn = driver.DelayFn;

pub const init = driver.fw_ov5640_init;
pub const readReg = driver.fw_ov5640_read_reg;
pub const writeReg = driver.fw_ov5640_write_reg;
pub const probe = driver.fw_ov5640_probe;
pub const configure = driver.fw_ov5640_configure;
pub const setJpegQuantizationScale = driver.fw_ov5640_set_jpeg_quantization_scale;
pub const jpegStatusGet = driver.fw_ov5640_jpeg_status_get;
pub const streamSet = driver.fw_ov5640_stream_set;
pub const bindI2c = binder.fw_ov5640_bind_i2c;

pub const abi = struct {
    pub fn fw_ov5640_probe(dev: ?*anyopaque, out_id: ?*u16) u16 {
        return driver.fw_ov5640_probe(@ptrCast(@alignCast(dev)), out_id);
    }
    pub fn fw_ov5640_configure(dev: ?*anyopaque, mode: u8) u16 {
        return driver.fw_ov5640_configure(@ptrCast(@alignCast(dev)), mode);
    }
};

comptime {
    if (!@import("builtin").is_test) {
        _ = @import("compat_exports.zig");
    }
}

test "fw_ov5640 facade exposes JpegStatus matching internal core" {
    const testing = @import("std").testing;
    try testing.expectEqual(@sizeOf(core.JpegStatus), @sizeOf(JpegStatus));
}
