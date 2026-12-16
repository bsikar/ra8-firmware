//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_usb_pal` (zero `export fn` emissions).

pub const Err = u16;

pub const device_port_fs: u8 = 0;
pub const device_port_hs: u8 = 1;

pub const ErrorCb = *const fn (system_level: u32, system_context: u32, error_code: u32) callconv(.c) void;
pub const ClassEntryFn = *const fn (command: ?*anyopaque) callconv(.c) u32;

pub const ClassDriver = extern struct {
    name: ?[*:0]const u8 = null,
    entry: ?ClassEntryFn = null,
};

pub const StackOps = extern struct {
    system_init: ?*const fn (pool: ?*anyopaque, pool_bytes: u32) callconv(.c) Err = null,
    error_cb_register: ?*const fn (error_cb: ?ErrorCb) callconv(.c) Err = null,
    device_stack_init: ?*const fn (
        hs_device_fw: ?[*]u8,
        hs_device_fw_len: u32,
        fs_device_fw: ?[*]u8,
        fs_device_fw_len: u32,
        strings_fw: ?[*]u8,
        strings_fw_len: u32,
        langid_fw: ?[*]u8,
        langid_fw_len: u32,
    ) callconv(.c) Err = null,
    class_register: ?*const fn (
        class_name: [*:0]const u8,
        class_entry: ClassEntryFn,
        configuration: u8,
        interface: u8,
        class_param: ?*anyopaque,
    ) callconv(.c) Err = null,
    dcd_open: ?*const fn (port: u8) callconv(.c) Err = null,
};
