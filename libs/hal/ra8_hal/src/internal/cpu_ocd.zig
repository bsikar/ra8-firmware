//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure `CPU_OCD` / CoreSight ETM trace control driver (`RA8FW-2469`).

const std = @import("std");
const r = @import("ra8_regs").cpu_ocd;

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
