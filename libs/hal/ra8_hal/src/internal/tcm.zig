//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure TCM wait-state, ECC reporting, and security boundary driver (`RA8FW-2469`).

const std = @import("std");
const r = @import("ra8_regs").tcm;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;

pub const EccStatus = struct {
    single_bit_flags: u32,
    double_bit_flags: u32,
};

pub fn setWaitStates(hw: anytype, wait_cycles: u8) u16 {
    if (wait_cycles > 3) return invalid_arg;
    hw.write8(r.off_tcmprcr, r.prcr_unlock);
    hw.write8(r.off_tcmwtcr, wait_cycles);
    hw.write8(r.off_tcmprcr, r.prcr_lock);
    return ok;
}

pub fn configureEcc(hw: anytype, mode: u8, nmi_on_err: bool) u16 {
    if (mode != r.ecc_mode_disable and mode != r.ecc_mode_enable_no_correct and mode != r.ecc_mode_enable_correct) {
        return invalid_arg;
    }
    hw.write8(r.off_tcmprcr, r.prcr_unlock);
    hw.write8(r.off_tcmeccmode, mode);
    hw.write8(r.off_tcmeccoad, if (nmi_on_err) 1 else 0);
    hw.write8(r.off_tcmprcr, r.prcr_lock);
    return ok;
}

pub fn readEccStatus(hw: anytype) EccStatus {
    return .{
        .single_bit_flags = hw.read32(r.off_tcmecc1st),
        .double_bit_flags = hw.read32(r.off_tcmecc2st),
    };
}

pub fn clearEccStatus(hw: anytype, mask1: u32, mask2: u32) void {
    hw.write32(r.off_tcmecc1stclr, mask1);
    hw.write32(r.off_tcmecc2stclr, mask2);
}

pub fn configureSecurity(hw: anytype, tcmsar: u32, ctcm_boundary: u32, stcm_boundary: u32) u16 {
    if ((ctcm_boundary & 0x3FF) != 0 or (stcm_boundary & 0x3FF) != 0) return invalid_arg;
    hw.write32(r.off_tcmsar, tcmsar);
    hw.write32(r.off_tcmsabarc, ctcm_boundary);
    hw.write32(r.off_tcmsabars, stcm_boundary);
    return ok;
}

const MockHw = struct {
    regs8: [0x50]u8 = @splat(0),
    regs32: [0x20]u32 = @splat(0),
    pub fn read32(self: *const MockHw, off: usize) u32 {
        return self.regs32[off / 4];
    }
    pub fn write32(self: *MockHw, off: usize, v: u32) void {
        self.regs32[off / 4] = v;
        if (off == r.off_tcmecc1stclr) self.regs32[r.off_tcmecc1st / 4] &= ~v;
        if (off == r.off_tcmecc2stclr) self.regs32[r.off_tcmecc2st / 4] &= ~v;
    }
    pub fn write8(self: *MockHw, off: usize, v: u8) void {
        self.regs8[off] = v;
    }
};

test "tcm wait states, ECC reporting/clear, and security boundaries" {
    var hw = MockHw{};
    try std.testing.expectEqual(invalid_arg, setWaitStates(&hw, 4));
    try std.testing.expectEqual(ok, setWaitStates(&hw, 1));
    try std.testing.expectEqual(@as(u8, 1), hw.regs8[r.off_tcmwtcr]);

    try std.testing.expectEqual(ok, configureEcc(&hw, r.ecc_mode_enable_correct, true));
    hw.regs32[r.off_tcmecc1st / 4] = 0x1;
    hw.regs32[r.off_tcmecc2st / 4] = 0x2;
    const st = readEccStatus(&hw);
    try std.testing.expectEqual(@as(u32, 0x1), st.single_bit_flags);
    try std.testing.expectEqual(@as(u32, 0x2), st.double_bit_flags);
    clearEccStatus(&hw, 0x1, 0x2);
    try std.testing.expectEqual(@as(u32, 0), readEccStatus(&hw).single_bit_flags);

    try std.testing.expectEqual(invalid_arg, configureSecurity(&hw, 0, 0x100, 0));
    try std.testing.expectEqual(ok, configureSecurity(&hw, 0x3, 0x0001_0000, 0x2001_0000));
    try std.testing.expectEqual(@as(u32, 0x0001_0000), hw.read32(r.off_tcmsabarc));
    try std.testing.expectEqual(@as(u32, 0x2001_0000), hw.read32(r.off_tcmsabars));
}
