//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBX system globals, pool initialization, descriptor parser, and utility C ABI.

const t = @import("usb_types");

pub const k_max_classes: usize = 8;
pub const k_max_ifaces: usize = t.UX_MAX_SLAVE_INTERFACES;
pub const k_max_endpoints: usize = 24;
pub const k_ep0_buf_bytes: usize = 4096;

pub export var _ux_system_slave: ?*t.UxSystemSlave = null;

pub var s_slave: t.UxSystemSlave = .{};
pub var s_classes: [k_max_classes]t.UxSlaveClass = @splat(.{});
pub var s_ifaces: [k_max_ifaces]t.UxSlaveInterface = @splat(.{});
pub var s_endpoints: [k_max_endpoints]t.UxSlaveEndpoint = @splat(.{});
pub var s_ep0_buf: [k_ep0_buf_bytes]u8 = @splat(0);
pub var s_error_cb: ?*const fn (u32, u32, u32) callconv(.c) void = null;

pub fn resetState() void {
    s_slave = .{};
    s_classes = @splat(.{});
    s_ifaces = @splat(.{});
    s_endpoints = @splat(.{});
    s_ep0_buf = @splat(0);
    s_error_cb = null;
    _ux_system_slave = null;
}

pub export fn _ux_system_initialize(
    regular_memory_pool_start: ?*anyopaque,
    regular_memory_size: usize,
    cache_safe_memory_pool_start: ?*anyopaque,
    cache_safe_memory_size: usize,
) callconv(.c) u32 {
    _ = cache_safe_memory_pool_start;
    _ = cache_safe_memory_size;
    if (regular_memory_pool_start == null or regular_memory_size == 0) {
        return t.UX_ERROR;
    }
    resetState();
    s_slave.ux_system_slave_max_class = k_max_classes;
    s_slave.ux_system_slave_class_array = &s_classes;
    s_slave.ux_system_slave_speed = t.UX_FULL_SPEED_DEVICE;
    s_slave.ux_system_slave_device.ux_slave_device_state = t.UX_DEVICE_RESET;
    s_slave.ux_system_slave_device.ux_slave_device_interfaces_pool = &s_ifaces;
    s_slave.ux_system_slave_device.ux_slave_device_interfaces_pool_number = k_max_ifaces;
    s_slave.ux_system_slave_device.ux_slave_device_endpoints_pool = &s_endpoints;
    s_slave.ux_system_slave_device.ux_slave_device_endpoints_pool_number = k_max_endpoints;

    const ep0 = &s_slave.ux_system_slave_device.ux_slave_device_control_endpoint;
    ep0.ux_slave_endpoint_device = &s_slave.ux_system_slave_device;
    ep0.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_endpoint = ep0;
    ep0.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_data_pointer = &s_ep0_buf;
    ep0.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_current_data_pointer = &s_ep0_buf;
    _ux_system_slave = &s_slave;
    return t.UX_SUCCESS;
}

pub export fn _ux_utility_error_callback_register(
    error_callback: ?*const fn (u32, u32, u32) callconv(.c) void,
) callconv(.c) void {
    s_error_cb = error_callback;
}
