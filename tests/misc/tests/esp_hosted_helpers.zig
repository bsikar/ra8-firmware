// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig test helpers for `tests/misc/tests/ra8_esp_hosted_*.zig`.

const ra8_c6proto = @import("ra8_c6proto");

pub const ep = ra8_c6proto.esp_port;
pub const types = ep.types;
pub const rtos_ops = ep.rtos_ops;

pub const ra8_pin_none: u16 = 0xFFFF;
pub const HOSTED_MEM_ALIGNMENT_64: usize = 64;
pub const DFLT_TASK_PRIO: i32 = 12;
pub const DFLT_TASK_STACK_SIZE: i32 = 4096;
pub const H_HS_VAL_INACTIVE: i32 = 0;
pub const H_DR_VAL_INACTIVE: i32 = 0;
pub const H_RESET_VAL_ACTIVE: i32 = 0;
pub const H_ENABLE: i32 = 1;
pub const H_DISABLE: i32 = 0;

pub inline fn ra8Pin(port: anytype, pin: anytype) u16 {
    return (@as(u16, @intCast(port)) << 8) | @as(u16, @intCast(pin));
}

pub inline fn ra8PinPort(p: anytype) u8 {
    return @intCast((@as(u16, @intCast(p)) >> 8) & 0xFF);
}

pub inline fn ra8PinPin(p: anytype) u8 {
    return @intCast(@as(u16, @intCast(p)) & 0xFF);
}

pub inline fn gpioPort(pin_code: anytype) ?*anyopaque {
    const port: usize = ra8PinPort(pin_code);
    return if (port == 0) null else @ptrFromInt(port);
}

pub inline fn gpioPin(pin_code: anytype) i32 {
    const code: u16 = @intCast(pin_code);
    return if (code == ra8_pin_none) -1 else @as(i32, ra8PinPin(code));
}

pub fn rtosShim() *rtos_ops.RtosShimState {
    return &rtos_ops.g_ra8_esp_hosted_rtos_shim;
}

pub fn rtosShimReset() void {
    rtosShim().* = .{};
}

pub fn rtosShimArm(family: rtos_ops.RtosShimFamily, status: rtos_ops.StatusCode) void {
    const idx = @backingInt(family);
    rtosShim().status[idx] = status;
    rtosShim().armed[idx] = true;
}

pub fn rtosShimSetTicks(ticks: rtos_ops.Word) void {
    rtosShim().ticks = ticks;
}

pub fn rtosShimFireTimer(timer_ptr: ?*rtos_ops.RtosTimer) bool {
    const t = timer_ptr orelse return false;
    if (t.magic != rtos_ops.shim_magic) return false;
    if (!t.active) return false;
    const expiry = t.expiry orelse return false;
    if (t.reschedule == 0) {
        t.active = false;
    }
    expiry(t.input);
    return true;
}
