//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBX system globals, pool initialization, descriptor parser, and utility C ABI.

const t = @import("usb_types");

pub const max_classes: usize = 8;
pub const max_ifaces: usize = t.UX_MAX_SLAVE_INTERFACES;
pub const max_endpoints: usize = 24;
pub const ep0_buf_bytes: usize = 4096;

pub var system_slave: ?*t.UxSystemSlave = null;

pub fn slave() ?*t.UxSystemSlave {
    return system_slave;
}

pub var slave_state: t.UxSystemSlave = .{};
pub var classes: [max_classes]t.UxSlaveClass = @splat(.{});
pub var ifaces: [max_ifaces]t.UxSlaveInterface = @splat(.{});
pub var endpoints: [max_endpoints]t.UxSlaveEndpoint = @splat(.{});
pub var ep0_buf: [ep0_buf_bytes]u8 = @splat(0);
pub var error_cb: ?*const fn (u32, u32, u32) callconv(.c) void = null;

pub fn resetState() void {
    slave_state = .{};
    classes = @splat(.{});
    ifaces = @splat(.{});
    endpoints = @splat(.{});
    ep0_buf = @splat(0);
    error_cb = null;
    system_slave = null;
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
    slave_state.ux_system_slave_max_class = max_classes;
    slave_state.ux_system_slave_class_array = &classes;
    slave_state.ux_system_slave_speed = t.UX_FULL_SPEED_DEVICE;
    slave_state.ux_system_slave_device.ux_slave_device_state = t.UX_DEVICE_RESET;
    slave_state.ux_system_slave_device.ux_slave_device_interfaces_pool = &ifaces;
    slave_state.ux_system_slave_device.ux_slave_device_interfaces_pool_number = max_ifaces;
    slave_state.ux_system_slave_device.ux_slave_device_endpoints_pool = &endpoints;
    slave_state.ux_system_slave_device.ux_slave_device_endpoints_pool_number = max_endpoints;

    const ep0 = &slave_state.ux_system_slave_device.ux_slave_device_control_endpoint;
    ep0.ux_slave_endpoint_device = &slave_state.ux_system_slave_device;
    ep0.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_endpoint = ep0;
    ep0.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_data_pointer = &ep0_buf;
    ep0.ux_slave_endpoint_transfer_request.ux_slave_transfer_request_current_data_pointer = &ep0_buf;
    system_slave = &slave_state;
    return t.UX_SUCCESS;
}

pub fn _ux_utility_error_callback_register(
    error_callback: ?*const fn (u32, u32, u32) callconv(.c) void,
) callconv(.c) void {
    error_cb = error_callback;
}
