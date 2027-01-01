//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure 12-bit SAR ADC (`ADC12`) driver for RA4T1 and RA8E1 (`RA8FW-2475`).

const std = @import("std");
const r = @import("ra8_regs").adc12;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const hw_timeout: u16 = 0x203;

pub const poll_limit: u32 = 200_000;

pub const Config = struct {
    channel_mask: u32,
    continuous: bool = false,
    left_align: bool = false,
    auto_clear: bool = false,
};

pub fn init(hw: anytype, cfg: Config) u16 {
    if (cfg.channel_mask == 0 or (cfg.channel_mask >> r.ra8_adc12_channel_count) != 0) return invalid_arg;
    hw.write16(r.off_adcsr, if (cfg.continuous) r.adcsr_adcs_continuous else r.adcsr_adcs_single);
    hw.write16(r.off_adansa0, @truncate(cfg.channel_mask));
    hw.write16(r.off_adansa1, @truncate(cfg.channel_mask >> 16));
    var adcer: u16 = 0;
    if (cfg.left_align) adcer |= r.adcer_adfmt_left;
    if (cfg.auto_clear) adcer |= r.adcer_ace;
    hw.write16(r.off_adcer, adcer);
    return ok;
}

pub fn startAndRead(hw: anytype, channel: u8, out_raw: *u16) u16 {
    if (channel >= r.ra8_adc12_channel_count) return invalid_arg;
    hw.write16(r.off_adcsr, hw.read16(r.off_adcsr) | r.adcsr_adst);
    var i: u32 = 0;
    while (i < poll_limit) : (i += 1) {
        if ((hw.read16(r.off_adcsr) & r.adcsr_adst) == 0) {
            out_raw.* = hw.read16(r.off_addr0 + @as(usize, channel) * 2);
            return ok;
        }
    }
    return hw_timeout;
}

const MockHw = struct {
    regs: [0x100]u16 = @splat(0),
    auto_finish: bool = true,
    pub fn read16(self: *const MockHw, off: usize) u16 {
        return self.regs[off / 2];
    }
    pub fn write16(self: *MockHw, off: usize, v: u16) void {
        self.regs[off / 2] = if (off == r.off_adcsr and self.auto_finish) (v & ~r.adcsr_adst) else v;
    }
};

test "adc12 init, channel validation, and conversion read" {
    var hw = MockHw{};
    try std.testing.expectEqual(invalid_arg, init(&hw, .{ .channel_mask = 0 }));
    try std.testing.expectEqual(ok, init(&hw, .{ .channel_mask = (1 << 0) | (1 << 17), .left_align = true }));
    try std.testing.expectEqual(@as(u16, 1), hw.read16(r.off_adansa0));
    try std.testing.expectEqual(@as(u16, 2), hw.read16(r.off_adansa1));
    try std.testing.expectEqual(r.adcer_adfmt_left, hw.read16(r.off_adcer));

    hw.regs[(r.off_addr0 + 4) / 2] = 0x0ABC;
    var sample: u16 = 0;
    try std.testing.expectEqual(ok, startAndRead(&hw, 2, &sample));
    try std.testing.expectEqual(@as(u16, 0x0ABC), sample);
    try std.testing.expectEqual(invalid_arg, startAndRead(&hw, 28, &sample));
}
