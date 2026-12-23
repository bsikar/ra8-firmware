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

pub const speed_fs: u8 = 0;
pub const speed_hs: u8 = 1;

pub const ep_dir_out: u8 = 0;
pub const ep_dir_in: u8 = 1;

pub const ep_type_control: u8 = 0;
pub const ep_type_iso: u8 = 1;
pub const ep_type_bulk: u8 = 2;
pub const ep_type_intr: u8 = 3;

pub const abi = struct {
    pub extern fn ra8_usb_pal_init(speed: u8) callconv(.c) Err;
    pub extern fn ra8_usb_pal_ep_open(ep_addr: u8, dir: u8, ep_type: u8, max_packet: u16) callconv(.c) Err;
    pub extern fn ra8_usb_pal_ep_recv(ep_addr: u8, out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) Err;
    pub extern fn ra8_usb_pal_deinit() callconv(.c) Err;
    pub extern fn ra8_usb_pal_attach(attached: u8) callconv(.c) Err;
    pub extern fn ra8_usb_pal_get_state(out_state: ?*u8) callconv(.c) Err;
    pub extern fn ra8_usb_pal_ep_send(ep_addr: u8, data: ?[*]const u8, len: u16) callconv(.c) Err;
    pub extern fn ra8_usb_pal_set_event_handler(handler: ?*const anyopaque, ctx: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_usb_device_compose(cfg: ?*const anyopaque, fw: ?*anyopaque) callconv(.c) Err;
    pub extern fn ra8_usb_device_open(cfg: ?*const anyopaque) callconv(.c) Err;
};
