// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_flash_edge_cases.c`.

const std = @import("std");
const c = @import("misc_part2_flash_img_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_flash_probe_end: u32 = 64;
const k_flash_core_clock_mhz: u16 = 200;
const k_flash_periph_clock_mhz: u8 = 100;
const k_flash_written_byte: u8 = 0x5A;
const k_flash_erased_byte: u8 = 0xFF;

const k_flash_edge_addr_extra_in: usize = 0x02C9F040;
const k_flash_edge_addr_extra_bad: u32 = 0x03100000;
const k_flash_edge_addr_below_mram: u32 = 0x01FFFFF0;

fn internalMakeCfg() c.ra8_flash_cfg_t {
    return .{
        .mrcfreq_mhz = k_flash_core_clock_mhz,
        .mrefreq_mhz = k_flash_periph_clock_mhz,
        .prefetch_en = true,
        .ecc_encoder_enable = true,
        .ecc_decoder_enable = true,
    };
}

test "flash blank_check on partially-erased page returns false" {
    c.ra8_fake_mmap_reset();
    const cfg = internalMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    const p: [*]volatile u8 = @ptrFromInt(k_flash_edge_addr_extra_in);
    for (0..16) |i| {
        p[i] = k_flash_erased_byte;
    }
    for (16..32) |i| {
        p[i] = @intCast(i);
    }

    var blank: bool = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_blank_check(k_flash_edge_addr_extra_in, 32, &blank));
    try std.testing.expect(!blank);

    blank = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_blank_check(k_flash_edge_addr_extra_in, 16, &blank));
    try std.testing.expect(blank);
}

test "flash blank_check spanning page boundary" {
    c.ra8_fake_mmap_reset();
    const cfg = internalMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    const p: [*]volatile u8 = @ptrFromInt(k_flash_edge_addr_extra_in);
    for (0..32) |i| {
        p[i] = k_flash_written_byte;
    }
    for (32..k_flash_probe_end) |i| {
        p[i] = k_flash_erased_byte;
    }

    var blank: bool = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_blank_check(k_flash_edge_addr_extra_in, 64, &blank));
    try std.testing.expect(!blank);
}

test "flash write_block rejects spans crossing the 32-byte page" {
    c.ra8_fake_mmap_reset();
    const buf: [32]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_write_block(@intCast(soc.flash.k_ra8_flash_code_start + 30), &buf, 8, c.k_ra8_flash_world_ns),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_write_block(@intCast(soc.flash.k_ra8_flash_code_start + 28), &buf, 8, c.k_ra8_flash_world_ns),
    );
}

test "flash config_set_write returns hw_error when MSTATR sets OTERR" {
    c.ra8_fake_mmap_reset();
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(
        soc.flash.k_ra8_mstatr_mask_mrdy | soc.flash.k_ra8_mstatr_mask_oterr,
    );

    const buf: [soc.flash.k_ra8_mram_config_set_word_count]u16 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_error,
        c.ra8_flash_config_set_write(@intCast(k_flash_edge_addr_extra_in), &buf),
    );
}

test "flash extra_mram_erase rejects address outside the window" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_extra_mram_erase(k_flash_edge_addr_extra_bad));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_extra_mram_erase(k_flash_edge_addr_below_mram),
    );
}

test "flash config_set_write returns hw_timeout if MRDY never asserts" {
    c.ra8_fake_mmap_reset();
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = 0;

    const buf: [soc.flash.k_ra8_mram_config_set_word_count]u16 = @splat(0);
    const r = c.ra8_flash_config_set_write(@intCast(k_flash_edge_addr_extra_in), &buf);
    try std.testing.expect(r == c.k_ra8_err_hw_timeout or r == c.k_ra8_err_hw_error);
}

test "flash MC/DC: window_allows_pure AND" {
    try std.testing.expect(hal.flash.priv_ra8_flash_internal_window_allows_pure(0x100, 16, 0, 0));
    try std.testing.expect(hal.flash.priv_ra8_flash_internal_window_allows_pure(0xFFFFFFFF, 1, 0, 0));

    try std.testing.expect(hal.flash.priv_ra8_flash_internal_window_allows_pure(0x200, 16, 0x100, 0x300));
    try std.testing.expect(!hal.flash.priv_ra8_flash_internal_window_allows_pure(0x50, 16, 0x100, 0x300));

    try std.testing.expect(!hal.flash.priv_ra8_flash_internal_window_allows_pure(0x2F0, 32, 0, 0x300));
    try std.testing.expect(hal.flash.priv_ra8_flash_internal_window_allows_pure(0x2F0, 16, 0, 0x300));
}

test "flash MC/DC: wait_buffer_ready AND (line 150)" {
    c.ra8_fake_mmap_reset();

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(
        soc.flash.k_ra8_mrcps_mask_prgbsyc | soc.flash.k_ra8_mrcps_mask_abuffull,
    );
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.flash.priv_ra8_flash_internal_wait_buffer_ready_call(2));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(soc.flash.k_ra8_mrcps_mask_prgbsyc);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.flash.priv_ra8_flash_internal_wait_buffer_ready_call(2));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(soc.flash.k_ra8_mrcps_mask_abuffull);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.flash.priv_ra8_flash_internal_wait_buffer_ready_call(2));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.flash.priv_ra8_flash_internal_wait_buffer_ready_call(2));
}

test "flash MC/DC: wait_commit_done AND (line 181)" {
    c.ra8_fake_mmap_reset();

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.flash.priv_ra8_flash_internal_wait_commit_done_call(2));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(
        soc.flash.k_ra8_mrcps_mask_abufemp | soc.flash.k_ra8_mrcps_mask_prgbsyc,
    );
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.flash.priv_ra8_flash_internal_wait_commit_done_call(2));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(soc.flash.k_ra8_mrcps_mask_prgbsyc);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.flash.priv_ra8_flash_internal_wait_commit_done_call(2));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(soc.flash.k_ra8_mrcps_mask_abufemp);
    try std.testing.expectEqual(c.k_ra8_ok, hal.flash.priv_ra8_flash_internal_wait_commit_done_call(2));
}
