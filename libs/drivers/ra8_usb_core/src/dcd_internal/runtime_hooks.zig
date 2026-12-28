//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Direct Zig bridge from the RA8 USB DCD to `ra8_usb_core_runtime` in
//! production builds, with lightweight Zig hooks under unit tests.

const builtin = @import("builtin");
const ux = @import("usb_types");

pub const Hooks = struct {
    slave: ?*ux.UxSystemSlave = null,
    system_initialize: ?*const fn (?*anyopaque, usize, ?*anyopaque, usize) u32 = null,
    error_callback_register: ?*const fn (?*const fn (u32, u32, u32) callconv(.c) void) void = null,
    device_stack_initialize: ?*const fn (
        ?[*]u8,
        usize,
        ?[*]u8,
        usize,
        ?[*]u8,
        usize,
        ?[*]u8,
        usize,
        ?*const fn (usize) callconv(.c) u32,
    ) u32 = null,
    device_stack_class_register: ?*const fn (?[*:0]u8, ?ux.ClassEntryFn, usize, usize, ?*anyopaque) u32 = null,
    device_stack_disconnect: ?*const fn () u32 = null,
    device_stack_control_request_process: ?*const fn (?*ux.UxSlaveTransfer) u32 = null,
};

pub var hooks: Hooks = .{};

pub fn slave() ?*ux.UxSystemSlave {
    if (builtin.is_test) return hooks.slave;
    return @import("ra8_usb_core_runtime").system.slave();
}

pub fn systemInitialize(
    regular_pool: ?*anyopaque,
    regular_size: usize,
    cache_safe_pool: ?*anyopaque,
    cache_safe_size: usize,
) u32 {
    if (builtin.is_test) {
        if (hooks.system_initialize) |f| return f(regular_pool, regular_size, cache_safe_pool, cache_safe_size);
        return ux.UX_ERROR;
    }
    return @import("ra8_usb_core_runtime").system._ux_system_initialize(regular_pool, regular_size, cache_safe_pool, cache_safe_size);
}

pub fn errorCallbackRegister(cb: ?*const fn (u32, u32, u32) callconv(.c) void) void {
    if (builtin.is_test) {
        if (hooks.error_callback_register) |f| f(cb);
        return;
    }
    @import("ra8_usb_core_runtime").system._ux_utility_error_callback_register(cb);
}

pub fn deviceStackInitialize(
    hs_fw: ?[*]u8,
    hs_len: usize,
    fs_fw: ?[*]u8,
    fs_len: usize,
    str_fw: ?[*]u8,
    str_len: usize,
    lang_fw: ?[*]u8,
    lang_len: usize,
    change_cb: ?*const fn (usize) callconv(.c) u32,
) u32 {
    if (builtin.is_test) {
        if (hooks.device_stack_initialize) |f| {
            return f(hs_fw, hs_len, fs_fw, fs_len, str_fw, str_len, lang_fw, lang_len, change_cb);
        }
        return ux.UX_ERROR;
    }
    return @import("ra8_usb_core_runtime").device._ux_device_stack_initialize(
        hs_fw,
        hs_len,
        fs_fw,
        fs_len,
        str_fw,
        str_len,
        lang_fw,
        lang_len,
        change_cb,
    );
}

pub fn deviceStackClassRegister(
    class_name: ?[*:0]u8,
    class_entry_fn: ?ux.ClassEntryFn,
    configuration_number: usize,
    interface_number: usize,
    parameter: ?*anyopaque,
) u32 {
    if (builtin.is_test) {
        if (hooks.device_stack_class_register) |f| {
            return f(class_name, class_entry_fn, configuration_number, interface_number, parameter);
        }
        return ux.UX_ERROR;
    }
    return @import("ra8_usb_core_runtime").device._ux_device_stack_class_register(
        class_name,
        class_entry_fn,
        configuration_number,
        interface_number,
        parameter,
    );
}

pub fn deviceStackDisconnect() u32 {
    if (builtin.is_test) {
        if (hooks.device_stack_disconnect) |f| return f();
        return ux.UX_SUCCESS;
    }
    return @import("ra8_usb_core_runtime").device._ux_device_stack_disconnect();
}

pub fn deviceStackControlRequestProcess(transfer_request: ?*ux.UxSlaveTransfer) u32 {
    if (builtin.is_test) {
        if (hooks.device_stack_control_request_process) |f| return f(transfer_request);
        return ux.UX_SUCCESS;
    }
    return @import("ra8_usb_core_runtime").device._ux_device_stack_control_request_process(transfer_request);
}
