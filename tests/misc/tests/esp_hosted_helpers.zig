// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig test helpers for `tests/misc/tests/ra8_esp_hosted_*.zig`.

const ra8_c6proto = @import("ra8_c6proto");

pub const ep = ra8_c6proto.esp_port;
pub const types = ep.types;
pub const tx = ep.tx;

pub const ra8_pin_none: u16 = 0xFFFF;
pub const HOSTED_MEM_ALIGNMENT_64: usize = 64;
pub const DFLT_TASK_PRIO: c_int = 12;
pub const DFLT_TASK_STACK_SIZE: c_int = 4096;
pub const H_HS_VAL_INACTIVE: c_int = 0;
pub const H_DR_VAL_INACTIVE: c_int = 0;
pub const H_RESET_VAL_ACTIVE: c_int = 0;
pub const H_ENABLE: c_int = 1;
pub const H_DISABLE: c_int = 0;
pub const tx_shim_magic: u32 = 0x54585348;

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

pub inline fn gpioPin(pin_code: anytype) c_int {
    const code: u16 = @intCast(pin_code);
    return if (code == ra8_pin_none) -1 else @as(c_int, ra8PinPin(code));
}

pub fn txShim() *tx.TxShimState {
    return &tx.TargetExtern.g_ra8_esp_hosted_tx_shim;
}

pub fn txShimReset() void {
    txShim().* = .{};
}

pub fn txShimArm(family: tx.TxShimFamily, status: tx.UINT) void {
    const idx = @backingInt(family);
    txShim().status[idx] = status;
    txShim().armed[idx] = true;
}

pub fn txShimSetTicks(ticks: tx.ULONG) void {
    txShim().ticks = ticks;
}

pub fn txShimFireTimer(timer_ptr: ?*tx.TxTimer) bool {
    const t = timer_ptr orelse return false;
    if (t.magic != tx_shim_magic) return false;
    if (!t.active) return false;
    const expiry = t.expiry orelse return false;
    if (t.reschedule == 0) {
        t.active = false;
    }
    expiry(t.input);
    return true;
}
