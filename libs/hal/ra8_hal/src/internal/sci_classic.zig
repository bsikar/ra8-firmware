//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure classic 8-bit SCI UART driver for RA4T1 (`RA8FW-2475`).

const std = @import("std");
const r = @import("ra8_regs").sci_classic;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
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
