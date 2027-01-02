//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Direct Zig bridge from the RA8 USB DCD to `ra8_usb_core_runtime` in
//! production builds, with lightweight Zig hooks under unit tests.

const builtin = @import("builtin");
const usb_types = @import("usb_types");

pub const Hooks = struct {
    device_system: ?*usb_types.DeviceSystem = null,
    system_initialize: ?*const fn (?*anyopaque, usize, ?*anyopaque, usize) u32 = null,
    error_callback_register: ?*const fn (?*const fn (u32, u32, u32) void) void = null,
    device_stack_initialize: ?*const fn (
        ?[*]u8,
        usize,
        ?[*]u8,
        usize,
        ?[*]u8,
        usize,
        ?[*]u8,
        usize,
        ?*const fn (usize) u32,
    ) u32 = null,
    device_stack_class_register: ?*const fn (?[*:0]u8, ?usb_types.ClassEntryFn, usize, usize, ?*anyopaque) u32 = null,
    device_stack_disconnect: ?*const fn () u32 = null,
    device_stack_control_request_process: ?*const fn (?*usb_types.Transfer) u32 = null,
};

pub var hooks: Hooks = .{};

pub fn deviceSystem() ?*usb_types.DeviceSystem {
    if (builtin.is_test) return hooks.device_system;
    return @import("ra8_usb_core_runtime").system.deviceSystem();
}

pub fn systemInitialize(
    regular_pool: ?*anyopaque,
    regular_size: usize,
    cache_safe_pool: ?*anyopaque,
    cache_safe_size: usize,
) u32 {
    if (builtin.is_test) {
        if (hooks.system_initialize) |f| return f(regular_pool, regular_size, cache_safe_pool, cache_safe_size);
        return usb_types.status_error;
    }
    return @import("ra8_usb_core_runtime").system.init(regular_pool, regular_size, cache_safe_pool, cache_safe_size);
}

pub fn errorCallbackRegister(cb: ?*const fn (u32, u32, u32) void) void {
    if (builtin.is_test) {
        if (hooks.error_callback_register) |f| f(cb);
        return;
    }
    @import("ra8_usb_core_runtime").system.registerErrorCallback(cb);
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
    change_cb: ?*const fn (usize) u32,
) u32 {
    if (builtin.is_test) {
        if (hooks.device_stack_initialize) |f| {
            return f(hs_fw, hs_len, fs_fw, fs_len, str_fw, str_len, lang_fw, lang_len, change_cb);
        }
        return usb_types.status_error;
    }
    return @import("ra8_usb_core_runtime").device.init(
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
    class_entry_fn: ?usb_types.ClassEntryFn,
    configuration_number: usize,
    interface_number: usize,
    parameter: ?*anyopaque,
) u32 {
    if (builtin.is_test) {
        if (hooks.device_stack_class_register) |f| {
            return f(class_name, class_entry_fn, configuration_number, interface_number, parameter);
        }
        return usb_types.status_error;
    }
    return @import("ra8_usb_core_runtime").device.registerClass(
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
        return usb_types.status_ok;
    }
    return @import("ra8_usb_core_runtime").device.disconnect();
}

pub fn deviceStackControlRequestProcess(transfer_request: ?*usb_types.Transfer) u32 {
    if (builtin.is_test) {
        if (hooks.device_stack_control_request_process) |f| return f(transfer_request);
        return usb_types.status_ok;
    }
    return @import("ra8_usb_core_runtime").device.processControlRequest(transfer_request);
}
