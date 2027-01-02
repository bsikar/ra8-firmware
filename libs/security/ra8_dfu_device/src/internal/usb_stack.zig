//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig `ra8_usb_core_runtime` DFU device stack bindings for `ra8_dfu_device`.

const builtin = @import("builtin");

pub const status_ok: u32 = 0;
pub const media_status_ok: u32 = 0;
pub const media_status_error: u32 = 2;
pub const notification_end_download: u32 = 0x2;
pub const capability_can_download: u32 = 0x01;
pub const capability_can_upload: u32 = 0x02;

pub const Activate = *const fn (?*anyopaque) void;
pub const Read = *const fn (?*anyopaque, u32, [*]u8, u32, *u32) u32;
pub const Write = *const fn (?*anyopaque, u32, [*]u8, u32, *u32) u32;
pub const GetStatus = *const fn (?*anyopaque, *u32) u32;
pub const Notify = *const fn (?*anyopaque, u32) u32;
pub const DeviceChange = *const fn (usize) u32;

/// Native DFU class registration configuration passed into `ra8_usb_core_runtime`.
pub const DfuConfig = struct {
    will_detach: u32,
    capabilities: u32,
    activate: ?Activate = null,
    deactivate: ?Activate = null,
    read: ?Read = null,
    write: ?Write = null,
    get_status: ?GetStatus = null,
    notify: ?Notify = null,
    framework: [*]u8,
    framework_length: u32,
};

pub fn systemInit(
    regular_pool: ?*anyopaque,
    regular_size: usize,
    cache_safe_pool: ?*anyopaque,
    cache_safe_size: usize,
) u32 {
    if (builtin.is_test) return status_ok;
    return @import("ra8_usb_core_runtime").system.init(regular_pool, regular_size, cache_safe_pool, cache_safe_size);
}

pub fn deviceStackInit(
    framework_high_speed: ?[*]u8,
    framework_high_speed_len: usize,
    framework_full_speed: ?[*]u8,
    framework_full_speed_len: usize,
    strings: ?[*]u8,
    strings_len: usize,
    langids: ?[*]u8,
    langids_len: usize,
    change: ?DeviceChange,
) u32 {
    if (builtin.is_test) return status_ok;
    return @import("ra8_usb_core_runtime").device.init(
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

pub fn registerDfuClass(
    class_name: ?[*:0]u8,
    configuration_number: usize,
    interface_number: usize,
    cfg: *const DfuConfig,
) u32 {
    if (builtin.is_test) return status_ok;
    const usb_rt = @import("ra8_usb_core_runtime");
    var rt_cfg: usb_rt.types.DfuConfig = .{
        .will_detach = cfg.will_detach,
        .capabilities = cfg.capabilities,
        .activate = cfg.activate,
        .deactivate = cfg.deactivate,
        .read = cfg.read,
        .write = cfg.write,
        .get_status = cfg.get_status,
        .notify = cfg.notify,
        .framework = cfg.framework,
        .framework_length = cfg.framework_length,
    };
    return usb_rt.device.registerClass(
        class_name,
        usb_rt.dfu.dfuClassEntry,
        configuration_number,
        interface_number,
        &rt_cfg,
    );
}

test "usb_stack DFU constants and capability flags" {
    const testing = @import("std").testing;
    try testing.expectEqual(@as(u32, 0), status_ok);
    try testing.expectEqual(@as(u32, 0), media_status_ok);
    try testing.expectEqual(@as(u32, 2), media_status_error);
    try testing.expectEqual(@as(u32, 0x01), capability_can_download);
    try testing.expectEqual(@as(u32, 0x02), capability_can_upload);
    try testing.expectEqual(@as(u32, 0x02), notification_end_download);
}
