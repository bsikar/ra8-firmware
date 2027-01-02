//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure Trigonometric Function Unit (`TFU`) driver for RA4T1 (`RA8FW-2475`, `RA8FW-2683`).

const std = @import("std");
const hal_options = @import("ra8_hal_options");
const regs = @import("ra8_regs");
const r = regs.tfu;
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
    if (!m.has_tfu or m.tfu_base == 0) return null;
    return periph_alias.of(m.tfu_base, ns);
}

pub const base_addr: usize = baseAddrFor(active_device, periph_ns_alias) orelse periph_alias.of(r.ra8_tfu_base_addr, periph_ns_alias);
pub const DefaultHw = mmio_bus.FixedMmio(base_addr);

pub fn defaultHw() DefaultHw {
    return .{};
}

pub const ok: u16 = 0;
pub const not_supported: u16 = 0x107;
pub const hw_timeout: u16 = 0x203;
pub const hw_error: u16 = 0x204;

pub const SinCos = struct {
    sin: f32,
    cos: f32,
};

pub const Polar = struct {
    hypot: f32,
    atan2: f32,
};

fn waitReady(hw: anytype) u16 {
    var i: u32 = 0;
    while (i < 10_000) : (i += 1) {
        const st = hw.read8(r.off_trgsts);
        if ((st & r.trgsts_bsy) == 0) {
            return if ((st & r.trgsts_err) != 0) hw_error else ok;
        }
    }
    return hw_timeout;
}

/// Hardware IEEE-754 float32 sin/cos via TFU SCDT1 (write angle, read sin/cos).
pub fn sincos(hw: anytype, angle_rad: f32, out: *SinCos) u16 {
    hw.write32(r.off_scdt1, @bitCast(angle_rad));
    const e = waitReady(hw);
    if (e != ok) return e;
    out.* = .{
        .sin = @bitCast(hw.read32(r.off_scdt0)),
        .cos = @bitCast(hw.read32(r.off_scdt1)),
    };
    return ok;
}

/// Hardware IEEE-754 float32 atan2 & scaled hypot via TFU ATDT0/ATDT1.
pub fn atan2Hypot(hw: anytype, y: f32, x: f32, out: *Polar) u16 {
    hw.write32(r.off_atdt0, @bitCast(x));
    hw.write32(r.off_atdt1, @bitCast(y));
    const e = waitReady(hw);
    if (e != ok) return e;
    out.* = .{
        .hypot = @bitCast(hw.read32(r.off_atdt0)),
        .atan2 = @bitCast(hw.read32(r.off_atdt1)),
    };
    return ok;
}

pub fn sincosHw(angle_rad: f32, out: *SinCos) u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    return sincos(defaultHw(), angle_rad, out);
}

pub fn atan2HypotHw(y: f32, x: f32, out: *Polar) u16 {
    if (comptime baseAddrFor(active_device, periph_ns_alias) == null) return not_supported;
    return atan2Hypot(defaultHw(), y, x, out);
}

const MockHw = struct {
    sts: u8 = 0,
    sc0: u32 = 0,
    sc1: u32 = 0,
    at0: u32 = 0,
    at1: u32 = 0,
    pub fn read8(self: *const MockHw, off: usize) u8 {
        return if (off == r.off_trgsts) self.sts else 0;
    }
    pub fn read32(self: *const MockHw, off: usize) u32 {
        return switch (off) {
            r.off_scdt0 => self.sc0,
            r.off_scdt1 => self.sc1,
            r.off_atdt0 => self.at0,
            r.off_atdt1 => self.at1,
            else => 0,
        };
    }
    pub fn write32(self: *MockHw, off: usize, v: u32) void {
        switch (off) {
            r.off_scdt1 => {
                const a: f32 = @bitCast(v);
                self.sc0 = @bitCast(@sin(a));
                self.sc1 = @bitCast(@cos(a));
            },
            r.off_atdt0 => self.at0 = v,
            r.off_atdt1 => {
                const x: f32 = @bitCast(self.at0);
                const y: f32 = @bitCast(v);
                self.at0 = @bitCast(@sqrt(x * x + y * y));
                self.at1 = @bitCast(std.math.atan2(y, x));
            },
            else => {},
        }
    }
};

test "tfu sincos and atan2Hypot" {
    var hw = MockHw{};
    var sc: SinCos = undefined;
    try std.testing.expectEqual(ok, sincos(&hw, 0.0, &sc));
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), sc.sin, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), sc.cos, 1e-6);

    var pol: Polar = undefined;
    try std.testing.expectEqual(ok, atan2Hypot(&hw, 3.0, 4.0, &pol));
    try std.testing.expectApproxEqAbs(@as(f32, 5.0), pol.hypot, 1e-5);
}

test "tfu DefaultHw resolves RA4T1 TFU base and rejects non-TFU MCUs" {
    try std.testing.expectEqual(@as(?usize, null), baseAddrFor(.ra8d2, false));
    try std.testing.expectEqual(@as(?usize, null), baseAddrFor(.ra8p1, false));
    try std.testing.expectEqual(@as(?usize, null), baseAddrFor(.ra8e1, false));
    try std.testing.expectEqual(@as(?usize, 0x4002_1000), baseAddrFor(.ra4t1, false));
    try std.testing.expectEqual(@as(?usize, 0x5002_1000), baseAddrFor(.ra4t1, true));
    _ = defaultHw();
}
