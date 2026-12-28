//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The slice of the vendored USBX device stack the DFU glue calls, declared
//! by hand from the pinned headers (ux_system.h, ux_device_stack.h,
//! ux_device_class_dfu.h). USBX itself stays C: it is on the permanent
//! list.
//!
//! The tree supplies no ux_user.h, so UX_DEVICE_CLASS_DFU_CUSTOM_REQUEST_ENABLE
//! is never defined and the parameter block has no custom-request hook.

/// UX_SUCCESS.
pub const success: u32 = 0;
pub const media_status_ok: usize = 0;
pub const media_status_error: usize = 2;
pub const notification_end_download: usize = 0x2;
pub const capability_can_download: usize = 0x01;
pub const capability_can_upload: usize = 0x02;

pub const Activate = *const fn (?*anyopaque) callconv(.c) void;
pub const Read = *const fn (?*anyopaque, usize, [*]u8, usize, *usize) callconv(.c) u32;
pub const Write = *const fn (?*anyopaque, usize, [*]u8, usize, *usize) callconv(.c) u32;
pub const GetStatus = *const fn (?*anyopaque, *usize) callconv(.c) u32;
pub const Notify = *const fn (?*anyopaque, usize) callconv(.c) u32;
pub const ClassEntry = *const fn (?*anyopaque) callconv(.c) u32;
pub const SlaveChange = *const fn (usize) callconv(.c) u32;

/// UX_SLAVE_CLASS_DFU_PARAMETER, matching `ra8_usb_core`'s `UxSlaveClassDfuParameter`.
pub const DfuParameter = extern struct {
    will_detach: usize,
    capabilities: usize,
    instance_activate: Activate,
    instance_deactivate: Activate,
    read: Read,
    write: Write,
    get_status: GetStatus,
    notify: Notify,
    framework: [*]u8,
    framework_length: usize,
};

comptime {
    if (@sizeOf(DfuParameter) != 10 * @sizeOf(usize)) @compileError("DfuParameter layout");
}

const builtin = @import("builtin");

const test_usbx_stubs = struct {
    extern fn _ux_system_initialize(
        regular_pool: ?*anyopaque,
        regular_size: usize,
        cache_safe_pool: ?*anyopaque,
        cache_safe_size: usize,
    ) callconv(.c) u32;

    extern fn _ux_device_stack_initialize(
        framework_high_speed: ?[*]u8,
        framework_high_speed_len: usize,
        framework_full_speed: ?[*]u8,
        framework_full_speed_len: usize,
        strings: ?[*]u8,
        strings_len: usize,
        langids: ?[*]u8,
        langids_len: usize,
        change: ?SlaveChange,
    ) callconv(.c) u32;

    extern fn _ux_device_stack_class_register(
        class_name: ?[*:0]u8,
        entry: ClassEntry,
        configuration_number: usize,
        interface_number: usize,
        parameter: ?*anyopaque,
    ) callconv(.c) u32;

    extern fn _ux_device_class_dfu_entry(command: ?*anyopaque) callconv(.c) u32;
};

pub fn _ux_system_initialize(
    regular_pool: ?*anyopaque,
    regular_size: usize,
    cache_safe_pool: ?*anyopaque,
    cache_safe_size: usize,
) u32 {
    if (builtin.is_test) {
        return test_usbx_stubs._ux_system_initialize(regular_pool, regular_size, cache_safe_pool, cache_safe_size);
    }
    return @import("ra8_usb_core_runtime").system._ux_system_initialize(regular_pool, regular_size, cache_safe_pool, cache_safe_size);
}

pub fn _ux_device_stack_initialize(
    framework_high_speed: ?[*]u8,
    framework_high_speed_len: usize,
    framework_full_speed: ?[*]u8,
    framework_full_speed_len: usize,
    strings: ?[*]u8,
    strings_len: usize,
    langids: ?[*]u8,
    langids_len: usize,
    change: ?SlaveChange,
) u32 {
    if (builtin.is_test) {
        return test_usbx_stubs._ux_device_stack_initialize(
            framework_high_speed,
            framework_high_speed_len,
            framework_full_speed,
            framework_full_speed_len,
            strings,
            strings_len,
            langids,
            langids_len,
            change,
        );
    }
    return @import("ra8_usb_core_runtime").device._ux_device_stack_initialize(
        framework_high_speed,
        framework_high_speed_len,
        framework_full_speed,
        framework_full_speed_len,
        strings,
        strings_len,
        langids,
        langids_len,
        change,
    );
}

pub fn _ux_device_stack_class_register(
    class_name: ?[*:0]u8,
    entry: ClassEntry,
    configuration_number: usize,
    interface_number: usize,
    parameter: ?*anyopaque,
) u32 {
    if (builtin.is_test) {
        return test_usbx_stubs._ux_device_stack_class_register(class_name, entry, configuration_number, interface_number, parameter);
    }
    return @import("ra8_usb_core_runtime").device._ux_device_stack_class_register(
        class_name,
        @ptrCast(entry),
        configuration_number,
        interface_number,
        parameter,
    );
}

pub fn _ux_device_class_dfu_entry(command: ?*anyopaque) callconv(.c) u32 {
    if (builtin.is_test) {
        return test_usbx_stubs._ux_device_class_dfu_entry(command);
    }
    return @import("ra8_usb_core_runtime").dfu._ux_device_class_dfu_entry(@ptrCast(@alignCast(command)));
}

test "usbx DFU parameter layout and capability flags match ABI" {
    const testing = @import("std").testing;
    try testing.expectEqual(@as(u32, 0), success);
    try testing.expectEqual(@as(usize, 0), media_status_ok);
    try testing.expectEqual(@as(usize, 2), media_status_error);
    try testing.expectEqual(@as(usize, 0x01), capability_can_download);
    try testing.expectEqual(@as(usize, 0x02), capability_can_upload);
    try testing.expectEqual(@as(usize, 10 * @sizeOf(usize)), @sizeOf(DfuParameter));
}
