//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RP2350 PL022 SPI0/SPI1 HAL adapter implementing `fw_if_api.spi` and
//! `fw_if.spi_bus_ops.BusOps` (RA8FW-1829).

const std = @import("std");
const builtin = @import("builtin");
const fw_if_api = @import("fw_if_api");
const fw_if = @import("fw_if");

const core = fw_if_api.err;
const spi = fw_if_api.spi;
const bus_ops = fw_if.spi_bus_ops;

pub const is_cortex_m33: bool =
    builtin.target.cpu.arch == .thumb and builtin.target.os.tag == .freestanding;

pub const instance_count: usize = 2;
pub const default_peri_clk_hz: u32 = 150_000_000;

/// RP2350 PL022 SPI0/SPI1 register map (RP2350 Datasheet Ch. 12.3).
pub const regs = struct {
    pub const spi0_base: usize = 0x4008_0000;
    pub const spi1_base: usize = 0x4008_8000;

    pub const cr0_off: usize = 0x000;
    pub const cr1_off: usize = 0x004;
    pub const dr_off: usize = 0x008;
    pub const sr_off: usize = 0x00C;
    pub const cpsr_off: usize = 0x010;

    pub const cr0_dss_8bit: u32 = 0x7;
    pub const cr0_spo_bit: u32 = 1 << 6;
    pub const cr0_sph_bit: u32 = 1 << 7;
    pub const cr1_sse_bit: u32 = 1 << 1;

    pub const sr_tnf: u32 = 1 << 1;
    pub const sr_rne: u32 = 1 << 2;

    pub fn baseFor(index: u8) ?usize {
        return switch (index) {
            0 => spi0_base,
            1 => spi1_base,
            else => null,
        };
    }
};

pub const ClockDiv = struct {
    cpsr: u8,
    scr: u8,
};

/// Compute PL022 even prescaler `CPSR` (2..254) and serial clock rate `SCR`
/// (0..255) such that `peri_clk_hz / (cpsr * (1 + scr)) <= target_hz`.
fn computeClockDiv(peri_clk_hz: u32, target_hz: u32) ?ClockDiv {
    if (peri_clk_hz == 0 or target_hz == 0) return null;
    var prescale: u32 = 2;
    while (prescale <= 254) : (prescale += 2) {
        if (@as(u64, peri_clk_hz) <= @as(u64, target_hz) * @as(u64, prescale) * 256) {
            const denom = @as(u64, target_hz) * @as(u64, prescale);
            const post = (@as(u64, peri_clk_hz) + denom - 1) / denom;
            const scr: u8 = if (post <= 1) 0 else @intCast(@min(post - 1, 255));
            return .{ .cpsr = @intCast(prescale), .scr = scr };
        }
    }
    return .{ .cpsr = 254, .scr = 255 };
}

fn encodeCr0(mode: u8, scr: u8) ?u32 {
    const mode_bits: u32 = switch (mode) {
        spi.Mode.mode_0 => 0,
        spi.Mode.mode_1 => regs.cr0_sph_bit,
        spi.Mode.mode_2 => regs.cr0_spo_bit,
        spi.Mode.mode_3 => regs.cr0_spo_bit | regs.cr0_sph_bit,
        else => return null,
    };
    return regs.cr0_dss_8bit | mode_bits | (@as(u32, scr) << 8);
}

pub const Controller = struct {
    peri_clk_hz: u32 = default_peri_clk_hz,
    configured: [instance_count]bool = @splat(false),
    last_cr0: [instance_count]u32 = @splat(0),
    last_cpsr: [instance_count]u8 = @splat(0),
    loopback_xor: u8 = 0,
    tx_count: [instance_count]usize = @splat(0),
    bus_ops_index: u8 = 0,
    hardware_mmio: bool = is_cortex_m33,

    pub fn init(peri_clk_hz: u32, hardware_mmio: bool) Controller {
        return .{
            .peri_clk_hz = peri_clk_hz,
            .hardware_mmio = hardware_mmio and is_cortex_m33,
        };
    }

    pub fn bind(self: *Controller, out: *spi.Spi) core.Err {
        return spi.bind(out, &vtable, self);
    }

    pub fn asBusOps(self: *Controller) bus_ops.BusOps {
        return .{ .xfer8 = &busXfer8, .ctx = self };
    }

    pub fn configureBus(self: *Controller, index: u8, cfg: spi.Config) core.Err {
        const base = regs.baseFor(index) orelse return core.err_not_found;
        const div = computeClockDiv(self.peri_clk_hz, cfg.clock_hz) orelse return core.err_invalid_arg;
        const cr0 = encodeCr0(cfg.mode, div.scr) orelse return core.err_invalid_arg;

        self.last_cpsr[index] = div.cpsr;
        self.last_cr0[index] = cr0;
        self.configured[index] = true;

        if (self.hardware_mmio) {
            @as(*volatile u32, @ptrFromInt(base + regs.cr1_off)).* = 0;
            @as(*volatile u32, @ptrFromInt(base + regs.cpsr_off)).* = div.cpsr;
            @as(*volatile u32, @ptrFromInt(base + regs.cr0_off)).* = cr0;
            @as(*volatile u32, @ptrFromInt(base + regs.cr1_off)).* = regs.cr1_sse_bit;
        }
        return core.ok;
    }

    pub fn transferByte(self: *Controller, index: u8, tx: u8) !u8 {
        const base = regs.baseFor(index) orelse return error.NotFound;
        if (!self.configured[index]) return error.InvalidState;
        self.tx_count[index] += 1;

        if (self.hardware_mmio) {
            while ((@as(*volatile u32, @ptrFromInt(base + regs.sr_off)).* & regs.sr_tnf) == 0) {}
            @as(*volatile u32, @ptrFromInt(base + regs.dr_off)).* = tx;
            while ((@as(*volatile u32, @ptrFromInt(base + regs.sr_off)).* & regs.sr_rne) == 0) {}
            return @truncate(@as(*volatile u32, @ptrFromInt(base + regs.dr_off)).*);
        }
        return tx ^ self.loopback_xor;
    }
};

fn ifaceConfigure(ctx: ?*anyopaque, index: u8, cfg: spi.Config) callconv(.c) core.Err {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    return ctrl.configureBus(index, cfg);
}

fn ifaceWrite(ctx: ?*anyopaque, index: u8, bytes: ?[*]const u8, len: usize) callconv(.c) core.Err {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    const ptr = bytes orelse return core.err_invalid_arg;
    for (0..len) |i| {
        _ = ctrl.transferByte(index, ptr[i]) catch |e| return switch (e) {
            error.NotFound => core.err_not_found,
            error.InvalidState => core.err_invalid_state,
        };
    }
    return core.ok;
}

fn ifaceExchange(
    ctx: ?*anyopaque,
    index: u8,
    tx: ?[*]const u8,
    rx: ?[*]u8,
    len: usize,
) callconv(.c) core.Err {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    const tx_p = tx orelse return core.err_invalid_arg;
    const rx_p = rx orelse return core.err_invalid_arg;
    for (0..len) |i| {
        rx_p[i] = ctrl.transferByte(index, tx_p[i]) catch |e| return switch (e) {
            error.NotFound => core.err_not_found,
            error.InvalidState => core.err_invalid_state,
        };
    }
    return core.ok;
}

pub const vtable: spi.Iface = .{
    .configure = &ifaceConfigure,
    .write = &ifaceWrite,
    .exchange = &ifaceExchange,
};

fn busXfer8(ctx: ?*anyopaque, tx: u8, rx: ?*u8) callconv(.c) u16 {
    const ctrl: *Controller = @ptrCast(@alignCast(ctx orelse return core.err_invalid_arg));
    const got = ctrl.transferByte(ctrl.bus_ops_index, tx) catch |e| return switch (e) {
        error.NotFound => core.err_not_found,
        error.InvalidState => core.err_invalid_state,
    };
    if (rx) |slot| slot.* = got;
    return core.ok;
}

test "PL022 SPI clock divider keeps actual clock <= target" {
    const div = computeClockDiv(150_000_000, 1_000_000).?;
    const actual = 150_000_000 / (@as(u32, div.cpsr) * (@as(u32, div.scr) + 1));
    try std.testing.expect(actual <= 1_000_000);
    try std.testing.expect(actual >= 900_000);
}

test "RP2350 SPI adapter binds to fw_if_api.spi and BusOps" {
    var ctrl = Controller.init(default_peri_clk_hz, false);
    ctrl.loopback_xor = 0x55;
    var handle: spi.Spi = .{ .iface = null, .ctx = null, .bound = false };
    try std.testing.expectEqual(core.ok, ctrl.bind(&handle));

    try std.testing.expectEqual(
        core.ok,
        spi.configure(&handle, 0, .{ .clock_hz = 1_000_000, .mode = spi.Mode.mode_3 }),
    );
    try std.testing.expect((ctrl.last_cr0[0] & (regs.cr0_spo_bit | regs.cr0_sph_bit)) != 0);

    const tx = [_]u8{ 0xAA, 0x0F };
    var rx = [_]u8{ 0, 0 };
    try std.testing.expectEqual(core.ok, spi.exchange(&handle, 0, &tx, &rx, tx.len));
    try std.testing.expectEqual(@as(u8, 0xFF), rx[0]);
    try std.testing.expectEqual(@as(u8, 0x5A), rx[1]);

    const ops = ctrl.asBusOps();
    var single: u8 = 0;
    try std.testing.expectEqual(core.ok, ops.xfer8.?(ops.ctx, 0x10, &single));
    try std.testing.expectEqual(@as(u8, 0x45), single);
}

test "inline spi encodeCr0 validates modes 0..3 and rejects invalid mode" {
    const m0 = encodeCr0(spi.Mode.mode_0, 0).?;
    const m3 = encodeCr0(spi.Mode.mode_3, 7).?;
    try std.testing.expectEqual(regs.cr0_dss_8bit, m0);
    try std.testing.expectEqual(regs.cr0_dss_8bit | regs.cr0_spo_bit | regs.cr0_sph_bit | (@as(u32, 7) << 8), m3);
    try std.testing.expect(encodeCr0(99, 0) == null);
}
