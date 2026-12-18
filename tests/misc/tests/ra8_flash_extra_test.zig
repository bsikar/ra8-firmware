// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_flash_extra.c`.

const std = @import("std");
const c = @import("misc_part2_flash_img_compat");
const soc = @import("soc_ra8");
const hal = @import("ra8_hal");

const k_flash_extra_stamp_mcntdtr1: u32 = 0x80000000;
const k_flash_extra_stamp_mcntdtr0: u32 = 0xFFFFFFFF;
const k_flash_extra_stamp_mcntdtr12: u32 = 0xFFFFFFFF;
const k_flash_extra_stamp_mrcrtea: u32 = 0x11111111;
const k_flash_extra_stamp_mrcrdea: u32 = 0x22222222;
const k_flash_extra_stamp_mrertea: u32 = 0x33333333;
const k_flash_extra_stamp_mrerdea: u32 = 0x44444444;
const k_flash_extra_stamp_mrcpea: u32 = 0xCAFEBABE;

test "flash config_set_write validation" {
    c.ra8_fake_mmap_reset();

    const buf: [soc.flash.k_ra8_mram_config_set_word_count]u16 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_config_set_write(0x02C9F040, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_config_set_write(0x00000000, &buf));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_config_set_write(0xFFFFFFFF, &buf));

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_config_set_write(@intCast(c.k_test_addr_extra_in), &buf),
    );
}

test "flash config_set_write OFS window" {
    c.ra8_fake_mmap_reset();
    const buf: [soc.flash.k_ra8_mram_config_set_word_count]u16 = @splat(0);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_config_set_write(@intCast(soc.flash.k_ra8_flash_ofs_start), &buf),
    );
    try std.testing.expectEqual(
        @as(u32, @intCast(soc.flash.k_ra8_flash_ofs_start)),
        soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_msaddr)).*,
    );
}

test "flash config_set_write MC/DC: in_extra T,T pair" {
    c.ra8_fake_mmap_reset();
    const buf: [soc.flash.k_ra8_mram_config_set_word_count]u16 = @splat(0);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_config_set_write(@intCast(soc.flash.k_ra8_flash_extra_start), &buf),
    );
}

test "flash extra_mram_write validation" {
    c.ra8_fake_mmap_reset();
    const buf: [soc.flash.k_ra8_mram_write_size_bytes]u8 = @splat(0);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_flash_extra_mram_write(@intCast(c.k_test_addr_extra_in), null, 4),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_extra_mram_write(@intCast(c.k_test_addr_extra_in), &buf, 0),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_extra_mram_write(@intCast(c.k_test_addr_extra_in), &buf, 33),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_extra_mram_write(0x00000000, &buf, 4));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_extra_mram_write(@intCast(c.k_test_addr_extra_bad), &buf, 4),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_extra_mram_write(@intCast(soc.flash.k_ra8_flash_extra_start + 30), &buf, 4),
    );
}

test "flash extra_mram_write rejects permanent-OTP structures" {
    c.ra8_fake_mmap_reset();
    const buf: [soc.flash.k_ra8_mram_write_size_bytes]u8 = @splat(0);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_extra_mram_write(@intCast(soc.flash.k_ra8_flash_gpotp_start), &buf, 16),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_extra_mram_write(@intCast(soc.flash.k_ra8_flash_extra_locked_start), &buf, 16),
    );
}

test "flash extra_mram_write success pads payload" {
    c.ra8_fake_mmap_reset();
    const buf = [_]u8{ 0xA5, 0x5A, 0xC3 };
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_extra_mram_write(@intCast(soc.flash.k_ra8_flash_extra_start), &buf, buf.len),
    );
    try std.testing.expectEqual(
        @as(u32, @intCast(soc.flash.k_ra8_flash_extra_start)),
        soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_msaddr)).*,
    );
}

test "flash extra_mram_write emits 0xE8 Program opcode" {
    c.ra8_fake_mmap_reset();
    hal.flash.ra8_flash_internal_maci_log_reset();

    var buf: [16]u8 = @splat(0);
    for (0..16) |i| {
        buf[i] = @intCast(0x10 + i);
    }

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_extra_mram_write(@intCast(soc.flash.k_ra8_flash_extra_start), &buf, buf.len),
    );

    try std.testing.expectEqual(
        @as(u32, @intCast(soc.flash.k_ra8_flash_extra_start)),
        soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_msaddr)).*,
    );
    try std.testing.expectEqual(@as(u32, 3), hal.flash.g_ra8_flash_maci_cmd8_len);
    try std.testing.expectEqual(@as(u8, @intCast(soc.flash.k_ra8_maci_cmd_program)), hal.flash.g_ra8_flash_maci_cmd8_log[0]);
    try std.testing.expectEqual(@as(u8, @intCast(soc.flash.k_ra8_maci_cmd_word_count_n)), hal.flash.g_ra8_flash_maci_cmd8_log[1]);
    try std.testing.expectEqual(@as(u8, @intCast(soc.flash.k_ra8_maci_cmd_final)), hal.flash.g_ra8_flash_maci_cmd8_log[2]);

    try std.testing.expectEqual(@as(u32, 8), hal.flash.g_ra8_flash_maci_cmd16_len);
    for (0..8) |i| {
        const expect: u16 = @as(u16, buf[i * 2]) | (@as(u16, buf[i * 2 + 1]) << 8);
        try std.testing.expectEqual(expect, hal.flash.g_ra8_flash_maci_cmd16_log[i]);
    }
}

test "flash config_set_write OFS emits 0x40 Config-Set opcode" {
    c.ra8_fake_mmap_reset();
    hal.flash.ra8_flash_internal_maci_log_reset();

    const words: [soc.flash.k_ra8_mram_config_set_word_count]u16 = @splat(0);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_config_set_write(@intCast(soc.flash.k_ra8_flash_ofs_start), &words),
    );

    try std.testing.expectEqual(@as(u32, 3), hal.flash.g_ra8_flash_maci_cmd8_len);
    try std.testing.expectEqual(@as(u8, @intCast(soc.flash.k_ra8_maci_cmd_config_set)), hal.flash.g_ra8_flash_maci_cmd8_log[0]);
    try std.testing.expectEqual(@as(u8, @intCast(soc.flash.k_ra8_maci_cmd_word_count_n)), hal.flash.g_ra8_flash_maci_cmd8_log[1]);
    try std.testing.expectEqual(@as(u8, @intCast(soc.flash.k_ra8_maci_cmd_final)), hal.flash.g_ra8_flash_maci_cmd8_log[2]);
}

test "flash extra_mram_erase validation" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_extra_mram_erase(0x02C9F005));
}

test "flash arc validation" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_flash_deinit();

    var out: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_arc_read(c.k_ra8_flash_arc_sec, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_arc_read(99, &out));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_arc_increment(99));

    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_flash_arc_read(c.k_ra8_flash_arc_sec, &out));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_flash_arc_increment(c.k_ra8_flash_arc_sec));
}

test "flash ARC OEMBL read and increment paths" {
    c.ra8_fake_mmap_reset();
    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mcntdtr0)).* = 0x00000003;
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mcntdtr1)).* = k_flash_extra_stamp_mcntdtr1;
    var count: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_arc_read(c.k_ra8_flash_arc_oembl, &count));
    try std.testing.expectEqual(@as(u32, 3), count);
    try std.testing.expectEqual(
        @as(u8, @intCast(soc.flash.k_ra8_mcntselr_oembl)),
        soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mcntselr)).* & @as(u8, @intCast(soc.flash.k_ra8_mcntselr_mask)),
    );

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mcntdtr0)).* = 0x00000001;
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mcntdtr1)).* = 0x00000000;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_arc_increment(c.k_ra8_flash_arc_oembl));

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mcntdtr0)).* = k_flash_extra_stamp_mcntdtr0;
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mcntdtr1)).* = k_flash_extra_stamp_mcntdtr12;
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_flash_arc_increment(c.k_ra8_flash_arc_oembl));

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_flash_arc_read(c.k_ra8_flash_arc_oembl, &count));
}

test "flash zeroize_huk paths" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_flash_deinit();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_flash_zeroize_huk());

    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_zeroize_huk());
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.flash.k_ra8_mrezc_full_zero)),
        soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrezc)).*,
    );
}

test "flash zeroize_huk timeout" {
    c.ra8_fake_mmap_reset();
    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrezs)).* = @intCast(soc.flash.k_ra8_mrezs_mask_whukexe);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_flash_zeroize_huk());
}

test "flash set_security_attribution" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_security_attribution(0x55AA));
    try std.testing.expectEqual(@as(u16, 0x55AA), soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_msar)).*);
}

test "flash msuinitr_kick" {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_msuinitr_kick());

    const reg_ptr: *const volatile anyopaque = @ptrCast(soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_msuinitr)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(reg_ptr, 2));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_msuinitr_kick());
    c.ra8_fake_mmio_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(reg_ptr));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_flash_msuinitr_kick());
    c.ra8_fake_mmio_reset();
}

test "flash set_ecc_*_enable" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_ecc_encoder_enable(true));
    try std.testing.expectEqual(
        @as(u16, 1),
        soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrceecc)).* & @as(u16, @intCast(soc.flash.k_ra8_mrceecc_mask_eccen)),
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_ecc_decoder_enable(false));
    try std.testing.expectEqual(
        @as(u16, 0),
        soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcdecc)).* & @as(u16, @intCast(soc.flash.k_ra8_mrcdecc_mask_dececen)),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_ecc_encoder_enable(false));
    try std.testing.expectEqual(
        @as(u16, 0),
        soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrceecc)).* & @as(u16, @intCast(soc.flash.k_ra8_mrceecc_mask_eccen)),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_ecc_decoder_enable(true));
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.flash.k_ra8_mrcdecc_mask_dececen)),
        soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcdecc)).* & @as(u16, @intCast(soc.flash.k_ra8_mrcdecc_mask_dececen)),
    );
}

test "flash get_ecc_error_addr" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_get_ecc_error_addr(null, null, null, null));

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mrcrtea)).* = k_flash_extra_stamp_mrcrtea;
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mrcrdea)).* = k_flash_extra_stamp_mrcrdea;
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mrertea)).* = k_flash_extra_stamp_mrertea;
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mrerdea)).* = k_flash_extra_stamp_mrerdea;
    var a: u32 = 0;
    var b: u32 = 0;
    var cc: u32 = 0;
    var d: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_get_ecc_error_addr(&a, &b, &cc, &d));
    try std.testing.expectEqual(@as(u32, 0x11111111), a);
    try std.testing.expectEqual(@as(u32, 0x22222222), b);
    try std.testing.expectEqual(@as(u32, 0x33333333), cc);
    try std.testing.expectEqual(@as(u32, 0x44444444), d);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_get_ecc_error_addr(&a, null, &cc, &d));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_get_ecc_error_addr(&a, &b, null, &d));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_get_ecc_error_addr(&a, &b, &cc, null));
}

test "flash get_program_error_addr" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_get_program_error_addr(null));
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mrcpea)).* = k_flash_extra_stamp_mrcpea;
    var addr: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_get_program_error_addr(&addr));
    try std.testing.expectEqual(@as(u32, 0xCAFEBABE), addr);
}

test "flash update_clock_freq" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_update_clock_freq(0xFFFF, 100));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_update_clock_freq(100, 0xFF));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_update_clock_freq(150, 75));
    const want_mrcfreq: u32 = (@as(u32, 0x1E) << 24) | 150;
    try std.testing.expectEqual(want_mrcfreq, soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mrcfreq)).*);
}

test "flash set_update_transfer" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_set_update_transfer(99));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_update_transfer(0x05));
    try std.testing.expectEqual(@as(u8, 0x05), soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mctrlsr)).*);
}

test "flash get_update_status" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_get_update_status(null, null, null));

    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mctrstatr)).* = @intCast(
        soc.flash.k_ra8_mctrstatr_mask_busy | soc.flash.k_ra8_mctrstatr_mask_done | soc.flash.k_ra8_mctrstatr_mask_err,
    );
    var b: u8 = 0;
    var d: u8 = 0;
    var e: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_get_update_status(&b, &d, &e));
    try std.testing.expectEqual(@as(u8, 1), b);
    try std.testing.expectEqual(@as(u8, 1), d);
    try std.testing.expectEqual(@as(u8, 1), e);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_get_update_status(&b, null, &e));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_get_update_status(&b, &d, null));
}
