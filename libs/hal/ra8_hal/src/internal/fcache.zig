//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Flash Cache (`FCACHE`) driver for RA8E1 and RA4T1 (`RA8FW-2475`, `RA8FW-2683`).

const std = @import("std");
const hal_options = @import("ra8_hal_options");
const regs = @import("ra8_regs");
const r = regs.fcache;
const device_map = regs.device_map;
const periph_alias = @import("periph_alias.zig");
const mmio_bus = @import("mmio_bus.zig");

pub const active_device: device_map.Ra8Device = if (@hasDecl(hal_options, "mcu_variant"))
    device_map.resolveDevice(hal_options.mcu_variant)
else
    .ra8d2;
pub const periph_ns_alias: bool = hal_options.periph_ns_alias;

pub fn baseAddrFor(dev: device_map.Ra8Device, ns: bool) ?usize {
    const m = device_map.mapFor(dev);
    if (!m.has_fcache or m.fcache_base == 0) return null;
    return periph_alias.of(m.fcache_base, ns);
}

pub const base_addr: usize = baseAddrFor(active_device, periph_ns_alias) orelse periph_alias.of(r.ra8_fcache_base_addr, periph_ns_alias);
pub const DefaultHw = mmio_bus.FixedMmio(base_addr);

pub fn defaultHw() DefaultHw {
    return .{};
}

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const not_supported: u16 = 0x107;
pub const hw_timeout: u16 = 0x203;

pub fn enable(hw: anytype) void {
    hw.write16(r.off_fcachee, r.fcachee_en);
}

pub fn disable(hw: anytype) void {
    hw.write16(r.off_fcachee, 0);
}

pub fn invalidate(hw: anytype) u16 {
    hw.write16(r.off_fcacheiv, r.fcacheiv_inv);
    var i: u32 = 0;
    while (i < 10_000) : (i += 1) {
        if ((hw.read16(r.off_fcacheiv) & r.fcacheiv_inv) == 0) return ok;
    }
    return hw_timeout;
}

pub fn setWaitStates(hw: anytype, wait_states: u8) u16 {
    if (wait_states > r.flwt_max) return invalid_arg;
    hw.write8(r.off_flwt, wait_states);
    return ok;
}

pub fn enableHw() void {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return;
    enable(defaultHw());
}

pub fn disableHw() void {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return;
    disable(defaultHw());
}

pub fn invalidateHw() u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    return invalidate(defaultHw());
}

pub fn setWaitStatesHw(wait_states: u8) u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    return setWaitStates(defaultHw(), wait_states);
}

const MockHw = struct {
    fcachee: u16 = 0,
    fcacheiv: u16 = 0,
    flwt: u8 = 0,
    auto_clear_iv: bool = true,
    pub fn read16(self: *const MockHw, off: usize) u16 {
        return switch (off) {
            r.off_fcachee => self.fcachee,
            r.off_fcacheiv => self.fcacheiv,
            else => 0,
        };
    }
    pub fn write16(self: *MockHw, off: usize, v: u16) void {
        if (off == r.off_fcachee) self.fcachee = v;
        if (off == r.off_fcacheiv) self.fcacheiv = if (self.auto_clear_iv) 0 else v;
    }
    pub fn write8(self: *MockHw, off: usize, v: u8) void {
        if (off == r.off_flwt) self.flwt = v;
    }
};

test "fcache enable, invalidate, and wait states" {
    var hw = MockHw{};
    enable(&hw);
    try std.testing.expectEqual(r.fcachee_en, hw.fcachee);
    try std.testing.expectEqual(ok, invalidate(&hw));
    try std.testing.expectEqual(ok, setWaitStates(&hw, 3));
    try std.testing.expectEqual(@as(u8, 3), hw.flwt);
    try std.testing.expectEqual(invalid_arg, setWaitStates(&hw, 6));
    disable(&hw);
    try std.testing.expectEqual(@as(u16, 0), hw.fcachee);
}

test "fcache DefaultHw resolves RA8E1/RA4T1 FCACHE base and rejects MRAM MCUs" {
    try std.testing.expectEqual(@as(?usize, null), baseAddrFor(.ra8d2, false));
    try std.testing.expectEqual(@as(?usize, null), baseAddrFor(.ra8p1, false));
    try std.testing.expectEqual(@as(?usize, 0x4001_C100), baseAddrFor(.ra8e1, false));
    try std.testing.expectEqual(@as(?usize, 0x5001_C100), baseAddrFor(.ra8e1, true));
    try std.testing.expectEqual(@as(?usize, 0x4001_C100), baseAddrFor(.ra4t1, false));
    _ = defaultHw();
}
