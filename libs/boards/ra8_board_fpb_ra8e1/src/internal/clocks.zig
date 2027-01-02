//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Clock tree bring-up for FPB-RA8E1 (`R7FA8E1AFDCFB`, R01UH1129EJ0110) using
//! `ra8_hal.mmio`, `ra8_hal.fcache`, `ra8_hal.regs.system`, and `ra8_hal.regs.cgc`.

const std = @import("std");
const hal = @import("ra8_hal");
const hooks = @import("hooks.zig");
const vocab = @import("vocab.zig");

const dev_map = hal.regs.device_map.mapFor(.ra8e1);
const sys_regs = hal.regs.system;
const cgc_regs = hal.regs.cgc;

const off_hococr2: usize = 0x037;
const off_pllccr_ra8e1: usize = 0x028;
const off_vbtictlr: usize = 0xC4C;

const prcr_unlock_cgc_lpm: u16 = sys_regs.ra8_prcr_key | sys_regs.ra8_prcr_grp0_cgc | sys_regs.ra8_prcr_grp1_lpm;
const prcr_lock: u16 = sys_regs.ra8_prcr_lock_all;
const hoco_48mhz: u8 = 0x07;
const oscsf_hocosf: u8 = @as(u8, 1) << sys_regs.ra8_oscsf_bit_hocosf;
const oscsf_pll1sf: u8 = @as(u8, 1) << sys_regs.ra8_oscsf_bit_pll1sf;

pub const hoco_48m_hz: u32 = 48_000_000;
pub const pll_360m_hz: u32 = 360_000_000;
pub const pll_360m_pclka_hz: u32 = 90_000_000;

pub const Rates = hooks.ClockRates;

var cur_sysclk_hz: u32 = hoco_48m_hz;
var cur_pclka_hz: u32 = hoco_48m_hz;

pub fn sysclkHz() u32 {
    return cur_sysclk_hz;
}

pub fn pclkaHz() u32 {
    return cur_pclka_hz;
}

pub fn getClockHz(id: u32, out_hz: *u32) u16 {
    out_hz.* = switch (id) {
        vocab.ClockId.cpuclk0 => cur_sysclk_hz,
        vocab.ClockId.pclka,
        vocab.ClockId.pclkb,
        vocab.ClockId.pclkc,
        vocab.ClockId.pclkd,
        vocab.ClockId.pclke,
        => cur_pclka_hz,
        else => return vocab.Err.invalid_arg,
    };
    return vocab.Err.ok;
}

pub fn initHoco48mWith(sysc_hw: anytype, fcache_hw: anytype) void {
    sysc_hw.write16(dev_map.prcr_off, prcr_unlock_cgc_lpm);
    sysc_hw.write8(off_vbtictlr, 0x00);
    _ = hal.fcache.setWaitStates(fcache_hw, 0);
    sysc_hw.write8(sys_regs.ra8_sys_off_sckscr, cgc_regs.ra8_cksel_moco);
    sysc_hw.write8(sys_regs.ra8_sys_off_hococr, 0x01);
    while ((sysc_hw.read8(sys_regs.ra8_sys_off_oscsf) & oscsf_hocosf) != 0) {}
    sysc_hw.write8(off_hococr2, hoco_48mhz);
    sysc_hw.write8(sys_regs.ra8_sys_off_hococr, 0x00);
    while ((sysc_hw.read8(sys_regs.ra8_sys_off_oscsf) & oscsf_hocosf) == 0) {}
    sysc_hw.write32(sys_regs.ra8_sys_off_sckdivcr, 0x0000_0000);
    sysc_hw.write8(sys_regs.ra8_sys_off_sckdivcr2, 0x00);
    sysc_hw.write8(sys_regs.ra8_sys_off_sckscr, cgc_regs.ra8_cksel_hoco);
    _ = sysc_hw.read8(sys_regs.ra8_sys_off_sckscr);
    sysc_hw.write16(dev_map.prcr_off, prcr_lock);
    cur_sysclk_hz = hoco_48m_hz;
    cur_pclka_hz = hoco_48m_hz;
}

pub fn initPll360mWith(sysc_hw: anytype, fcache_hw: anytype) void {
    initHoco48mWith(sysc_hw, fcache_hw);
    sysc_hw.write16(dev_map.prcr_off, prcr_unlock_cgc_lpm);
    _ = hal.fcache.setWaitStates(fcache_hw, 5);
    sysc_hw.write8(sys_regs.ra8_sys_off_pllcr, 0x01);
    while ((sysc_hw.read8(sys_regs.ra8_sys_off_oscsf) & oscsf_pll1sf) != 0) {}
    sysc_hw.write16(off_pllccr_ra8e1, (1 << 4) | 0x03 | (@as(u16, 59) << 8));
    sysc_hw.write8(sys_regs.ra8_sys_off_pllcr, 0x00);
    while ((sysc_hw.read8(sys_regs.ra8_sys_off_oscsf) & oscsf_pll1sf) == 0) {}
    sysc_hw.write32(sys_regs.ra8_sys_off_sckdivcr, 0x0002_1222);
    sysc_hw.write8(sys_regs.ra8_sys_off_sckscr, cgc_regs.ra8_cksel_pll1);
    _ = sysc_hw.read8(sys_regs.ra8_sys_off_sckscr);
    sysc_hw.write16(dev_map.prcr_off, prcr_lock);
    cur_sysclk_hz = pll_360m_hz;
    cur_pclka_hz = pll_360m_pclka_hz;
}

pub fn initHoco48m() void {
    initHoco48mWith(
        hal.mmio.FixedMmio(dev_map.sysc_base){},
        hal.mmio.FixedMmio(dev_map.fcache_base){},
    );
}

pub fn initPll360m() void {
    initPll360mWith(
        hal.mmio.FixedMmio(dev_map.sysc_base){},
        hal.mmio.FixedMmio(dev_map.fcache_base){},
    );
}

pub fn init(out_rates: ?*Rates) u16 {
    if (hooks.get().bringup_clocks_init) |cb| {
        var r: Rates = .{};
        const err = cb(&r);
        if (err == vocab.Err.ok) {
            cur_sysclk_hz = r.cpuclk0_hz;
            cur_pclka_hz = r.pclka_hz;
            if (out_rates) |dst| dst.* = r;
        }
        return err;
    }
    initHoco48m();
    if (out_rates) |dst| {
        dst.* = .{ .cpuclk0_hz = cur_sysclk_hz, .pclka_hz = cur_pclka_hz };
    }
    return vocab.Err.ok;
}

test "FPB-RA8E1 HOCO 48M and PLL 360M clock sequences program SYSC/FCACHE and re-lock PRCR" {
    const FakeSysc = struct {
        prcr: u16 = 0,
        vbtictlr: u8 = 0xFF,
        sckscr: u8 = 0x01,
        hococr: u8 = 0x01,
        hococr2: u8 = 0,
        oscsf: u8 = 0,
        sckdivcr: u32 = 0xFFFF_FFFF,
        sckdivcr2: u8 = 0xFF,
        pllcr: u8 = 0x01,
        pllccr: u16 = 0,

        pub fn read8(self: *@This(), off: usize) u8 {
            return switch (off) {
                sys_regs.ra8_sys_off_sckscr => self.sckscr,
                sys_regs.ra8_sys_off_oscsf => self.oscsf,
                else => 0,
            };
        }
        pub fn write8(self: *@This(), off: usize, v: u8) void {
            switch (off) {
                off_vbtictlr => self.vbtictlr = v,
                sys_regs.ra8_sys_off_sckscr => self.sckscr = v,
                sys_regs.ra8_sys_off_hococr => {
                    self.hococr = v;
                    if (v == 0) self.oscsf |= oscsf_hocosf else self.oscsf &= ~oscsf_hocosf;
                },
                off_hococr2 => self.hococr2 = v,
                sys_regs.ra8_sys_off_sckdivcr2 => self.sckdivcr2 = v,
                sys_regs.ra8_sys_off_pllcr => {
                    self.pllcr = v;
                    if (v == 0) self.oscsf |= oscsf_pll1sf else self.oscsf &= ~oscsf_pll1sf;
                },
                else => {},
            }
        }
        pub fn write16(self: *@This(), off: usize, v: u16) void {
            if (off == dev_map.prcr_off) self.prcr = v & 0x00FF;
            if (off == off_pllccr_ra8e1) self.pllccr = v;
        }
        pub fn write32(self: *@This(), off: usize, v: u32) void {
            if (off == sys_regs.ra8_sys_off_sckdivcr) self.sckdivcr = v;
        }
    };
    const FakeFcache = struct {
        flwt: u8 = 0xFF,
        pub fn write8(self: *@This(), off: usize, v: u8) void {
            if (off == hal.regs.fcache.off_flwt) self.flwt = v;
        }
    };

    var sysc = FakeSysc{};
    var fc = FakeFcache{};
    initHoco48mWith(&sysc, &fc);
    try std.testing.expectEqual(@as(u8, 0), fc.flwt);
    try std.testing.expectEqual(@as(u8, hoco_48mhz), sysc.hococr2);
    try std.testing.expectEqual(@as(u8, cgc_regs.ra8_cksel_hoco), sysc.sckscr);
    try std.testing.expectEqual(@as(u16, 0), sysc.prcr);
    try std.testing.expectEqual(hoco_48m_hz, sysclkHz());

    initPll360mWith(&sysc, &fc);
    try std.testing.expectEqual(@as(u8, 5), fc.flwt);
    try std.testing.expectEqual(@as(u8, cgc_regs.ra8_cksel_pll1), sysc.sckscr);
    try std.testing.expectEqual(@as(u16, 0), sysc.prcr);
    try std.testing.expectEqual(pll_360m_hz, sysclkHz());
    try std.testing.expectEqual(pll_360m_pclka_hz, pclkaHz());

    var hz: u32 = 0;
    try std.testing.expectEqual(vocab.Err.ok, getClockHz(vocab.ClockId.cpuclk0, &hz));
    try std.testing.expectEqual(pll_360m_hz, hz);
    try std.testing.expectEqual(vocab.Err.invalid_arg, getClockHz(99, &hz));
}
