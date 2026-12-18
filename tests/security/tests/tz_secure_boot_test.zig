// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_tz_secure_boot.c`.
//! Verifies SAU layout sanity, partition installation, IPCSAR unlock sequence,
//! BLXNS transition state, and NS RoT header guards via the C ABI.

const std = @import("std");
const c = @import("security_test_compat");

const k_t_magic_invert: u32 = 0xFFFFFFFF;
const k_test_tz_code_nsc_base: u32 = 0x10000000;
const k_test_tz_code_nsc_limit: u32 = 0x100FFFE0;
const k_test_tz_ns_mram_base: u32 = 0x02080000;
const k_test_tz_ns_mram_limit: u32 = 0x020FFFE0;
const k_test_tz_sram_nsc_base: u32 = 0x12000000;
const k_test_tz_sram_nsc_limit: u32 = 0x1200FFE0;
const k_test_tz_ns_sram_base: u32 = c.k_ra8_board_noinit_base + c.k_ra8_board_noinit_size;
const k_test_tz_ns_sram_limit: u32 = 0x221FFFE0;
const k_test_tz_ns_per_base: u32 = c.k_ra8_periph_bus_ns_base_addr;
const k_test_tz_ns_per_limit: u32 = 0x5FFFFFE0;
const k_test_tz_ipcsar_expected: u32 = 0x00050000;
const k_test_tz_ipcpar_expected: u32 = 0x00000000;

const k_test_tz_sregion_count: u32 = 8;
const k_test_tz_stale_region: u32 = 7;
const k_test_tz_stale_word: u32 = 0xDEADBEE1;

fn sauSetup() void {
    c.ra8_fake_mmap_reset();
    const sau = c.ra8_sau_regs();
    sau.* = std.mem.zeroes(c.r_sau_regs_t);
    sau.*.TYPE = k_test_tz_sregion_count;
    sau.*.RNR = k_test_tz_stale_region;
    sau.*.RBAR = k_test_tz_stale_word;
    sau.*.RLAR = k_test_tz_stale_word;
}

test "tz_secure_boot: SAU layout sanity (no overlap, NSC outside MRAM)" {
    const mram_secure_start: u32 = c.k_ra8_board_mram_base;
    const mram_secure_end: u32 = 0x0207FFFF;
    try std.testing.expect(k_test_tz_code_nsc_base > mram_secure_end);
    try std.testing.expect(k_test_tz_sram_nsc_base > mram_secure_end);
    try std.testing.expect(k_test_tz_code_nsc_limit > mram_secure_end);

    try std.testing.expect((k_test_tz_code_nsc_base & 0xFF000000) != mram_secure_start);
    try std.testing.expect((k_test_tz_sram_nsc_base & 0xFF000000) != mram_secure_start);

    try std.testing.expect(k_test_tz_code_nsc_limit < k_test_tz_ns_mram_base or
        k_test_tz_ns_mram_limit < k_test_tz_code_nsc_base);
    try std.testing.expect(k_test_tz_ns_mram_limit < k_test_tz_sram_nsc_base);
    try std.testing.expect(k_test_tz_sram_nsc_limit < k_test_tz_ns_sram_base);
    try std.testing.expect(k_test_tz_ns_sram_limit < k_test_tz_ns_per_base);

    try std.testing.expectEqual(@as(u32, 0), k_test_tz_code_nsc_base & 0x1F);
    try std.testing.expectEqual(@as(u32, 0), k_test_tz_code_nsc_limit & 0x1F);
    try std.testing.expectEqual(@as(u32, 0), k_test_tz_ns_mram_base & 0x1F);
    try std.testing.expectEqual(@as(u32, 0), k_test_tz_ns_mram_limit & 0x1F);
    try std.testing.expectEqual(@as(u32, 0), k_test_tz_sram_nsc_base & 0x1F);
    try std.testing.expectEqual(@as(u32, 0), k_test_tz_sram_nsc_limit & 0x1F);
    try std.testing.expectEqual(@as(u32, 0), k_test_tz_ns_sram_base & 0x1F);
    try std.testing.expectEqual(@as(u32, 0), k_test_tz_ns_sram_limit & 0x1F);
    try std.testing.expectEqual(@as(u32, 0), k_test_tz_ns_per_base & 0x1F);
    try std.testing.expectEqual(@as(u32, 0), k_test_tz_ns_per_limit & 0x1F);
}

test "tz_secure_boot: sau_init -> step=sau_done" {
    c.ra8_tz_secure_boot_host_reset();
    sauSetup();
    try std.testing.expectEqual(c.k_ra8_tz_secure_boot_step_idle, c.ra8_tz_secure_boot_get_step());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_secure_boot_sau_init());
    try std.testing.expectEqual(c.k_ra8_tz_secure_boot_step_sau_done, c.ra8_tz_secure_boot_get_step());
}

test "tz_secure_boot: sau_init installs the partition and clears the tail" {
    c.ra8_tz_secure_boot_host_reset();
    sauSetup();
    const sau = c.ra8_sau_regs();
    try std.testing.expect((sau.*.RLAR & c.k_ra8_sau_rlar_enable) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_secure_boot_sau_init());

    try std.testing.expectEqual(k_test_tz_sregion_count - 1, sau.*.RNR);
    try std.testing.expectEqual(@as(u32, 0), sau.*.RBAR);
    try std.testing.expectEqual(@as(u32, 0), sau.*.RLAR);

    try std.testing.expect(c.ra8_sau_is_enabled());
    try std.testing.expectEqual(c.k_ra8_sau_ctrl_enable, sau.*.CTRL);
}

test "tz_secure_boot: sau_init refuses silicon below five regions" {
    c.ra8_tz_secure_boot_host_reset();
    sauSetup();

    c.ra8_sau_regs().*.TYPE = c.k_ra8_tz_sau_region_count - 1;
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_tz_secure_boot_sau_init());
    try std.testing.expectEqual(c.k_ra8_tz_secure_boot_step_idle, c.ra8_tz_secure_boot_get_step());
    try std.testing.expect(!c.ra8_sau_is_enabled());
}

test "tz_secure_boot: security_init IPCSAR unlock sequence" {
    c.ra8_tz_secure_boot_host_reset();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_tz_secure_boot_security_init(k_test_tz_ipcsar_expected, k_test_tz_ipcpar_expected),
    );
    try std.testing.expectEqual(c.k_ra8_tz_secure_boot_step_prcr_relocked, c.ra8_tz_secure_boot_get_step());
}

test "tz_secure_boot: jump_ns guards + capture (MC/DC reset_entry)" {
    c.ra8_tz_secure_boot_host_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_tz_secure_boot_jump_ns(null));

    c.ra8_tz_secure_boot_host_reset();
    var scratch: [16]u8 align(4) = @splat(0);
    const misaligned: *const u32 = blk: {
        @setRuntimeSafety(false);
        break :blk @ptrFromInt(@intFromPtr(&scratch[1]));
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_tz_secure_boot_jump_ns(misaligned));

    c.ra8_tz_secure_boot_host_reset();
    const happy_vt = [_]u32{ 0x22180000, 0x02080101 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_secure_boot_jump_ns(&happy_vt));
    try std.testing.expectEqual(@as(u32, 0x02080101), c.ra8_tz_secure_boot_host_blxns_target());

    c.ra8_tz_secure_boot_host_reset();
    const zero_reset = [_]u32{ 0x22180000, 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_tz_secure_boot_jump_ns(&zero_reset));

    c.ra8_tz_secure_boot_host_reset();
    const erased_reset = [_]u32{ 0x22180000, std.math.maxInt(u32) };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_tz_secure_boot_jump_ns(&erased_reset));
}

test "tz_secure_boot: run happy path -> step=branched" {
    c.ra8_tz_secure_boot_host_reset();
    sauSetup();

    const ns_vt = [_]u32{ 0x22180000, 0x02080101 };
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_tz_secure_boot_run(k_test_tz_ipcsar_expected, k_test_tz_ipcpar_expected, &ns_vt),
    );
    try std.testing.expectEqual(c.k_ra8_tz_secure_boot_step_branched, c.ra8_tz_secure_boot_get_step());
    try std.testing.expectEqual(@as(u32, 0x02080101), c.ra8_tz_secure_boot_host_blxns_target());

    c.ra8_tz_secure_boot_host_reset();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_tz_secure_boot_run(k_test_tz_ipcsar_expected, k_test_tz_ipcpar_expected, null),
    );
}

test "tz_secure_boot: ra8_tz_ns_signed_body_len reads fixed-offset header" {
    const k_hdr_word_magic: usize = c.k_ra8_tz_ns_rot_header_offset / @sizeOf(u32);
    const k_hdr_word_len: usize = k_hdr_word_magic + 1;
    const k_img_words: usize = k_hdr_word_len + 1;
    const k_test_body_len: u32 = 0x1234;

    var img: [k_img_words]u32 = @splat(0);
    img[k_hdr_word_magic] = c.k_ra8_tz_ns_rot_header_magic;
    img[k_hdr_word_len] = k_test_body_len;

    try std.testing.expectEqual(k_test_body_len, c.ra8_tz_ns_signed_body_len(&img));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_tz_ns_signed_body_len(null));

    img[k_hdr_word_magic] = c.k_ra8_tz_ns_rot_header_magic ^ k_t_magic_invert;
    try std.testing.expectEqual(@as(u32, 0), c.ra8_tz_ns_signed_body_len(&img));
}
