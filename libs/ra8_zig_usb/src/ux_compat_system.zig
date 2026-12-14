//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! USBX system globals, pool initialization, descriptor parser, and utility C ABI.

const std = @import("std");
const t = @import("ux_compat_types.zig");

pub const k_max_classes: usize = 8;
pub const k_max_ifaces: usize = t.UX_MAX_SLAVE_INTERFACES;
pub const k_max_endpoints: usize = 24;
pub const k_ep0_buf_bytes: usize = 4096;

pub export var _ux_system_slave: ?*t.UxSystemSlave = null;
pub export var _ux_system_device_descriptor_structure: [14]u8 = .{
    1, 1, 2, 1, 1, 1, 1, 2, 2, 2, 1, 1, 1, 1,
};

pub var s_slave: t.UxSystemSlave = .{};
pub var s_classes: [k_max_classes]t.UxSlaveClass = @splat(.{});
pub var s_ifaces: [k_max_ifaces]t.UxSlaveInterface = @splat(.{});
pub var s_endpoints: [k_max_endpoints]t.UxSlaveEndpoint = @splat(.{});
pub var s_ep0_buf: [k_ep0_buf_bytes]u8 = @splat(0);
pub var s_error_cb: ?*const fn (c_uint, c_uint, c_uint) callconv(.c) void = null;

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
    regular_memory_size: c_ulong,
    cache_safe_memory_pool_start: ?*anyopaque,
    cache_safe_memory_size: c_ulong,
) callconv(.c) c_uint {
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
    error_callback: ?*const fn (c_uint, c_uint, c_uint) callconv(.c) void,
) callconv(.c) void {
    s_error_cb = error_callback;
}

pub export fn _ux_utility_memory_copy(
    destination: ?*anyopaque,
    source: ?*const anyopaque,
    length: c_ulong,
) callconv(.c) void {
    if (length == 0) return;
    const d: [*]u8 = @ptrCast(destination orelse return);
    const s: [*]const u8 = @ptrCast(source orelse return);
    @memcpy(d[0..length], s[0..length]);
}

pub export fn _ux_utility_memory_set(
    destination: ?*anyopaque,
    value: u8,
    length: c_ulong,
) callconv(.c) void {
    if (length == 0) return;
    const d: [*]u8 = @ptrCast(destination orelse return);
    @memset(d[0..length], value);
}

pub export fn _ux_utility_short_put_big_endian(address: ?[*]u8, value: u16) callconv(.c) void {
    const p = address orelse return;
    p[0] = @truncate(value >> 8);
    p[1] = @truncate(value);
}

pub export fn _ux_utility_descriptor_parse(
    raw_descriptor: ?[*]const u8,
    descriptor_structure: ?[*]const u8,
    descriptor_entries: c_uint,
    descriptor: ?[*]u8,
) callconv(.c) c_uint {
    const raw = raw_descriptor orelse return t.UX_ERROR;
    const structure = descriptor_structure orelse return t.UX_ERROR;
    const dst = descriptor orelse return t.UX_ERROR;

    var raw_off: usize = 0;
    var dst_off: usize = 0;
    var i: usize = 0;
    while (i < descriptor_entries) : (i += 1) {
        switch (structure[i]) {
            1 => {
                dst[dst_off] = raw[raw_off];
                raw_off += 1;
                dst_off += 1;
            },
            2 => {
                dst_off = std.mem.alignForward(usize, dst_off, 2);
                const v = @as(u16, raw[raw_off]) | (@as(u16, raw[raw_off + 1]) << 8);
                @memcpy(dst[dst_off .. dst_off + 2], std.mem.asBytes(&v));
                raw_off += 2;
                dst_off += 2;
            },
            4 => {
                dst_off = std.mem.alignForward(usize, dst_off, @alignOf(c_ulong));
                const v: c_ulong = @as(u32, raw[raw_off]) |
                    (@as(u32, raw[raw_off + 1]) << 8) |
                    (@as(u32, raw[raw_off + 2]) << 16) |
                    (@as(u32, raw[raw_off + 3]) << 24);
                @memcpy(dst[dst_off .. dst_off + @sizeOf(c_ulong)], std.mem.asBytes(&v));
                raw_off += 4;
                dst_off += @sizeOf(c_ulong);
            },
            else => return t.UX_ERROR,
        }
    }
    return t.UX_SUCCESS;
}
