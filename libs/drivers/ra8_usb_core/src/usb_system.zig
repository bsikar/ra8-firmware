//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_usb_core` device-stack system state, pool initialization, and error callback.

const t = @import("usb_types");

pub const max_classes: usize = 8;
pub const max_ifaces: usize = t.max_interfaces;
pub const max_endpoints: usize = 24;
pub const ep0_buf_bytes: usize = 4096;

pub var system_device: ?*t.DeviceSystem = null;

pub fn deviceSystem() ?*t.DeviceSystem {
    return system_device;
}

pub var device_state: t.DeviceSystem = .{};
pub var classes: [max_classes]t.Class = @splat(.{});
pub var ifaces: [max_ifaces]t.Interface = @splat(.{});
pub var endpoints: [max_endpoints]t.Endpoint = @splat(.{});
pub var ep0_buf: [ep0_buf_bytes]u8 = @splat(0);
pub var error_cb: ?*const fn (u32, u32, u32) void = null;

pub fn resetState() void {
    device_state = .{};
    classes = @splat(.{});
    ifaces = @splat(.{});
    endpoints = @splat(.{});
    ep0_buf = @splat(0);
    error_cb = null;
    system_device = null;
}

pub fn init(
    regular_memory_pool_start: ?*anyopaque,
    regular_memory_size: usize,
    cache_safe_memory_pool_start: ?*anyopaque,
    cache_safe_memory_size: usize,
) u32 {
    _ = cache_safe_memory_pool_start;
    _ = cache_safe_memory_size;
    if (regular_memory_pool_start == null or regular_memory_size == 0) {
        return t.status_error;
    }
    resetState();
    device_state.max_class = max_classes;
    device_state.class_array = &classes;
    device_state.speed = t.speed_full;
    device_state.device.state = t.device_state_reset;
    device_state.device.interfaces_pool = &ifaces;
    device_state.device.interfaces_pool_count = max_ifaces;
    device_state.device.endpoints_pool = &endpoints;
    device_state.device.endpoints_pool_count = max_endpoints;

    const ep0 = &device_state.device.control_endpoint;
    ep0.device = &device_state.device;
    ep0.transfer_request.endpoint = ep0;
    ep0.transfer_request.data_ptr = &ep0_buf;
    ep0.transfer_request.current_data_ptr = &ep0_buf;
    system_device = &device_state;
    return t.status_ok;
}

pub fn registerErrorCallback(
    error_callback: ?*const fn (u32, u32, u32) void,
) void {
    error_cb = error_callback;
}
