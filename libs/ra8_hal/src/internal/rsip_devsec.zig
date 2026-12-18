//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RSIP-E50D device-security path (lifecycle / debug / tamper / DPA arm),
//! RA8FW-1064; replaces ra8_rsip_devsec.c. Fail-closed by contract: the
//! "RSIP security-state" registers below are not documented RA8D2 registers
//! (HUM Ch 51 "Security Features" is a prose feature index and HUM Ch 52
//! "Renesas Secure IP (RSIP-E50D)" has no register map; the real lifecycle /
//! debug-authorisation state lives in the DLM, option-setting memory and
//! SAU), so the guarded command path only round-trips the host register fake.
//! The C keyed that split on `RA8_INSECURE_STUB_CRYPTO ||
//! RA8_OFF_TARGET`; the Zig ABI keys it on the build's hosted-ness. A
//! freestanding (production) image gets every entry point returning
//! not_supported and writing no fabricated state: a security-state query that
//! fabricates a plausible-looking "secure" answer is worse than one that
//! refuses.
//!
//! The logic is generic over `Hw` (read32/write32 on an RSIP offset) so host
//! tests drive a fake register file with no address mapping. `guarded` is
//! false exactly when the caller must be refused.

pub const base: usize = 0x403B_0000;

/// The invented "security-state" window offsets, kept for the guarded host
/// path only. They carry no HUM citation: there is no real register map.
pub const off_ctrl: usize = 0x0000;
const off_tamper_ctrl: usize = 0x0014;
const off_tamper_status: usize = 0x0018;
const off_dpa_ctrl: usize = 0x001C;
const off_life_state: usize = 0x00C0;
const off_debug_level: usize = 0x00C4;

/// CTRL.DPA_ARM bit.
pub const mask_ctrl_dpa_arm: u32 = 0x0000_0008;
/// Union of all tamper sources (k_ra8_rsip_tamper_src_all).
const tamper_src_all: u32 = 0x0007_003F;
/// Highest lifecycle state (k_ra8_rsip_life_rma).
const life_rma: u32 = 5;
/// Highest debug level (k_ra8_rsip_debug_al2).
const debug_al2: u8 = 2;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;
pub const not_supported: u16 = 0x107;

pub fn lifeGet(hw: anytype, guarded: bool, out: *u32) u16 {
    if (!guarded) return not_supported;
    out.* = hw.read32(off_life_state);
    return ok;
}

pub fn lifeAdvance(hw: anytype, guarded: bool, state: u32) u16 {
    if (!guarded) return not_supported;
    if (state > life_rma) return invalid_arg;
    const cur = hw.read32(off_life_state);
    if (state < cur) return invalid_state;
    hw.write32(off_life_state, state);
    return ok;
}

pub fn debugLevelGet(hw: anytype, guarded: bool, out: *u8) u16 {
    if (!guarded) return not_supported;
    out.* = @truncate(hw.read32(off_debug_level));
    return ok;
}

pub fn debugLevelSet(hw: anytype, guarded: bool, level: u8) u16 {
    if (!guarded) return not_supported;
    if (level > debug_al2) return invalid_arg;
    hw.write32(off_debug_level, level);
    return ok;
}

pub fn tamperEnable(hw: anytype, guarded: bool, sources: u32) u16 {
    if (!guarded) return not_supported;
    if ((sources & ~tamper_src_all) != 0) return invalid_arg;
    hw.write32(off_tamper_ctrl, sources);
    return ok;
}

pub fn tamperStatus(hw: anytype, guarded: bool, out: *u32) u16 {
    if (!guarded) return not_supported;
    out.* = hw.read32(off_tamper_status);
    return ok;
}

pub fn tamperAck(hw: anytype, guarded: bool, mask: u32) u16 {
    if (!guarded) return not_supported;
    if (mask == 0) return invalid_arg;
    if ((mask & ~tamper_src_all) != 0) return invalid_arg;
    hw.write32(off_tamper_status, mask);
    return ok;
}

pub fn dpaArm(hw: anytype, guarded: bool, enable: bool) u16 {
    if (!guarded) return not_supported;
    const ctrl = hw.read32(off_ctrl);
    hw.write32(off_ctrl, if (enable) ctrl | mask_ctrl_dpa_arm else ctrl & ~mask_ctrl_dpa_arm);
    hw.write32(off_dpa_ctrl, @intFromBool(enable));
    return ok;
}

// --- tests ---

const std = @import("std");
const devsec = @This();

const Fake = struct {
    const zero: [64]u32 = @splat(0);
    regs: [64]u32 = zero,

    const Hw = struct {
        f: *Fake,
        pub fn read32(h: Hw, off: usize) u32 {
            return h.f.regs[off >> 2];
        }
        pub fn write32(h: Hw, off: usize, value: u32) void {
            h.f.regs[off >> 2] = value;
        }
    };

    fn hw(self: *Fake) Hw {
        return .{ .f = self };
    }
};

const sentinel32: u32 = 0x5A5A_5A5A;
const sentinel8: u8 = 0xA5;

test "fail-closed: every entry point refuses and writes no state" {
    var f = Fake{};
    var out32: u32 = sentinel32;
    var out8: u8 = sentinel8;

    try std.testing.expectEqual(devsec.not_supported, devsec.lifeGet(f.hw(), false, &out32));
    try std.testing.expectEqual(sentinel32, out32);
    try std.testing.expectEqual(devsec.not_supported, devsec.lifeAdvance(f.hw(), false, 0));
    try std.testing.expectEqual(devsec.not_supported, devsec.debugLevelGet(f.hw(), false, &out8));
    try std.testing.expectEqual(@as(u8, sentinel8), out8);
    try std.testing.expectEqual(devsec.not_supported, devsec.debugLevelSet(f.hw(), false, 0));
    try std.testing.expectEqual(devsec.not_supported, devsec.tamperEnable(f.hw(), false, 1));
    try std.testing.expectEqual(devsec.not_supported, devsec.tamperStatus(f.hw(), false, &out32));
    try std.testing.expectEqual(sentinel32, out32);
    try std.testing.expectEqual(devsec.not_supported, devsec.tamperAck(f.hw(), false, 1));
    try std.testing.expectEqual(devsec.not_supported, devsec.dpaArm(f.hw(), false, true));
    try std.testing.expectEqual(Fake.zero, f.regs);
}

test "guarded: lifecycle advances monotonically toward rma" {
    var f = Fake{};
    var out: u32 = 0;
    try std.testing.expectEqual(devsec.ok, devsec.lifeGet(f.hw(), true, &out));
    try std.testing.expectEqual(@as(u32, 0), out);

    try std.testing.expectEqual(devsec.ok, devsec.lifeAdvance(f.hw(), true, devsec.life_rma));
    try std.testing.expectEqual(devsec.ok, devsec.lifeGet(f.hw(), true, &out));
    try std.testing.expectEqual(devsec.life_rma, out);

    // RMA is terminal: anything below the current state is invalid_state,
    // and nothing above it exists.
    try std.testing.expectEqual(devsec.invalid_state, devsec.lifeAdvance(f.hw(), true, 0));
    try std.testing.expectEqual(devsec.invalid_arg, devsec.lifeAdvance(f.hw(), true, devsec.life_rma + 1));
    try std.testing.expectEqual(devsec.life_rma, f.regs[devsec.off_life_state >> 2]);
}

test "guarded: debug level bounds at al2" {
    var f = Fake{};
    var out: u8 = 0;
    try std.testing.expectEqual(devsec.ok, devsec.debugLevelSet(f.hw(), true, devsec.debug_al2));
    try std.testing.expectEqual(devsec.ok, devsec.debugLevelGet(f.hw(), true, &out));
    try std.testing.expectEqual(devsec.debug_al2, out);
    try std.testing.expectEqual(devsec.invalid_arg, devsec.debugLevelSet(f.hw(), true, devsec.debug_al2 + 1));
    try std.testing.expectEqual(devsec.debug_al2, f.regs[devsec.off_debug_level >> 2]);
}

test "guarded: tamper sources stay inside the mask" {
    var f = Fake{};
    try std.testing.expectEqual(devsec.ok, devsec.tamperEnable(f.hw(), true, devsec.tamper_src_all));
    try std.testing.expectEqual(devsec.tamper_src_all, f.regs[devsec.off_tamper_ctrl >> 2]);
    try std.testing.expectEqual(devsec.invalid_arg, devsec.tamperEnable(f.hw(), true, devsec.tamper_src_all | 0x8000_0000));

    try std.testing.expectEqual(devsec.invalid_arg, devsec.tamperAck(f.hw(), true, 0));
    try std.testing.expectEqual(devsec.invalid_arg, devsec.tamperAck(f.hw(), true, devsec.tamper_src_all << 1));
    try std.testing.expectEqual(devsec.ok, devsec.tamperAck(f.hw(), true, 0x0003));
    try std.testing.expectEqual(@as(u32, 0x0003), f.regs[devsec.off_tamper_status >> 2]);
}

test "guarded: dpa arm is a read-modify-write of CTRL" {
    var f = Fake{};
    f.regs[devsec.off_ctrl >> 2] = 0xFFFF_FFF7; // DPA_ARM clear, rest set
    try std.testing.expectEqual(devsec.ok, devsec.dpaArm(f.hw(), true, true));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), f.regs[devsec.off_ctrl >> 2]);
    try std.testing.expectEqual(@as(u32, 1), f.regs[devsec.off_dpa_ctrl >> 2]);

    try std.testing.expectEqual(devsec.ok, devsec.dpaArm(f.hw(), true, false));
    try std.testing.expectEqual(@as(u32, 0xFFFF_FFF7), f.regs[devsec.off_ctrl >> 2]);
    try std.testing.expectEqual(@as(u32, 0), f.regs[devsec.off_dpa_ctrl >> 2]);
}
