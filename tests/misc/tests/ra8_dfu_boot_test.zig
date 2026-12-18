// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_dfu_boot.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");

extern fn priv_dfu_boot_state_corrupt_copy(copy_idx: u8, raw32: [*]const u8) callconv(.c) c.ra8_err_t;
extern fn priv_dfu_boot_state_reset_store() callconv(.c) void;

const k_test_crc_empty: u32 = 0x00000000;
const k_test_crc_check: u32 = 0xCBF43926;
const k_test_crc_a: u32 = 0xE8B7BE43;
const k_test_crc_zero_byte: u32 = 0xD202EF8D;

const k_test_len_ok: u32 = 0x00004000;
const k_test_len_unalign: u32 = 0x00000021;
const k_test_len_toobig: u32 = 0x00078000;
const k_test_crc_good: u32 = 0x12345678;
const k_test_crc_bad: u32 = 0x87654321;

fn mkHdr(magic: u32, seq: u32, len: u32, crc: u32) c.ra8_dfu_img_hdr_t {
    var h = std.mem.zeroes(c.ra8_dfu_img_hdr_t);
    h.magic = magic;
    h.seq = seq;
    h.img_len = len;
    h.img_crc32 = crc;
    h.entry = @intCast(c.k_ra8_dfu_run_base);
    return h;
}

test "ra8_dfu: crc32 known vectors" {
    try std.testing.expectEqual(k_test_crc_empty, c.ra8_dfu_crc32("", 0));
    try std.testing.expectEqual(k_test_crc_empty, c.ra8_dfu_crc32(null, 0));

    const check = [_]u8{ '1', '2', '3', '4', '5', '6', '7', '8', '9' };
    try std.testing.expectEqual(k_test_crc_check, c.ra8_dfu_crc32(&check, @intCast(check.len)));

    const one_a: u8 = 'a';
    try std.testing.expectEqual(k_test_crc_a, c.ra8_dfu_crc32(&one_a, 1));

    const zero: u8 = 0x00;
    try std.testing.expectEqual(k_test_crc_zero_byte, c.ra8_dfu_crc32(&zero, 1));
}

test "ra8_dfu: hdr_valid magic/len/crc (MC/DC)" {
    try std.testing.expect(!c.ra8_dfu_hdr_valid(null, k_test_crc_good));

    const v1 = mkHdr(c.k_ra8_dfu_hdr_magic, 1, k_test_len_ok, k_test_crc_good);
    try std.testing.expect(c.ra8_dfu_hdr_valid(&v1, k_test_crc_good));

    const v2 = mkHdr(c.k_ra8_dfu_hdr_magic + 1, 1, k_test_len_ok, k_test_crc_good);
    try std.testing.expect(!c.ra8_dfu_hdr_valid(&v2, k_test_crc_good));

    const v3 = mkHdr(c.k_ra8_dfu_hdr_magic, 1, k_test_len_unalign, k_test_crc_good);
    try std.testing.expect(!c.ra8_dfu_hdr_valid(&v3, k_test_crc_good));

    const v4 = mkHdr(c.k_ra8_dfu_hdr_magic, 1, k_test_len_ok, k_test_crc_bad);
    try std.testing.expect(!c.ra8_dfu_hdr_valid(&v4, k_test_crc_good));

    const l2 = mkHdr(c.k_ra8_dfu_hdr_magic, 1, 0, k_test_crc_good);
    try std.testing.expect(!c.ra8_dfu_hdr_valid(&l2, k_test_crc_good));

    const l3 = mkHdr(c.k_ra8_dfu_hdr_magic, 1, k_test_len_toobig, k_test_crc_good);
    try std.testing.expect(!c.ra8_dfu_hdr_valid(&l3, k_test_crc_good));

    const lmax = mkHdr(c.k_ra8_dfu_hdr_magic, 1, c.k_ra8_dfu_img_max, k_test_crc_good);
    try std.testing.expect(c.ra8_dfu_hdr_valid(&lmax, k_test_crc_good));
}

test "ra8_dfu: run_target_valid entry/len (MC/DC)" {
    const run: u32 = c.k_ra8_dfu_run_base;
    const bad_entry: u32 = c.k_ra8_dfu_slot_a_base;

    try std.testing.expect(c.ra8_dfu_run_target_valid(run, k_test_len_ok));
    try std.testing.expect(!c.ra8_dfu_run_target_valid(bad_entry, k_test_len_ok));
    try std.testing.expect(!c.ra8_dfu_run_target_valid(run, 0));

    try std.testing.expect(!c.ra8_dfu_run_target_valid(run, k_test_len_toobig));
    try std.testing.expect(!c.ra8_dfu_run_target_valid(run, k_test_len_unalign));
    try std.testing.expect(c.ra8_dfu_run_target_valid(run, c.k_ra8_dfu_img_max));
}

test "ra8_dfu: select_slot A/B/none (MC/DC)" {
    try std.testing.expectEqual(c.k_ra8_dfu_slot_none, c.ra8_dfu_select_slot(false, 0, false, 0));
    try std.testing.expectEqual(c.k_ra8_dfu_slot_a, c.ra8_dfu_select_slot(true, 5, false, 0));
    try std.testing.expectEqual(c.k_ra8_dfu_slot_b, c.ra8_dfu_select_slot(false, 0, true, 5));

    try std.testing.expectEqual(c.k_ra8_dfu_slot_a, c.ra8_dfu_select_slot(true, 9, true, 3));
    try std.testing.expectEqual(c.k_ra8_dfu_slot_b, c.ra8_dfu_select_slot(true, 3, true, 9));
    try std.testing.expectEqual(c.k_ra8_dfu_slot_a, c.ra8_dfu_select_slot(true, 4, true, 4));
    try std.testing.expectEqual(c.k_ra8_dfu_slot_a, c.ra8_dfu_select_slot(true, 1, false, 9));
}

test "ra8_dfu: boot_decide trigger + mapping (MC/DC)" {
    try std.testing.expectEqual(c.k_ra8_dfu_action_dfu, c.ra8_dfu_boot_decide(true, true, 5, false, 0));
    try std.testing.expectEqual(c.k_ra8_dfu_action_jump_a, c.ra8_dfu_boot_decide(false, true, 5, false, 0));
    try std.testing.expectEqual(c.k_ra8_dfu_action_jump_b, c.ra8_dfu_boot_decide(false, false, 0, true, 5));
    try std.testing.expectEqual(c.k_ra8_dfu_action_jump_b, c.ra8_dfu_boot_decide(false, true, 3, true, 9));
    try std.testing.expectEqual(c.k_ra8_dfu_action_jump_a, c.ra8_dfu_boot_decide(false, true, 9, true, 3));
    try std.testing.expectEqual(c.k_ra8_dfu_action_dfu, c.ra8_dfu_boot_decide(false, false, 0, false, 0));
}

test "ra8_dfu: boot_state_valid invariants + CRC (MC/DC)" {
    try std.testing.expect(!c.ra8_dfu_boot_state_valid(null));

    var good = std.mem.zeroes(c.ra8_dfu_boot_state_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_dfu_boot_state_prepare(
            c.k_ra8_dfu_slot_b,
            @intCast(c.k_ra8_dfu_boot_state_default_tries),
            false,
            7,
            1,
            &good,
        ),
    );
    try std.testing.expect(c.ra8_dfu_boot_state_valid(&good));

    var bad_magic = good;
    bad_magic.magic ^= 1;
    try std.testing.expect(!c.ra8_dfu_boot_state_valid(&bad_magic));

    var bad_seq = good;
    bad_seq.write_seq = 0;
    try std.testing.expect(!c.ra8_dfu_boot_state_valid(&bad_seq));

    var bad_slot = good;
    bad_slot.trial_slot = @as(u8, @intCast(c.k_ra8_dfu_slot_none)) + 1;
    bad_slot.crc32 = c.ra8_dfu_crc32(@ptrCast(&bad_slot), c.k_ra8_dfu_boot_state_crc_span);
    try std.testing.expect(!c.ra8_dfu_boot_state_valid(&bad_slot));

    var bad_conf = good;
    bad_conf.confirmed = 2;
    bad_conf.crc32 = c.ra8_dfu_crc32(@ptrCast(&bad_conf), c.k_ra8_dfu_boot_state_crc_span);
    try std.testing.expect(!c.ra8_dfu_boot_state_valid(&bad_conf));

    var bad_crc = good;
    bad_crc.tries_left ^= 1;
    try std.testing.expect(!c.ra8_dfu_boot_state_valid(&bad_crc));
}

test "ra8_dfu: boot_state_pick arbitration + torn copies (MC/DC)" {
    var erased = std.mem.zeroes(c.ra8_dfu_boot_state_t);
    @memset(std.mem.asBytes(&erased), 0xFF);
    var r1 = std.mem.zeroes(c.ra8_dfu_boot_state_t);
    var r2 = std.mem.zeroes(c.ra8_dfu_boot_state_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_prepare(c.k_ra8_dfu_slot_a, 3, false, 4, 1, &r1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_prepare(c.k_ra8_dfu_slot_b, 2, false, 5, 2, &r2));

    var out = std.mem.zeroes(c.ra8_dfu_boot_state_t);
    var idx: u8 = 99;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dfu_boot_state_pick(null, &r1, &out, &idx));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dfu_boot_state_pick(&r1, null, &out, &idx));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dfu_boot_state_pick(&r1, &r2, null, &idx));

    out = r1;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_dfu_boot_state_pick(&erased, &erased, &out, &idx));
    try std.testing.expectEqual(@as(u32, 1), out.write_seq);

    var torn = r2;
    torn.crc32 ^= 0xA5;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_pick(&r1, &torn, &out, &idx));
    try std.testing.expectEqual(@as(u8, 0), idx);
    try std.testing.expectEqual(@as(u32, 1), out.write_seq);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_pick(&erased, &r2, &out, null));
    try std.testing.expectEqual(@as(u32, 2), out.write_seq);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_pick(&r1, &r2, &out, &idx));
    try std.testing.expectEqual(@as(u8, 1), idx);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_pick(&r2, &r1, &out, &idx));
    try std.testing.expectEqual(@as(u8, 0), idx);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_pick(&r2, &r2, &out, &idx));
    try std.testing.expectEqual(@as(u8, 0), idx);
}

test "ra8_dfu: boot_state store read/write + torn/corrupt" {
    priv_dfu_boot_state_reset_store();

    var out = std.mem.zeroes(c.ra8_dfu_boot_state_t);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_dfu_boot_state_read(null));
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_dfu_boot_state_prepare(c.k_ra8_dfu_slot_a, 1, false, 1, 1, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_dfu_boot_state_prepare(
            @as(c.ra8_dfu_slot_t, @intCast(@as(u8, @intCast(c.k_ra8_dfu_slot_none)) + 1)),
            1,
            false,
            1,
            1,
            &out,
        ),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_dfu_boot_state_prepare(c.k_ra8_dfu_slot_a, 1, false, 1, 0, &out),
    );
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_dfu_boot_state_read(&out));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_dfu_boot_state_write(
            @as(c.ra8_dfu_slot_t, @intCast(@as(u8, @intCast(c.k_ra8_dfu_slot_none)) + 1)),
            1,
            false,
            1,
        ),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_write(c.k_ra8_dfu_slot_b, 3, false, 10));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_read(&out));
    try std.testing.expectEqual(@as(u32, 1), out.write_seq);
    try std.testing.expectEqual(@as(u8, @intCast(c.k_ra8_dfu_slot_b)), out.trial_slot);
    try std.testing.expectEqual(@as(u8, 3), out.tries_left);
    try std.testing.expectEqual(@as(u8, 0), out.confirmed);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_write(c.k_ra8_dfu_slot_b, 2, false, 10));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_read(&out));
    try std.testing.expectEqual(@as(u32, 2), out.write_seq);
    try std.testing.expectEqual(@as(u8, 2), out.tries_left);

    var erased: [@sizeOf(c.ra8_dfu_boot_state_t)]u8 = @splat(0xFF);
    try std.testing.expectEqual(c.k_ra8_ok, priv_dfu_boot_state_corrupt_copy(1, &erased));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_read(&out));
    try std.testing.expectEqual(@as(u32, 1), out.write_seq);
    try std.testing.expectEqual(@as(u8, 3), out.tries_left);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_write(c.k_ra8_dfu_slot_b, 2, false, 10));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_write(c.k_ra8_dfu_slot_b, 2, true, 10));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_read(&out));
    try std.testing.expectEqual(@as(u32, 3), out.write_seq);
    try std.testing.expectEqual(@as(u8, 1), out.confirmed);

    var bad_bytes: [@sizeOf(c.ra8_dfu_boot_state_t)]u8 = undefined;
    @memcpy(&bad_bytes, std.mem.asBytes(&out));
    bad_bytes[0] ^= 0x55;
    try std.testing.expectEqual(c.k_ra8_ok, priv_dfu_boot_state_corrupt_copy(0, &bad_bytes));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_read(&out));
    try std.testing.expectEqual(@as(u32, 2), out.write_seq);
    try std.testing.expectEqual(@as(u8, 0), out.confirmed);

    try std.testing.expectEqual(c.k_ra8_ok, priv_dfu_boot_state_corrupt_copy(1, &bad_bytes));
    out.write_seq = 0xCAFEBABE;
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_dfu_boot_state_read(&out));
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), out.write_seq);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_write(c.k_ra8_dfu_slot_a, 1, true, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_erase_all());
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_dfu_boot_state_read(&out));
}

test "ra8_dfu: boot_decide_trial trial + revert (MC/DC)" {
    var plan = std.mem.zeroes(c.ra8_dfu_boot_plan_t);
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_dfu_boot_decide_trial(false, true, 1, false, 0, null, null),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_decide_trial(false, true, 1, true, 2, null, &plan));
    try std.testing.expectEqual(c.k_ra8_dfu_action_jump_b, plan.action);
    try std.testing.expect(!plan.is_trial);

    const corrupt = std.mem.zeroes(c.ra8_dfu_boot_state_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_decide_trial(false, true, 5, true, 2, &corrupt, &plan));
    try std.testing.expectEqual(c.k_ra8_dfu_action_jump_a, plan.action);
    try std.testing.expect(!plan.is_trial);

    var st_b_3 = std.mem.zeroes(c.ra8_dfu_boot_state_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_prepare(c.k_ra8_dfu_slot_b, 3, false, 2, 1, &st_b_3));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_decide_trial(true, true, 1, true, 2, &st_b_3, &plan));
    try std.testing.expectEqual(c.k_ra8_dfu_action_dfu, plan.action);
    try std.testing.expect(!plan.is_trial);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_decide_trial(false, false, 0, false, 0, &st_b_3, &plan));
    try std.testing.expectEqual(c.k_ra8_dfu_action_dfu, plan.action);
    try std.testing.expectEqual(c.k_ra8_dfu_slot_a, plan.dfu_target);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_decide_trial(false, true, 1, true, 2, &st_b_3, &plan));
    try std.testing.expectEqual(c.k_ra8_dfu_action_jump_b, plan.action);
    try std.testing.expect(plan.is_trial);
    try std.testing.expectEqual(@as(u8, 2), plan.next_tries);

    var st_a_1 = std.mem.zeroes(c.ra8_dfu_boot_state_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_prepare(c.k_ra8_dfu_slot_a, 1, false, 5, 2, &st_a_1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_decide_trial(false, true, 5, true, 3, &st_a_1, &plan));
    try std.testing.expectEqual(c.k_ra8_dfu_action_jump_a, plan.action);
    try std.testing.expect(plan.is_trial);
    try std.testing.expectEqual(@as(u8, 0), plan.next_tries);

    var st_b_0 = std.mem.zeroes(c.ra8_dfu_boot_state_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_prepare(c.k_ra8_dfu_slot_b, 0, false, 2, 4, &st_b_0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_decide_trial(false, true, 1, true, 2, &st_b_0, &plan));
    try std.testing.expectEqual(c.k_ra8_dfu_action_jump_a, plan.action);
    try std.testing.expect(!plan.is_trial);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_decide_trial(false, false, 0, true, 2, &st_b_0, &plan));
    try std.testing.expectEqual(c.k_ra8_dfu_action_dfu, plan.action);
    try std.testing.expect(!plan.is_trial);
    try std.testing.expectEqual(c.k_ra8_dfu_slot_b, plan.dfu_target);

    var st_b_conf = std.mem.zeroes(c.ra8_dfu_boot_state_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_prepare(c.k_ra8_dfu_slot_b, 0, true, 2, 5, &st_b_conf));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_decide_trial(false, true, 1, true, 2, &st_b_conf, &plan));
    try std.testing.expectEqual(c.k_ra8_dfu_action_jump_b, plan.action);
    try std.testing.expect(!plan.is_trial);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_decide_trial(false, true, 1, false, 0, &st_b_3, &plan));
    try std.testing.expectEqual(c.k_ra8_dfu_action_jump_a, plan.action);
    try std.testing.expect(!plan.is_trial);

    priv_dfu_boot_state_reset_store();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_dfu_boot_state_write(c.k_ra8_dfu_slot_b, @intCast(c.k_ra8_dfu_boot_state_default_tries), false, 2),
    );
    var expected: u8 = @intCast(c.k_ra8_dfu_boot_state_default_tries);
    while (expected > 0) : (expected -= 1) {
        var cur = std.mem.zeroes(c.ra8_dfu_boot_state_t);
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_read(&cur));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_decide_trial(false, true, 1, true, 2, &cur, &plan));
        try std.testing.expectEqual(c.k_ra8_dfu_action_jump_b, plan.action);
        try std.testing.expect(plan.is_trial);
        try std.testing.expectEqual(expected - 1, plan.next_tries);
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_dfu_boot_state_write(c.k_ra8_dfu_slot_b, plan.next_tries, false, 2),
        );
    }
    var exhausted = std.mem.zeroes(c.ra8_dfu_boot_state_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_read(&exhausted));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_decide_trial(false, true, 1, true, 2, &exhausted, &plan));
    try std.testing.expectEqual(c.k_ra8_dfu_action_jump_a, plan.action);
    try std.testing.expect(!plan.is_trial);

    priv_dfu_boot_state_reset_store();
}

test "ra8_dfu: ra8_dfu_confirm() + idempotency" {
    priv_dfu_boot_state_reset_store();

    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_dfu_confirm());

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_write(c.k_ra8_dfu_slot_none, 0, false, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.ra8_dfu_confirm());

    priv_dfu_boot_state_reset_store();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_write(c.k_ra8_dfu_slot_b, 2, false, 9));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_confirm());

    var st = std.mem.zeroes(c.ra8_dfu_boot_state_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_read(&st));
    try std.testing.expectEqual(@as(u8, @intCast(c.k_ra8_dfu_slot_b)), st.trial_slot);
    try std.testing.expectEqual(@as(u8, 2), st.tries_left);
    try std.testing.expectEqual(@as(u8, 1), st.confirmed);
    try std.testing.expectEqual(@as(u32, 9), st.slot_seq);
    const seq_after_confirm = st.write_seq;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_confirm());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_read(&st));
    try std.testing.expectEqual(seq_after_confirm, st.write_seq);

    priv_dfu_boot_state_reset_store();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_write(c.k_ra8_dfu_slot_a, 0, false, 5));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_confirm());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_state_read(&st));
    try std.testing.expectEqual(@as(u8, 1), st.confirmed);

    var plan = std.mem.zeroes(c.ra8_dfu_boot_plan_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dfu_boot_decide_trial(false, true, 5, true, 3, &st, &plan));
    try std.testing.expectEqual(c.k_ra8_dfu_action_jump_a, plan.action);
    try std.testing.expect(!plan.is_trial);

    priv_dfu_boot_state_reset_store();
}
