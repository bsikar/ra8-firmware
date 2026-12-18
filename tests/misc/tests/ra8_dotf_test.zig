// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_dotf.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_dotf_stamp_reg00: u32 = 0xFFFFFFFF;
const k_dotf_stamp_convareast: u32 = 0xDEADBEEF;
const k_dotf_stamp_convaread: u32 = 0xCAFEBABE;
const k_dotf_lit_xdeadbeef: u32 = 0xDEADBEEF;
const k_dotf_lit_xcafebabe: u32 = 0xCAFEBABE;

const k_dotf_test_ch0: u8 = 0;
const k_dotf_test_ch1: u8 = 1;
const k_dotf_test_bad: u8 = 2;
const k_dotf_test_way: u8 = 200;

const k_dotf_test_slot0: u8 = 0;
const k_dotf_test_slot1: u8 = 1;
const k_dotf_test_slot2: u8 = 2;
const k_dotf_test_slot_bad: u8 = 9;

const k_dotf_test_start_ok: u32 = 0x80000000;
const k_dotf_test_end_ok: u32 = 0x80FFF000;
const k_dotf_test_start_bad: u32 = 0x80000400;
const k_dotf_test_end_bad: u32 = 0x80000FFF;
const k_dotf_test_high: u32 = 0x90000000;
const k_dotf_test_low: u32 = 0x80000000;
const k_dotf_test_oob_lo: u32 = 0x60000000;
const k_dotf_test_d1_start: u32 = 0x70000000;
const k_dotf_test_d1_end: u32 = 0x70FFF000;

const k_dotf_test_key_idx_a: u8 = 7;
const k_dotf_test_key_idx_b: u8 = 11;

const k_dotf_test_iv0: u32 = 0xDEADBEEF;
const k_dotf_test_iv1: u32 = 0xCAFEBABE;
const k_dotf_test_iv2: u32 = 0x12345678;
const k_dotf_test_iv3: u32 = 0x9ABCDEF0;

const k_dotf_test_keyword_a: u32 = 0x01020304;
const k_dotf_test_keyword_b: u32 = 0x05060708;

fn dotfRegs(channel: u8) ?*volatile soc.dotf.ra8_dotf_regs_t {
    const p = soc.dotf.ra8_dotf_regs(channel);
    if (p == null) return null;
    return @ptrCast(p);
}

fn prep() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

fn makeRegion(channel: u8, slot: u8) hal.dotf.Region {
    if (channel == k_dotf_test_ch1) {
        return .{
            .start_addr = k_dotf_test_d1_start,
            .end_addr = k_dotf_test_d1_end,
            .key_index = k_dotf_test_key_idx_a,
            .region_id = slot,
        };
    }
    return .{
        .start_addr = k_dotf_test_start_ok,
        .end_addr = k_dotf_test_end_ok,
        .key_index = k_dotf_test_key_idx_a,
        .region_id = slot,
    };
}

fn makeKeyHandle(size: u32, key_index: u8) hal.dotf.KeyHandle {
    return .{
        .size = size,
        .key_index = key_index,
        .valid = 1,
        .words = .{
            k_dotf_test_keyword_a,
            k_dotf_test_keyword_b,
            k_dotf_test_keyword_a,
            k_dotf_test_keyword_b,
            k_dotf_test_keyword_a,
            k_dotf_test_keyword_b,
            k_dotf_test_keyword_a,
            k_dotf_test_keyword_b,
        },
    };
}

test "dotf init happy" {
    prep();

    const reg0 = dotfRegs(k_dotf_test_ch0).?;
    reg0.REG00 = k_dotf_stamp_reg00;
    reg0.CONVAREAST = k_dotf_stamp_convareast;
    reg0.CONVAREAD = k_dotf_stamp_convaread;

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    try std.testing.expectEqual(@as(u32, 0), reg0.REG00);
    try std.testing.expectEqual(@as(u32, 0), reg0.CONVAREAST);
    try std.testing.expectEqual(@as(u32, 0), reg0.CONVAREAD);
}

test "dotf deinit clears REG00" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_enable(k_dotf_test_ch0));

    const reg0 = dotfRegs(k_dotf_test_ch0).?;
    try std.testing.expect((reg0.REG00 & @as(u32, soc.dotf.k_ra8_dotf_reg00_aes_enable)) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_deinit());
    try std.testing.expectEqual(@as(u32, 0), reg0.REG00);
}

test "dotf set_region happy" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());

    const r = makeRegion(k_dotf_test_ch0, k_dotf_test_slot0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch0, &r));

    const reg = dotfRegs(k_dotf_test_ch0).?;
    try std.testing.expectEqual(@as(u32, 0), reg.CONVAREAST);
    try std.testing.expectEqual(@as(u32, 0), reg.CONVAREAD);
}

test "dotf set_region null cfg" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch0, null));
}

test "dotf set_region bad channel" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    const r = makeRegion(k_dotf_test_ch0, k_dotf_test_slot0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_set_region(k_dotf_test_bad, &r));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_set_region(k_dotf_test_way, &r));
}

test "dotf set_region bad slot" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    const r = makeRegion(k_dotf_test_ch0, k_dotf_test_slot_bad);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch0, &r));
}

test "dotf set_region misaligned start" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    var r = makeRegion(k_dotf_test_ch0, k_dotf_test_slot0);
    r.start_addr = k_dotf_test_start_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch0, &r));
}

test "dotf set_region misaligned end" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    var r = makeRegion(k_dotf_test_ch0, k_dotf_test_slot0);
    r.end_addr = k_dotf_test_end_bad;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch0, &r));
}

test "dotf set_region start>end" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    var r = makeRegion(k_dotf_test_ch0, k_dotf_test_slot0);
    r.start_addr = k_dotf_test_high;
    r.end_addr = k_dotf_test_low;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch0, &r));
}

test "dotf set_region escapes XSPI window" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());

    var r = makeRegion(k_dotf_test_ch0, k_dotf_test_slot0);
    r.start_addr = k_dotf_test_oob_lo;
    r.end_addr = k_dotf_test_oob_lo + soc.dotf.k_ra8_dotf_addr_granule;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch0, &r));

    const r1 = makeRegion(k_dotf_test_ch0, k_dotf_test_slot0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch1, &r1));
}

test "dotf set_region overlap other channel" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());

    const r1 = makeRegion(k_dotf_test_ch1, k_dotf_test_slot0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch1, &r1));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_select_region(k_dotf_test_ch1, k_dotf_test_slot0));

    const r0: hal.dotf.Region = .{
        .start_addr = k_dotf_test_d1_start,
        .end_addr = k_dotf_test_d1_end,
        .key_index = k_dotf_test_key_idx_a,
        .region_id = k_dotf_test_slot0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch0, &r0));

    var r1b = makeRegion(k_dotf_test_ch1, k_dotf_test_slot1);
    r1b.start_addr = k_dotf_test_d1_start + (soc.dotf.k_ra8_dotf_addr_granule * 2);
    r1b.end_addr = r1b.start_addr + soc.dotf.k_ra8_dotf_addr_granule;
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch1, &r1b));
}

test "dotf select_region writes CONVAREAST/D" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    const r = makeRegion(k_dotf_test_ch0, k_dotf_test_slot0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch0, &r));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_select_region(k_dotf_test_ch0, k_dotf_test_slot0));
    const reg = dotfRegs(k_dotf_test_ch0).?;
    try std.testing.expectEqual(k_dotf_test_start_ok & @as(u32, soc.dotf.k_ra8_dotf_addr_mask), reg.CONVAREAST);
    try std.testing.expectEqual(k_dotf_test_end_ok & @as(u32, soc.dotf.k_ra8_dotf_addr_mask), reg.CONVAREAD);
}

test "dotf select_region unstaged slot" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.dotf.ra8_dotf_select_region(k_dotf_test_ch0, k_dotf_test_slot2));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_select_region(k_dotf_test_bad, k_dotf_test_slot0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_select_region(k_dotf_test_ch0, k_dotf_test_slot_bad));
}

test "dotf get_active_region round-trip" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    var out = std.mem.zeroes(hal.dotf.Region);
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.dotf.ra8_dotf_get_active_region(k_dotf_test_ch0, &out));

    const r = makeRegion(k_dotf_test_ch0, k_dotf_test_slot1);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch0, &r));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_select_region(k_dotf_test_ch0, k_dotf_test_slot1));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_get_active_region(k_dotf_test_ch0, &out));
    try std.testing.expectEqual(r.start_addr, out.start_addr);
    try std.testing.expectEqual(r.end_addr, out.end_addr);
    try std.testing.expectEqual(r.region_id, out.region_id);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.dotf.ra8_dotf_get_active_region(k_dotf_test_ch0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_get_active_region(k_dotf_test_bad, &out));
}

test "dotf multi-region staging on one channel" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());

    var slot: u8 = 0;
    while (slot < soc.dotf.k_ra8_dotf_max_regions) : (slot += 1) {
        const start = k_dotf_test_start_ok + (@as(u32, slot) * @as(u32, soc.dotf.k_ra8_dotf_addr_granule) * 2);
        const r: hal.dotf.Region = .{
            .start_addr = start,
            .end_addr = start + soc.dotf.k_ra8_dotf_addr_granule,
            .key_index = slot,
            .region_id = slot,
        };
        try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch0, &r));
    }

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_select_region(k_dotf_test_ch0, k_dotf_test_slot2));
    var out = std.mem.zeroes(hal.dotf.Region);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_get_active_region(k_dotf_test_ch0, &out));
    try std.testing.expectEqual(k_dotf_test_slot2, out.region_id);

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_select_region(k_dotf_test_ch0, k_dotf_test_slot0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_get_active_region(k_dotf_test_ch0, &out));
    try std.testing.expectEqual(k_dotf_test_slot0, out.region_id);
}

test "dotf install_key happy + sizes" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());

    const h128 = makeKeyHandle(hal.dotf.key_size_128, k_dotf_test_key_idx_a);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_install_key(k_dotf_test_ch0, &h128));

    const h192 = makeKeyHandle(hal.dotf.key_size_192, k_dotf_test_key_idx_a);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_install_key(k_dotf_test_ch0, &h192));

    const h256 = makeKeyHandle(hal.dotf.key_size_256, k_dotf_test_key_idx_a);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_install_key(k_dotf_test_ch1, &h256));
}

test "dotf install_key invalid args" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.dotf.ra8_dotf_install_key(k_dotf_test_ch0, null));

    var h = makeKeyHandle(hal.dotf.key_size_128, k_dotf_test_key_idx_a);
    h.valid = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_install_key(k_dotf_test_ch0, &h));

    h.valid = 1;
    h.size = @as(u32, @intCast(k_dotf_lit_xdeadbeef));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_install_key(k_dotf_test_ch0, &h));

    h.size = hal.dotf.key_size_128;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_install_key(k_dotf_test_bad, &h));
}

test "dotf set_iv" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    const iv = [soc.dotf.k_ra8_dotf_iv_word_count]u32{
        k_dotf_test_iv0,
        k_dotf_test_iv1,
        k_dotf_test_iv2,
        k_dotf_test_iv3,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_iv(k_dotf_test_ch0, &iv));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.dotf.ra8_dotf_set_iv(k_dotf_test_ch0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_set_iv(k_dotf_test_bad, &iv));
}

test "dotf rotate_key live" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());

    const r = makeRegion(k_dotf_test_ch0, k_dotf_test_slot0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch0, &r));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_select_region(k_dotf_test_ch0, k_dotf_test_slot0));
    const h_a = makeKeyHandle(hal.dotf.key_size_128, k_dotf_test_key_idx_a);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_install_key(k_dotf_test_ch0, &h_a));
    const iv = [soc.dotf.k_ra8_dotf_iv_word_count]u32{
        k_dotf_test_iv0,
        k_dotf_test_iv1,
        k_dotf_test_iv2,
        k_dotf_test_iv3,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_iv(k_dotf_test_ch0, &iv));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_enable(k_dotf_test_ch0));

    const reg = dotfRegs(k_dotf_test_ch0).?;
    try std.testing.expect((reg.REG00 & @as(u32, soc.dotf.k_ra8_dotf_reg00_aes_enable)) != 0);

    const h_b = makeKeyHandle(hal.dotf.key_size_256, k_dotf_test_key_idx_b);
    const iv2 = [soc.dotf.k_ra8_dotf_iv_word_count]u32{ 0x11111111, 0x22222222, 0x33333333, 0x44444444 };
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_rotate_key(k_dotf_test_ch0, &h_b, &iv2));

    try std.testing.expect((reg.REG00 & @as(u32, soc.dotf.k_ra8_dotf_reg00_aes_enable)) != 0);
    try std.testing.expectEqual(
        @as(u32, soc.dotf.k_ra8_dotf_reg00_key_size_256),
        reg.REG00 & @as(u32, soc.dotf.k_ra8_dotf_reg00_key_size_mask),
    );

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_rotate_key(k_dotf_test_ch0, &h_a, null));
}

test "dotf rotate_key invalid args" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());

    const h = makeKeyHandle(hal.dotf.key_size_128, k_dotf_test_key_idx_a);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.dotf.ra8_dotf_rotate_key(k_dotf_test_ch0, null, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_rotate_key(k_dotf_test_bad, &h, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, hal.dotf.ra8_dotf_rotate_key(k_dotf_test_ch0, &h, null));

    var bad = h;
    bad.size = @as(u32, @intCast(k_dotf_lit_xcafebabe));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_rotate_key(k_dotf_test_ch0, &bad, null));

    var bad2 = h;
    bad2.valid = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_rotate_key(k_dotf_test_ch0, &bad2, null));
}

test "dotf rotate_key disabled stays disabled" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    const r = makeRegion(k_dotf_test_ch0, k_dotf_test_slot0);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_set_region(k_dotf_test_ch0, &r));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_select_region(k_dotf_test_ch0, k_dotf_test_slot0));
    const h = makeKeyHandle(hal.dotf.key_size_192, k_dotf_test_key_idx_a);
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_rotate_key(k_dotf_test_ch0, &h, null));
    const reg = dotfRegs(k_dotf_test_ch0).?;
    try std.testing.expectEqual(@as(u32, 0), reg.REG00);
}

test "dotf enable writes default pattern" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_enable(k_dotf_test_ch1));

    const reg = dotfRegs(k_dotf_test_ch1).?;
    const expected: u32 = @as(u32, soc.dotf.k_ra8_dotf_reg00_mode_ctr) |
        @as(u32, soc.dotf.k_ra8_dotf_reg00_key_size_128) |
        @as(u32, soc.dotf.k_ra8_dotf_reg00_sca_en) |
        @as(u32, soc.dotf.k_ra8_dotf_reg00_aes_enable);
    try std.testing.expectEqual(expected, reg.REG00);
}

test "dotf enable bad channel" {
    prep();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_enable(k_dotf_test_bad));
}

test "dotf disable clears REG00" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_enable(k_dotf_test_ch0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_disable(k_dotf_test_ch0));

    const reg = dotfRegs(k_dotf_test_ch0).?;
    try std.testing.expectEqual(@as(u32, 0), reg.REG00);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_disable(k_dotf_test_bad));
}

test "dotf status read/clear round-trip" {
    prep();
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_enable(k_dotf_test_ch0));

    var mask: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_get_status(k_dotf_test_ch0, &mask));
    try std.testing.expect((mask & @as(u32, soc.dotf.k_ra8_dotf_reg00_aes_enable)) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_clear_status(k_dotf_test_ch0));
    try std.testing.expectEqual(c.k_ra8_ok, hal.dotf.ra8_dotf_get_status(k_dotf_test_ch0, &mask));
    try std.testing.expectEqual(@as(u32, 0), mask);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.dotf.ra8_dotf_get_status(k_dotf_test_ch0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_get_status(k_dotf_test_bad, &mask));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.dotf.ra8_dotf_clear_status(k_dotf_test_bad));
}
