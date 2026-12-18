//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CANFD Transmitter Delay Compensation (RA8FW-532, ported from
//! ra8_canfd_tdc.c). The register values match inc/ra8_canfd_regs.h.

/// CANFD channel bases (`k_ra8_canfd0_base_addr`, `k_ra8_canfd1_base_addr`).
/// HUM Ch 41 p 2702.
pub const channel_bases = [_]usize{ 0x4038_0000, 0x4038_2000 };
/// CFDC2[0].FDCFG: CFDC2 at 0x100, FDCFG at +0x04. HUM Ch 41 "CFDCnFDCFG" p 2788.
pub const off_fdcfg: usize = 0x104;

/// TDCO[14:8]: 7-bit offset (`k_ra8_fdcfg_mask_tdco`, `k_ra8_fdcfg_shift_tdco`).
pub const tdco_mask: u32 = 0x7F;
pub const tdco_shift: u5 = 8;
/// TDCOC[15]: use TDCO instead of the measured value.
const tdcoc: u32 = 1 << 15;
/// TDE[16]: TDC enable.
const tde: u32 = 1 << 16;
/// Largest TDCO (`k_ra8_canfd_tdc_offset_max`).
pub const offset_max: u8 = 127;

/// `ra8_canfd_tdc_cfg_t` (inc/ra8_canfd.h).
pub const Cfg = extern struct {
    enable: bool,
    manual: bool,
    offset: u8,
};

/// The channel's register block base, or null when out of range.
pub fn channelBase(channel: u8) ?usize {
    if (channel >= channel_bases.len) return null;
    return channel_bases[channel];
}

pub const Error = error{ NullCfg, ChannelOutOfRange, OffsetTooLarge };

/// The guards `ra8_canfd_set_tdc` runs before touching a register, in its
/// order: a null cfg, then the channel, then the offset. Returns the
/// channel's base.
pub fn validate(channel: u8, cfg: ?*const Cfg) Error!usize {
    const config = cfg orelse return error.NullCfg;
    const base = channelBase(channel) orelse return error.ChannelOutOfRange;
    if (config.offset > offset_max) return error.OffsetTooLarge;
    return base;
}

/// FDCFG after applying `cfg` to `old`. FDOE, REFE, CLOE, ESIC and EOCCFG are
/// kept; TDE, TDCOC and the TDCO slot are cleared, then re-stamped when
/// enabled.
pub fn fdcfgValue(old: u32, cfg: Cfg) u32 {
    var value = old & ~(tde | tdcoc | (tdco_mask << tdco_shift));
    if (cfg.enable) {
        value |= tde;
        value |= (@as(u32, cfg.offset) & tdco_mask) << tdco_shift;
        if (cfg.manual) value |= tdcoc;
    }
    return value;
}

// --- tests ---

const std = @import("std");
const tdc = @This();

test "both channels resolve and a third does not" {
    try std.testing.expectEqual(@as(?usize, 0x4038_0000), tdc.channelBase(0));
    try std.testing.expectEqual(@as(?usize, 0x4038_2000), tdc.channelBase(1));
    try std.testing.expectEqual(@as(?usize, null), tdc.channelBase(2));
}

test "manual mode stamps TDE, TDCOC and the offset" {
    const value = tdc.fdcfgValue(0, .{ .enable = true, .manual = true, .offset = 5 });
    try std.testing.expectEqual(tdc.tde | tdc.tdcoc | (5 << 8), value);
}

test "measured mode stamps TDE and the offset but not TDCOC" {
    const value = tdc.fdcfgValue(0, .{ .enable = true, .manual = false, .offset = 0x7F });
    try std.testing.expectEqual(tdc.tde | (0x7F << 8), value);
}

test "disabling clears the TDC fields and keeps every other bit" {
    const others: u32 = 0xFFFE_00FF;
    const old = others | tdc.tde | tdc.tdcoc | (0x7F << 8);
    try std.testing.expectEqual(others, tdc.fdcfgValue(old, .{ .enable = false, .manual = true, .offset = 9 }));
}

test "re-enabling replaces an earlier offset rather than OR-ing into it" {
    const old = tdc.tde | (0x7F << 8);
    try std.testing.expectEqual(tdc.tde | (1 << 8), tdc.fdcfgValue(old, .{ .enable = true, .manual = false, .offset = 1 }));
}

test "the config struct matches ra8_canfd_tdc_cfg_t" {
    try std.testing.expectEqual(@as(usize, 3), @sizeOf(tdc.Cfg));
    try std.testing.expectEqual(@as(usize, 2), @offsetOf(tdc.Cfg, "offset"));
}

test "the guards run in the C order: null cfg, channel, offset" {
    const good: tdc.Cfg = .{ .enable = true, .manual = true, .offset = 127 };
    const big: tdc.Cfg = .{ .enable = true, .manual = true, .offset = 128 };
    try std.testing.expectError(error.NullCfg, tdc.validate(9, null));
    try std.testing.expectError(error.ChannelOutOfRange, tdc.validate(2, &big));
    try std.testing.expectError(error.OffsetTooLarge, tdc.validate(1, &big));
    try std.testing.expectEqual(@as(usize, 0x4038_2000), try tdc.validate(1, &good));
}

test "an offset over the limit is refused even with TDC disabled" {
    const off: tdc.Cfg = .{ .enable = false, .manual = false, .offset = 200 };
    try std.testing.expectError(error.OffsetTooLarge, tdc.validate(0, &off));
}
