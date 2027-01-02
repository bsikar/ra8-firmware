//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure `CPU_OCD` / CoreSight ETM trace control driver (`RA8FW-2469`, `RA8FW-2683`).

const std = @import("std");
const hal_options = @import("ra8_hal_options");
const regs = @import("ra8_regs");
const r = regs.cpu_ocd;
const device_map = regs.device_map;
const periph_alias = @import("periph_alias.zig");
const mmio_bus = @import("mmio_bus.zig");

pub const active_device: device_map.Ra8Device = if (@hasDecl(hal_options, "mcu_variant"))
    device_map.resolveDevice(hal_options.mcu_variant)
else
    .ra8d2;
pub const periph_ns_alias: bool = hal_options.periph_ns_alias;

pub fn baseAddrFor(dev: device_map.Ra8Device, ns: bool) usize {
    return periph_alias.of(device_map.mapFor(dev).cpu_ocd_base, ns);
}

pub const base_addr: usize = baseAddrFor(active_device, periph_ns_alias);
pub const DefaultHw = mmio_bus.FixedMmio(base_addr);

pub fn defaultHw() DefaultHw {
    return .{};
}

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;

pub fn unlock(hw: anytype) void {
    hw.write32(r.off_lar, r.coresight_lar_unlock_key);
}

pub fn lock(hw: anytype) void {
    hw.write32(r.off_lar, 0);
}

pub fn isLocked(hw: anytype) bool {
    return (hw.read32(r.off_lsr) & r.lsr_slk_locked) != 0;
}

pub fn configureTraceClock(hw: anytype, enable: bool, div_code: u8) u16 {
    if (div_code > 7) return invalid_arg;
    const val: u32 = (if (enable) r.trclkcr_en else 0) | (@as(u32, div_code) << 4);
    hw.write32(r.off_trclkcr, val);
    return ok;
}

pub fn setTraceEnabled(hw: anytype, enable: bool) void {
    const cur = hw.read32(r.off_mcuctl);
    hw.write32(r.off_mcuctl, if (enable) (cur | r.mcuctl_treen) else (cur & ~r.mcuctl_treen));
}

pub fn unlockHw() void {
    unlock(defaultHw());
}

pub fn lockHw() void {
    lock(defaultHw());
}

pub fn isLockedHw() bool {
    return isLocked(defaultHw());
}

pub fn configureTraceClockHw(enable: bool, div_code: u8) u16 {
    return configureTraceClock(defaultHw(), enable, div_code);
}

pub fn setTraceEnabledHw(enable: bool) void {
    setTraceEnabled(defaultHw(), enable);
}

const MockHw = struct {
    mcuctl: u32 = 0,
    trclkcr: u32 = 0,
    lsr: u32 = r.lsr_slk_locked,
    pub fn read32(self: *const MockHw, off: usize) u32 {
        return switch (off) {
            r.off_mcuctl => self.mcuctl,
            r.off_trclkcr => self.trclkcr,
            r.off_lsr => self.lsr,
            else => 0,
        };
    }
    pub fn write32(self: *MockHw, off: usize, v: u32) void {
        switch (off) {
            r.off_mcuctl => self.mcuctl = v,
            r.off_trclkcr => self.trclkcr = v,
            r.off_lar => self.lsr = if (v == r.coresight_lar_unlock_key) 0 else r.lsr_slk_locked,
            else => {},
        }
    }
};

test "cpu_ocd unlock, trace clock, and trace enable" {
    var hw = MockHw{};
    try std.testing.expect(isLocked(&hw));
    unlock(&hw);
    try std.testing.expect(!isLocked(&hw));
    try std.testing.expectEqual(invalid_arg, configureTraceClock(&hw, true, 8));
    try std.testing.expectEqual(ok, configureTraceClock(&hw, true, 2));
    try std.testing.expectEqual(@as(u32, r.trclkcr_en | (2 << 4)), hw.trclkcr);
    setTraceEnabled(&hw, true);
    try std.testing.expectEqual(r.mcuctl_treen, hw.mcuctl);
    lock(&hw);
    try std.testing.expect(isLocked(&hw));
}

test "cpu_ocd DefaultHw resolves device_map CPU_OCD base across all 4 MCUs and NS alias" {
    inline for ([_]device_map.Ra8Device{ .ra8d2, .ra8p1, .ra8e1, .ra4t1 }) |dev| {
        try std.testing.expectEqual(@as(usize, 0x4001_1000), baseAddrFor(dev, false));
        try std.testing.expectEqual(@as(usize, 0x5001_1000), baseAddrFor(dev, true));
    }
    _ = defaultHw();
}
