// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_dtc_isr_arm_demo`.
//! Mirrors `examples/ek_ra8d2/dtc_isr_arm_demo/src/main`.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");

const t_arm_words: usize = 256;
const t_arm_byte_sh: u5 = 8;
const t_arm_slot_unset: u16 = 0xFFFF;

const t_arm_md_block: u8 = 0x2;
const t_arm_sz_word: u8 = 0x2;
const t_arm_sm_inc: u8 = 0x2;
const t_arm_dm_inc: u8 = 0x2;
const t_arm_mra_md_pos: u3 = 6;
const t_arm_mra_sz_pos: u3 = 4;
const t_arm_mra_sm_pos: u3 = 2;
const t_arm_mrb_dm_pos: u3 = 2;
const t_arm_mra_bpos: u5 = 24;
const t_arm_mrb_bpos: u5 = 16;

const t_arm_mr_expected: u32 = 0xA8080000;
const t_arm_sentinel: u32 = 0xA5A5A5A5;
const t_arm_event: u32 = 0x0CC;

var src: [t_arm_words]u32 = @splat(0);
var dst: [t_arm_words]u32 = @splat(0);

fn resetWorld() void {
    @memset(&src, 0);
    @memset(&dst, 0);
}

fn fillBuffers(dst_init: u32) void {
    var i: u32 = 0;
    while (i < t_arm_words) : (i += 1) {
        src[i] = i ^ (i >> t_arm_byte_sh);
        dst[i] = dst_init;
    }
}

fn allMatchSrc() u8 {
    for (src, dst) |src_word, dst_word| {
        if (dst_word != src_word) return 0;
    }
    return 1;
}

fn allEqual(expect: u32) u8 {
    for (dst) |dst_word| {
        if (dst_word != expect) return 0;
    }
    return 1;
}

fn verdict(armed_ok: u8, disarmed_ok: u8) u8 {
    return if (armed_ok != 0 and disarmed_ok != 0) 1 else 0;
}

fn buildMr() u32 {
    const mra: u8 = (t_arm_md_block << t_arm_mra_md_pos) |
        (t_arm_sz_word << t_arm_mra_sz_pos) |
        (t_arm_sm_inc << t_arm_mra_sm_pos);
    const mrb: u8 = t_arm_dm_inc << t_arm_mrb_dm_pos;
    return (@as(u32, mra) << t_arm_mra_bpos) | (@as(u32, mrb) << t_arm_mrb_bpos);
}

fn armStubHandler(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
}

test "dtc_isr_arm_demo: fill zeroes / sentinels dst, src non-trivial" {
    resetWorld();
    fillBuffers(0);
    var accum_src: u32 = 0;
    var accum_dst: u32 = 0;
    for (src, dst) |src_word, dst_word| {
        accum_src |= src_word;
        accum_dst |= dst_word;
    }
    try std.testing.expect(accum_src != 0);
    try std.testing.expectEqual(@as(u32, 0), accum_dst);

    fillBuffers(t_arm_sentinel);
    try std.testing.expectEqual(@as(u8, 1), allEqual(t_arm_sentinel));
}

test "dtc_isr_arm_demo: match + untouched helpers cover both branches" {
    resetWorld();
    fillBuffers(0);
    @memcpy(&dst, &src);
    try std.testing.expectEqual(@as(u8, 1), allMatchSrc());
    dst[0] ^= 0x1;
    try std.testing.expectEqual(@as(u8, 0), allMatchSrc());

    fillBuffers(t_arm_sentinel);
    try std.testing.expectEqual(@as(u8, 1), allEqual(t_arm_sentinel));
    dst[t_arm_words - 1] = 0;
    try std.testing.expectEqual(@as(u8, 0), allEqual(t_arm_sentinel));
}

test "dtc_isr_arm_demo: TI mode word == 0xA8080000" {
    resetWorld();
    var ti: soc.dtc.RDtcXferInfo = .{ .MR = 0, .SAR = 0, .DAR = 0, .CRB = 0, .CRA = 0 };
    ti.MR = buildMr();
    ti.CRB = 0x0001;
    ti.CRA = 0x0000;
    try std.testing.expectEqual(t_arm_mr_expected, ti.MR);
    try std.testing.expectEqual(@as(u16, 0x0001), ti.CRB);
    try std.testing.expectEqual(@as(u16, 0x0000), ti.CRA);
}

// MC/DC: `armed_ok != 0 && disarmed_ok != 0` (N+1 = 3 vectors for N=2).
test "dtc_isr_arm_demo MC/DC: armed_ok && disarmed_ok" {
    try std.testing.expectEqual(@as(u8, 1), verdict(1, 1));
    try std.testing.expectEqual(@as(u8, 0), verdict(0, 1));
    try std.testing.expectEqual(@as(u8, 0), verdict(1, 0));
}

test "dtc_isr_arm_demo: ra8_isr_set_dtc arms + disarms the slot" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_isr_init());

    var slot: u16 = t_arm_slot_unset;
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_isr_register(@intCast(t_arm_event), armStubHandler, null, 12, &slot),
    );

    const ielsr = soc.icu.ra8_icu_ielsr(slot);
    try std.testing.expect(ielsr != null);

    try std.testing.expectEqual(err.ok, hal.abi.ra8_isr_set_dtc(slot, true));
    try std.testing.expect((ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_dtce_mask)) != 0);
    try std.testing.expectEqual(t_arm_event, ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_iels_mask));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_isr_set_dtc(slot, false));
    try std.testing.expectEqual(@as(u32, 0), ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_dtce_mask));
    try std.testing.expectEqual(t_arm_event, ielsr.?.* & @as(u32, soc.icu.ra8_ielsr_iels_mask));
}
