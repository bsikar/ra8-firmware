// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_dtc_isr_arm_demo`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/dtc_isr_arm_demo/src/main.c`.

const std = @import("std");
const c = @import("mocks_part1_api");

const k_t_arm_words: usize = 256;
const k_t_arm_byte_sh: u5 = 8;
const k_t_arm_slot_unset: u16 = 0xFFFF;

const k_t_arm_md_block: u8 = 0x2;
const k_t_arm_sz_word: u8 = 0x2;
const k_t_arm_sm_inc: u8 = 0x2;
const k_t_arm_dm_inc: u8 = 0x2;
const k_t_arm_mra_md_pos: u3 = 6;
const k_t_arm_mra_sz_pos: u3 = 4;
const k_t_arm_mra_sm_pos: u3 = 2;
const k_t_arm_mrb_dm_pos: u3 = 2;
const k_t_arm_mra_bpos: u5 = 24;
const k_t_arm_mrb_bpos: u5 = 16;

const k_t_arm_mr_expected: u32 = 0xA8080000;
const k_t_arm_sentinel: u32 = 0xA5A5A5A5;
const k_t_arm_event: u32 = 0x0CC;

var s_src: [k_t_arm_words]u32 = @splat(0);
var s_dst: [k_t_arm_words]u32 = @splat(0);

fn resetWorld() void {
    @memset(&s_src, 0);
    @memset(&s_dst, 0);
}

fn fillBuffers(dst_init: u32) void {
    var i: u32 = 0;
    while (i < k_t_arm_words) : (i += 1) {
        s_src[i] = i ^ (i >> k_t_arm_byte_sh);
        s_dst[i] = dst_init;
    }
}

fn allMatchSrc() u8 {
    for (s_src, s_dst) |src_word, dst_word| {
        if (dst_word != src_word) return 0;
    }
    return 1;
}

fn allEqual(expect: u32) u8 {
    for (s_dst) |dst_word| {
        if (dst_word != expect) return 0;
    }
    return 1;
}

fn verdict(armed_ok: u8, disarmed_ok: u8) u8 {
    return if (armed_ok != 0 and disarmed_ok != 0) 1 else 0;
}

fn buildMr() u32 {
    const mra: u8 = (k_t_arm_md_block << k_t_arm_mra_md_pos) |
        (k_t_arm_sz_word << k_t_arm_mra_sz_pos) |
        (k_t_arm_sm_inc << k_t_arm_mra_sm_pos);
    const mrb: u8 = k_t_arm_dm_inc << k_t_arm_mrb_dm_pos;
    return (@as(u32, mra) << k_t_arm_mra_bpos) | (@as(u32, mrb) << k_t_arm_mrb_bpos);
}

fn armStubHandler(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
}

test "dtc_isr_arm_demo: fill zeroes / sentinels dst, src non-trivial" {
    resetWorld();
    fillBuffers(0);
    var accum_src: u32 = 0;
    var accum_dst: u32 = 0;
    for (s_src, s_dst) |src_word, dst_word| {
        accum_src |= src_word;
        accum_dst |= dst_word;
    }
    try std.testing.expect(accum_src != 0);
    try std.testing.expectEqual(@as(u32, 0), accum_dst);

    fillBuffers(k_t_arm_sentinel);
    try std.testing.expectEqual(@as(u8, 1), allEqual(k_t_arm_sentinel));
}

test "dtc_isr_arm_demo: match + untouched helpers cover both branches" {
    resetWorld();
    fillBuffers(0);
    @memcpy(&s_dst, &s_src);
    try std.testing.expectEqual(@as(u8, 1), allMatchSrc());
    s_dst[0] ^= 0x1;
    try std.testing.expectEqual(@as(u8, 0), allMatchSrc());

    fillBuffers(k_t_arm_sentinel);
    try std.testing.expectEqual(@as(u8, 1), allEqual(k_t_arm_sentinel));
    s_dst[k_t_arm_words - 1] = 0;
    try std.testing.expectEqual(@as(u8, 0), allEqual(k_t_arm_sentinel));
}

test "dtc_isr_arm_demo: TI mode word == 0xA8080000" {
    resetWorld();
    var ti = std.mem.zeroes(c.r_dtc_xfer_info_t);
    ti.MR = buildMr();
    ti.CRB = 0x0001;
    ti.CRA = 0x0000;
    try std.testing.expectEqual(k_t_arm_mr_expected, ti.MR);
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
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_isr_init());

    var slot: u16 = k_t_arm_slot_unset;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_isr_register(@intCast(k_t_arm_event), armStubHandler, null, 12, &slot),
    );

    const ielsr = c.ra8_icu_ielsr(slot);
    try std.testing.expect(ielsr != null);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_isr_set_dtc(slot, true));
    try std.testing.expect((ielsr.?.* & @as(u32, c.k_ra8_ielsr_dtce_mask)) != 0);
    try std.testing.expectEqual(k_t_arm_event, ielsr.?.* & @as(u32, c.k_ra8_ielsr_iels_mask));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_isr_set_dtc(slot, false));
    try std.testing.expectEqual(@as(u32, 0), ielsr.?.* & @as(u32, c.k_ra8_ielsr_dtce_mask));
    try std.testing.expectEqual(k_t_arm_event, ielsr.?.* & @as(u32, c.k_ra8_ielsr_iels_mask));
}
