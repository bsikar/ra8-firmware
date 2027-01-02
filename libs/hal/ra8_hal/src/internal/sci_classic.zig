//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure classic 8-bit SCI UART driver for RA4T1 (`RA8FW-2475`, `RA8FW-2683`).

const std = @import("std");
const hal_options = @import("ra8_hal_options");
const regs = @import("ra8_regs");
const r = regs.sci_classic;
const device_map = regs.device_map;
const periph_alias = @import("periph_alias.zig");
const mmio_bus = @import("mmio_bus.zig");

pub const active_device: device_map.Ra8Device = if (@hasDecl(hal_options, "mcu_variant"))
    device_map.resolveDevice(hal_options.mcu_variant)
else
    .ra8d2;
pub const periph_ns_alias: bool = hal_options.periph_ns_alias;

pub fn baseAddrFor(dev: device_map.Ra8Device, channel: u8, ns: bool) ?usize {
    const m = device_map.mapFor(dev);
    if (m.sci_kind != .sci_classic or channel >= r.ra8_sci_classic_channel_count) return null;
    if (((m.sci_channel_mask >> @intCast(channel)) & 1) == 0) return null;
    return periph_alias.of(m.sci_base + @as(usize, channel) * r.ra8_sci_classic_stride, ns);
}

pub const base_addr: usize = baseAddrFor(active_device, 0, periph_ns_alias) orelse periph_alias.of(r.ra8_sci_classic_base_addr, periph_ns_alias);
pub const DefaultHw = mmio_bus.FixedMmio(base_addr);

pub fn defaultHw() DefaultHw {
    return .{};
}

pub fn hwForChannel(channel: u8) ?mmio_bus.OffsetMmio {
    const base = baseAddrFor(active_device, channel, periph_ns_alias) orelse return null;
    return .{ .base = base };
}

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const not_supported: u16 = 0x107;
pub const hw_timeout: u16 = 0x203;
pub const hw_error: u16 = 0x204;

pub const poll_limit: u32 = 500_000;

pub const Config = struct {
    pclk_hz: u32,
    baud: u32,
    double_speed: bool = true,
};

pub fn computeBrr(cfg: Config) ?u8 {
    if (cfg.baud == 0 or cfg.pclk_hz == 0) return null;
    const div: u64 = if (cfg.double_speed) 16 else 32;
    const denom = div * @as(u64, cfg.baud);
    if (denom == 0 or @as(u64, cfg.pclk_hz) < denom) return null;
    const n = (@as(u64, cfg.pclk_hz) + denom / 2) / denom;
    if (n == 0 or n > 256) return null;
    return @intCast(n - 1);
}

pub fn init(hw: anytype, cfg: Config) u16 {
    const brr = computeBrr(cfg) orelse return invalid_arg;
    hw.write8(r.off_scr, 0);
    hw.write8(r.off_simr1, 0);
    hw.write8(r.off_spmr, 0);
    hw.write8(r.off_smr, 0);
    hw.write8(r.off_scmr, 0xF2);
    hw.write8(r.off_semr, if (cfg.double_speed) r.semr_bgdm else 0);
    hw.write8(r.off_brr, brr);
    hw.write8(r.off_sptr, 0x06);
    hw.write8(r.off_scr, r.scr_te | r.scr_re);
    return ok;
}

pub fn writeByte(hw: anytype, byte: u8) u16 {
    var i: u32 = 0;
    while (i < poll_limit) : (i += 1) {
        if ((hw.read8(r.off_ssr) & r.ssr_tdre) != 0) {
            hw.write8(r.off_tdr, byte);
            return ok;
        }
    }
    return hw_timeout;
}

pub fn readByte(hw: anytype, out: *u8) u16 {
    const ssr = hw.read8(r.off_ssr);
    if ((ssr & r.ssr_err_mask) != 0) {
        hw.write8(r.off_ssr, ssr & ~r.ssr_err_mask);
        return hw_error;
    }
    if ((ssr & r.ssr_rdrf) == 0) return hw_timeout;
    out.* = hw.read8(r.off_rdr);
    hw.write8(r.off_ssr, ssr & ~r.ssr_rdrf);
    return ok;
}

pub fn initHw(channel: u8, cfg: Config) u16 {
    if (comptime device_map.mapFor(active_device).sci_kind != .sci_classic) return not_supported;
    const hw = hwForChannel(channel) orelse return invalid_arg;
    return init(hw, cfg);
}

pub fn writeByteHw(channel: u8, byte: u8) u16 {
    if (comptime device_map.mapFor(active_device).sci_kind != .sci_classic) return not_supported;
    const hw = hwForChannel(channel) orelse return invalid_arg;
    return writeByte(hw, byte);
}

pub fn readByteHw(channel: u8, out: *u8) u16 {
    if (comptime device_map.mapFor(active_device).sci_kind != .sci_classic) return not_supported;
    const hw = hwForChannel(channel) orelse return invalid_arg;
    return readByte(hw, out);
}

const MockHw = struct {
    regs: [0x24]u8 = @splat(0),
    pub fn read8(self: *const MockHw, off: usize) u8 {
        return self.regs[off];
    }
    pub fn write8(self: *MockHw, off: usize, v: u8) void {
        self.regs[off] = v;
    }
};

test "sci_classic init, bitrate calc, tx, rx, and error clear" {
    var hw = MockHw{};
    try std.testing.expectEqual(invalid_arg, init(&hw, .{ .pclk_hz = 20_000_000, .baud = 0 }));
    try std.testing.expectEqual(ok, init(&hw, .{ .pclk_hz = 20_000_000, .baud = 115_200, .double_speed = true }));
    try std.testing.expectEqual(@as(u8, 10), hw.regs[r.off_brr]);
    try std.testing.expectEqual(@as(u8, r.scr_te | r.scr_re), hw.regs[r.off_scr]);

    hw.regs[r.off_ssr] = r.ssr_tdre | r.ssr_rdrf;
    hw.regs[r.off_rdr] = 0x5A;
    try std.testing.expectEqual(ok, writeByte(&hw, 0xA5));
    try std.testing.expectEqual(@as(u8, 0xA5), hw.regs[r.off_tdr]);

    var rx: u8 = 0;
    try std.testing.expectEqual(ok, readByte(&hw, &rx));
    try std.testing.expectEqual(@as(u8, 0x5A), rx);

    hw.regs[r.off_ssr] = r.ssr_orer;
    try std.testing.expectEqual(hw_error, readByte(&hw, &rx));
    try std.testing.expectEqual(@as(u8, 0), hw.regs[r.off_ssr] & r.ssr_err_mask);
}

test "sci_classic DefaultHw resolves sparse RA4T1 channels and rejects non-classic MCUs" {
    try std.testing.expectEqual(@as(?usize, null), baseAddrFor(.ra8d2, 0, false));
    try std.testing.expectEqual(@as(?usize, null), baseAddrFor(.ra8p1, 0, false));
    try std.testing.expectEqual(@as(?usize, null), baseAddrFor(.ra8e1, 9, false));
    try std.testing.expectEqual(@as(?usize, 0x4011_8000), baseAddrFor(.ra4t1, 0, false));
    try std.testing.expectEqual(@as(?usize, 0x4011_8900), baseAddrFor(.ra4t1, 9, false));
    try std.testing.expectEqual(@as(?usize, 0x5011_8900), baseAddrFor(.ra4t1, 9, true));
    try std.testing.expectEqual(@as(?usize, null), baseAddrFor(.ra4t1, 1, false));
    _ = defaultHw();
}
