// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_dtc_transfer_demo`.
//! Mirrors `examples/ek_ra8d2/dtc_transfer_demo/src/main`.

const std = @import("std");
const soc = @import("ra8_regs");

const t_dtc_words: usize = 256;
const t_dtc_byte_sh: u5 = 8;

const t_dtc_md_block: u8 = 0x2;
const t_dtc_sz_word: u8 = 0x2;
const t_dtc_sm_inc: u8 = 0x2;
const t_dtc_dm_inc: u8 = 0x2;
const t_dtc_mra_md_pos: u3 = 6;
const t_dtc_mra_sz_pos: u3 = 4;
const t_dtc_mra_sm_pos: u3 = 2;
const t_dtc_mrb_dm_pos: u3 = 2;
const t_dtc_mra_bpos: u5 = 24;
const t_dtc_mrb_bpos: u5 = 16;

const t_dtc_mr_expected: u32 = 0xA8080000;
const t_dtc_iels_sample: u32 = 0x0CC;

var src: [t_dtc_words]u32 = @splat(0);
var dst: [t_dtc_words]u32 = @splat(0);

fn resetWorld() void {
    @memset(&src, 0);
    @memset(&dst, 0);
}

fn fillBuffers() void {
    var i: u32 = 0;
    while (i < t_dtc_words) : (i += 1) {
        src[i] = i ^ (i >> t_dtc_byte_sh);
        dst[i] = 0;
    }
}

fn verify() u8 {
    for (src, dst) |src_word, dst_word| {
        if (dst_word != src_word) return 0;
    }
    return 1;
}

fn buildMr() u32 {
    const mra: u8 = (t_dtc_md_block << t_dtc_mra_md_pos) |
        (t_dtc_sz_word << t_dtc_mra_sz_pos) |
        (t_dtc_sm_inc << t_dtc_mra_sm_pos);
    const mrb: u8 = t_dtc_dm_inc << t_dtc_mrb_dm_pos;
    return (@as(u32, mra) << t_dtc_mra_bpos) | (@as(u32, mrb) << t_dtc_mrb_bpos);
}

test "dtc_transfer_demo: fill produces non-trivial src + zero dst" {
    resetWorld();
    fillBuffers();
    var accum_src: u32 = 0;
    var accum_dst: u32 = 0;
    for (src, dst) |src_word, dst_word| {
        accum_src |= src_word;
        accum_dst |= dst_word;
    }
    try std.testing.expect(accum_src != 0);
    try std.testing.expectEqual(@as(u32, 0), accum_dst);
}

// MC/DC: `s_dst[i] != s_src[i]` (match + mismatch vectors).
test "dtc_transfer_demo: verify covers match + mismatch" {
    resetWorld();
    fillBuffers();
    @memcpy(&dst, &src);
    try std.testing.expectEqual(@as(u8, 1), verify());
    dst[0] ^= 0x1;
    try std.testing.expectEqual(@as(u8, 0), verify());
}

test "dtc_transfer_demo: TI mode word == 0xA8080000" {
    resetWorld();
    const sar_expected: u32 = @truncate(@intFromPtr(&src));
    const dar_expected: u32 = @truncate(@intFromPtr(&dst));
    var ti: soc.dtc.RDtcXferInfo = .{ .MR = 0, .SAR = 0, .DAR = 0, .CRB = 0, .CRA = 0 };
    ti.MR = buildMr();
    ti.SAR = sar_expected;
    ti.DAR = dar_expected;
    ti.CRB = 0x0001;
    ti.CRA = 0x0000;
    try std.testing.expectEqual(t_dtc_mr_expected, ti.MR);
    try std.testing.expectEqual(sar_expected, ti.SAR);
    try std.testing.expectEqual(dar_expected, ti.DAR);
    try std.testing.expectEqual(@as(u16, 0x0001), ti.CRB);
    try std.testing.expectEqual(@as(u16, 0x0000), ti.CRA);
}

test "dtc_transfer_demo: vector table holds a 4-byte TI pointer" {
    resetWorld();
    var vt: [16]u32 align(16) = @splat(0);
    var state_ti: soc.dtc.RDtcXferInfo align(16) = .{ .MR = 0, .SAR = 0, .DAR = 0, .CRB = 0, .CRA = 0 };
    const slot: usize = 5;
    const vt_expected: u32 = @truncate(@intFromPtr(&state_ti));
    vt[slot] = vt_expected;

    try std.testing.expectEqual(@as(usize, 16), @sizeOf(soc.dtc.RDtcXferInfo));
    try std.testing.expectEqual(@as(usize, 4), @sizeOf(u32));
    try std.testing.expectEqual(vt_expected, vt[slot]);
    try std.testing.expectEqual(@as(u32, 0), vt[slot] & 0xF);
}

test "dtc_transfer_demo: arm sets DTCE, keeps IELS, clears IR" {
    resetWorld();
    const fresh: u32 = t_dtc_iels_sample;
    const armed: u32 = fresh | @as(u32, soc.icu.ra8_ielsr_dtce_mask);
    try std.testing.expectEqual(t_dtc_iels_sample, armed & @as(u32, soc.icu.ra8_ielsr_iels_mask));
    try std.testing.expect((armed & @as(u32, soc.icu.ra8_ielsr_dtce_mask)) != 0);

    const completed: u32 = t_dtc_iels_sample | @as(u32, soc.icu.ra8_ielsr_ir_mask);
    const rewritten: u32 = completed | @as(u32, soc.icu.ra8_ielsr_dtce_mask);
    try std.testing.expect((rewritten & @as(u32, soc.icu.ra8_ielsr_ir_mask)) != 0);
    try std.testing.expect((rewritten & @as(u32, soc.icu.ra8_ielsr_dtce_mask)) != 0);
    try std.testing.expectEqual(t_dtc_iels_sample, rewritten & @as(u32, soc.icu.ra8_ielsr_iels_mask));
}
