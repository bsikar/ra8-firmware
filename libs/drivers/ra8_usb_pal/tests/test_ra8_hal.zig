//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host test double for `ra8_hal` used by `ra8_usb_pal` unit tests.

pub const abi = struct {
    pub const DeviceInitFn = *const fn (u8) u16;
    pub const DeviceDeinitFn = *const fn (u8) u16;
    pub const DeviceAttachFn = *const fn (u8, bool) u16;
    pub const AttachHandlerFn = *const fn (u8, ?*const anyopaque, ?*anyopaque) void;

    pub var on_device_init: ?DeviceInitFn = null;
    pub var on_device_deinit: ?DeviceDeinitFn = null;
    pub var on_device_attach: ?DeviceAttachFn = null;
    pub var on_attach_handler: ?AttachHandlerFn = null;

    pub fn ra8_usb_device_init(speed: u8) u16 {
        if (on_device_init) |cb| return cb(speed);
        return 0;
    }

    pub fn ra8_usb_device_deinit(speed: u8) u16 {
        if (on_device_deinit) |cb| return cb(speed);
        return 0;
    }

    pub fn ra8_usb_device_attach(speed: u8, attached: bool) u16 {
        if (on_device_attach) |cb| return cb(speed, attached);
        return 0;
    }

    pub fn ra8_usb_attach_handler(speed: u8, fn_ptr: anytype, ctx: ?*anyopaque) void {
        if (on_attach_handler) |cb| {
            const raw: ?*const anyopaque = if (fn_ptr) |p| @ptrCast(p) else null;
            cb(speed, raw, ctx);
        }
    }
};
