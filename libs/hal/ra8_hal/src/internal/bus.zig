//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure External Bus Controller (`BUS` / `BSC`) driver: CS0..CS7 configuration,
//! bus priority arbitration, `BUSSAR`, and `BUSERRADD`/`BUSERRSTAT` diagnostics
//! (`RA8FW-2470`, `RA8FW-2683`).

const std = @import("std");
const hal_options = @import("ra8_hal_options");
const regs = @import("ra8_regs");
const r = regs.bus;
const device_map = regs.device_map;
const periph_alias = @import("periph_alias.zig");
const mmio_bus = @import("mmio_bus.zig");

pub const active_device: device_map.Ra8Device = if (@hasDecl(hal_options, "mcu_variant"))
    device_map.resolveDevice(hal_options.mcu_variant)
else
    .ra8d2;
pub const periph_ns_alias: bool = hal_options.periph_ns_alias;

pub fn baseAddrFor(dev: device_map.Ra8Device, ns: bool) usize {
    return periph_alias.of(device_map.mapFor(dev).bus_base, ns);
}

pub const base_addr: usize = baseAddrFor(active_device, periph_ns_alias);
pub const DefaultHw = mmio_bus.FixedMmio(base_addr);

pub fn defaultHw() DefaultHw {
    return .{};
}

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;

pub const BusWidth = enum(u8) {
    bits_16 = 0,
    bits_8 = 2,
};

pub const CsConfig = struct {
    cs: u8,
    width: BusWidth = .bits_16,
    enable: bool = true,
    multiplexed: bool = false,
    mod_reg: u16 = 0,
    rec_reg: u16 = 0,
    wcr1: u32 = 0x0404_0404,
    wcr2: u32 = 0x0000_0000,
};

pub const BusError = struct {
    occurred: bool,
    is_write: bool,
    fault_addr: u32,
};

pub fn configureCs(hw: anytype, cfg: CsConfig) u16 {
    if (cfg.cs >= r.ra8_bus_cs_count) return invalid_arg;
    const step = @as(usize, cfg.cs) * r.cs_stride;
    var cr: u16 = @as(u16, @backingInt(cfg.width)) << 4;
    if (cfg.enable) cr |= r.cscr_op_enable;
    if (cfg.multiplexed) cr |= r.cscr_mpxen;
    hw.write16(r.off_cs0cr + step, cr);
    hw.write16(r.off_cs0rec + step, cfg.rec_reg);
    hw.write16(r.off_cs0mod + step, cfg.mod_reg);
    hw.write32(r.off_cs0wcr1 + step, cfg.wcr1);
    hw.write32(r.off_cs0wcr2 + step, cfg.wcr2);
    return ok;
}

pub fn setSecurityAttribution(hw: anytype, bussar: u32) void {
    hw.write32(r.off_bussar, bussar);
}

pub fn setArbitration(hw: anytype, master_idx: u8, priority_cfg: u16) u16 {
    if (master_idx >= r.ra8_bus_err_master_count) return invalid_arg;
    hw.write16(r.off_busmcnt_base + @as(usize, master_idx) * 4, priority_cfg);
    return ok;
}

pub fn readBusError(hw: anytype, master_idx: u8, out: *BusError) u16 {
    if (master_idx >= r.ra8_bus_err_master_count) return invalid_arg;
    const step = @as(usize, master_idx) * r.buserr_stride;
    const stat = hw.read8(r.off_buserrstat_base + step);
    out.* = .{
        .occurred = (stat & r.buserrstat_errstat) != 0,
        .is_write = (stat & r.buserrstat_accstat_write) != 0,
        .fault_addr = hw.read32(r.off_buserradd_base + step),
    };
    return ok;
}

pub fn clearBusError(hw: anytype, master_idx: u8) u16 {
    if (master_idx >= r.ra8_bus_err_master_count) return invalid_arg;
    const step = @as(usize, master_idx) * r.buserr_stride;
    hw.write8(r.off_buserrstat_base + step, 0);
    return ok;
}

pub fn configureCsHw(cfg: CsConfig) u16 {
    return configureCs(defaultHw(), cfg);
}

pub fn setSecurityAttributionHw(bussar: u32) void {
    setSecurityAttribution(defaultHw(), bussar);
}

pub fn setArbitrationHw(master_idx: u8, priority_cfg: u16) u16 {
    return setArbitration(defaultHw(), master_idx, priority_cfg);
}

pub fn readBusErrorHw(master_idx: u8, out: *BusError) u16 {
    return readBusError(defaultHw(), master_idx, out);
}

pub fn clearBusErrorHw(master_idx: u8) u16 {
    return clearBusError(defaultHw(), master_idx);
}

const MockHw = struct {
    mem8: [0x1000]u8 = @splat(0),
    mem16: [0x800]u16 = @splat(0),
    mem32: [0x400]u32 = @splat(0),
    pub fn read8(self: *const MockHw, off: usize) u8 {
        return self.mem8[off];
    }
    pub fn read32(self: *const MockHw, off: usize) u32 {
        return self.mem32[off / 4];
    }
    pub fn write8(self: *MockHw, off: usize, v: u8) void {
        self.mem8[off] = v;
    }
    pub fn write16(self: *MockHw, off: usize, v: u16) void {
        self.mem16[off / 2] = v;
    }
    pub fn write32(self: *MockHw, off: usize, v: u32) void {
        self.mem32[off / 4] = v;
    }
};

test "bus/bsc CS0..CS7 config, arbitration, BUSSAR, and BUSERRADD/STAT" {
    var hw = MockHw{};
    try std.testing.expectEqual(invalid_arg, configureCs(&hw, .{ .cs = 8 }));
    try std.testing.expectEqual(ok, configureCs(&hw, .{
        .cs = 3,
        .width = .bits_8,
        .wcr1 = 0x0202_0202,
    }));
    const step = 3 * r.cs_stride;
    try std.testing.expectEqual(@as(u16, r.cscr_bsiz_8bit | r.cscr_op_enable), hw.mem16[(r.off_cs0cr + step) / 2]);
    try std.testing.expectEqual(@as(u32, 0x0202_0202), hw.mem32[(r.off_cs0wcr1 + step) / 4]);

    setSecurityAttribution(&hw, 0x00FF);
    try std.testing.expectEqual(@as(u32, 0x00FF), hw.read32(r.off_bussar));
    try std.testing.expectEqual(ok, setArbitration(&hw, 0, 0x0001));

    const err_off = 2 * r.buserr_stride;
    hw.mem8[r.off_buserrstat_base + err_off] = r.buserrstat_errstat | r.buserrstat_accstat_write;
    hw.mem32[(r.off_buserradd_base + err_off) / 4] = 0x6200_1234;
    var be: BusError = undefined;
    try std.testing.expectEqual(ok, readBusError(&hw, 2, &be));
    try std.testing.expect(be.occurred and be.is_write);
    try std.testing.expectEqual(@as(u32, 0x6200_1234), be.fault_addr);
    try std.testing.expectEqual(ok, clearBusError(&hw, 2));
    try std.testing.expectEqual(ok, readBusError(&hw, 2, &be));
    try std.testing.expect(!be.occurred);
}

test "bus DefaultHw resolves device_map BUS base across all 4 MCUs and NS alias" {
    inline for ([_]device_map.Ra8Device{ .ra8d2, .ra8p1, .ra8e1, .ra4t1 }) |dev| {
        try std.testing.expectEqual(@as(usize, 0x4000_3000), baseAddrFor(dev, false));
        try std.testing.expectEqual(@as(usize, 0x5000_3000), baseAddrFor(dev, true));
    }
    _ = defaultHw();
}
