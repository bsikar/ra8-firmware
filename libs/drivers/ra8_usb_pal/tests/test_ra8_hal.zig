//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig host test double for `ra8_hal` used by `ra8_usb_pal` unit tests.

pub const EventFn = *const fn (ctx: ?*anyopaque, speed: u8, status_mask: u16) void;
pub const DeviceInitFn = *const fn (u8) u16;
pub const DeviceDeinitFn = *const fn (u8) u16;
pub const DeviceAttachFn = *const fn (u8, bool) u16;
pub const AttachHandlerFn = *const fn (u8, ?EventFn, ?*anyopaque) void;

pub var on_device_init: ?DeviceInitFn = null;
pub var on_device_deinit: ?DeviceDeinitFn = null;
pub var on_device_attach: ?DeviceAttachFn = null;
pub var on_attach_handler: ?AttachHandlerFn = null;

pub const usb = struct {
    pub const device = struct {
        pub fn init(speed: u8) u16 {
            if (on_device_init) |cb| return cb(speed);
            return 0;
        }
        pub fn deinit(speed: u8) u16 {
            if (on_device_deinit) |cb| return cb(speed);
            return 0;
        }
        pub fn attach(speed: u8, en: bool) u16 {
            if (on_device_attach) |cb| return cb(speed, en);
            return 0;
        }
    };

    pub fn attachHandler(speed: u8, handler: ?EventFn, ctx: ?*anyopaque) void {
        if (on_attach_handler) |cb| cb(speed, handler, ctx);
    }
};
