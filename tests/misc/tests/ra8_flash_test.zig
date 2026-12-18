// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_flash.c`.

const std = @import("std");
const c = @import("misc_part2_flash_img_compat");
const soc = @import("soc_ra8");

const k_flash_cfg_mrefreq_mhz: u8 = 0xFF;
const k_flash_stamp_mrcps: u8 = 0x21;
const k_flash_stamp_mrcps2: u8 = 0xFF;

test "flash init happy" {
    c.ra8_fake_mmap_reset();

    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    try std.testing.expectEqual(@as(u16, 0), soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcpc0)).* & 0x01);
    try std.testing.expectEqual(@as(u16, 0), soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcpc1)).* & 0x01);
    try std.testing.expectEqual(@as(u8, 0), soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrpsc)).*);
    try std.testing.expectEqual(@as(u8, 1), soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcpfb)).*);
    const mrceecc = soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrceecc)).*;
    try std.testing.expectEqual(@as(u16, 1), mrceecc & @as(u16, @intCast(soc.flash.k_ra8_mrceecc_mask_eccen)));
}

test "flash init null cfg" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_init(null));
}

test "flash init bad mrcfreq" {
    c.ra8_fake_mmap_reset();
    var cfg = c.make_cfg();
    cfg.mrcfreq_mhz = @intCast(c.k_test_bad_freq);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_init(&cfg));
}

test "flash init bad mrefreq" {
    c.ra8_fake_mmap_reset();
    var cfg = c.make_cfg();
    cfg.mrefreq_mhz = k_flash_cfg_mrefreq_mhz;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_init(&cfg));
}

test "flash init optional features disabled" {
    c.ra8_fake_mmap_reset();
    var cfg = c.make_cfg();
    cfg.prefetch_en = false;
    cfg.ecc_encoder_enable = false;
    cfg.ecc_decoder_enable = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));
    try std.testing.expectEqual(@as(u8, 0), soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcpfb)).*);
    try std.testing.expectEqual(
        @as(u16, 0),
        soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrceecc)).* & @as(u16, @intCast(soc.flash.k_ra8_mrceecc_mask_eccen)),
    );
    try std.testing.expectEqual(
        @as(u16, 0),
        soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcdecc)).* & @as(u16, @intCast(soc.flash.k_ra8_mrcdecc_mask_dececen)),
    );
}

test "flash deinit locks" {
    c.ra8_fake_mmap_reset();
    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(soc.flash.k_ra8_mrcps_mask_errors);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_deinit());

    try std.testing.expectEqual(@as(u8, 0), soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrpsc)).*);
    try std.testing.expectEqual(@as(u8, 1), soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcpfb)).*);
    try std.testing.expectEqual(@as(u16, 0), soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcpc0)).* & 0x01);
    try std.testing.expectEqual(@as(u16, 0), soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcpc1)).* & 0x01);
}

test "flash get_status paths" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_get_status(null));

    const expected: u8 = @intCast(soc.flash.k_ra8_mrcps_mask_prgerrc | soc.flash.k_ra8_mrcps_mask_abufemp);
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = expected;

    var got: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_get_status(&got));
    try std.testing.expectEqual(expected, got);
}

test "flash get_extended_status" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_get_extended_status(null));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = k_flash_stamp_mrcps;
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mastat)).* = @intCast(soc.flash.k_ra8_mastat_mask_cmdlk);
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrezs)).* = @intCast(soc.flash.k_ra8_mrezs_mask_whukzf);
    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mcmdr)).* = @intCast(soc.flash.k_ra8_mcmdr_mask_cmd_progress);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);

    var s = std.mem.zeroes(c.ra8_flash_status_ext_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_get_extended_status(&s));
    try std.testing.expectEqual(@as(u8, 0x21), s.mrcps);
    try std.testing.expectEqual(@as(u8, @intCast(soc.flash.k_ra8_mastat_mask_cmdlk)), s.mastat);
    try std.testing.expectEqual(@as(u8, @intCast(soc.flash.k_ra8_mrezs_mask_whukzf)), s.mrezs);
    try std.testing.expectEqual(@as(u16, @intCast(soc.flash.k_ra8_mcmdr_mask_cmd_progress)), s.mcmdr);
    try std.testing.expectEqual(@as(u32, @intCast(soc.flash.k_ra8_mstatr_mask_mrdy)), s.mstatr);
}

test "flash clear_status paths" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_clear_status(@intCast(soc.flash.k_ra8_mrcps_mask_prgbsyc)),
    );

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = k_flash_stamp_mrcps2;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_clear_status(@intCast(soc.flash.k_ra8_mrcps_mask_errors)));
    try std.testing.expectEqual(
        @as(u8, @intCast(soc.flash.k_ra8_mrcps_mask_errors)),
        soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).*,
    );
}

test "flash set_rww_disable" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_rww_disable(true));
    try std.testing.expectEqual(@as(u8, 0), soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcpfb)).*);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_rww_disable(false));
    try std.testing.expectEqual(@as(u8, 1), soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcpfb)).*);
}

test "flash write_block validation" {
    c.ra8_fake_mmap_reset();
    const buf: [soc.flash.k_ra8_mram_write_size_bytes]u8 = @splat(0);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_flash_write_block(@intCast(c.k_test_addr_in_mram), null, 1, c.k_ra8_flash_world_ns),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_write_block(@intCast(c.k_test_addr_in_mram), &buf, 0, c.k_ra8_flash_world_ns),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_write_block(@intCast(c.k_test_addr_in_mram), &buf, 33, c.k_ra8_flash_world_ns),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_write_block(@intCast(c.k_test_addr_below_mram), &buf, 4, c.k_ra8_flash_world_ns),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_write_block(@intCast(c.k_test_addr_above_mram), &buf, 4, c.k_ra8_flash_world_ns),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_write_block(@intCast(soc.flash.k_ra8_flash_code_start + 30), &buf, 4, c.k_ra8_flash_world_ns),
    );
}

test "flash erase_block alignment" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_erase_block(@intCast(c.k_test_addr_misaligned), c.k_ra8_flash_world_ns),
    );
}

test "flash write_block fake reachable paths" {
    c.ra8_fake_mmap_reset();
    const buf = [_]u8{ 0x11, 0x22, 0x33, 0x44 };

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(soc.flash.k_ra8_mrcps_mask_abufemp);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_write_block(@intCast(c.k_test_addr_in_mram), &buf, buf.len, c.k_ra8_flash_world_s),
    );
    const in_mram_ptr: *volatile u8 = @ptrFromInt(c.k_test_addr_in_mram);
    try std.testing.expectEqual(@as(u8, 0x11), in_mram_ptr.*);
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.flash.k_ra8_mrcpc1_key_disable)),
        soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcpc1)).*,
    );
    try std.testing.expectEqual(@as(u8, 0), soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrpsc)).*);
    try std.testing.expectEqual(@as(u8, 1), soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcpfb)).*);

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(
        soc.flash.k_ra8_mrcps_mask_abufemp | soc.flash.k_ra8_mrcps_mask_prgerrc,
    );
    try std.testing.expectEqual(
        c.k_ra8_err_hw_error,
        c.ra8_flash_write_block(@intCast(c.k_test_addr_in_mram + 4), &buf, buf.len, c.k_ra8_flash_world_ns),
    );
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.flash.k_ra8_mrcpc0_key_disable)),
        soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcpc0)).*,
    );
}

test "flash block_protect_set" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_block_protect_set(c.k_ra8_flash_world_ns, false, true),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_block_protect_set(c.k_ra8_flash_world_ns, true, false));
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.flash.k_ra8_mrcbprot0_key_lock)),
        soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcbprot0)).*,
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_block_protect_set(c.k_ra8_flash_world_s, false, false));
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.flash.k_ra8_mrcbprot1_key_unlock)),
        soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcbprot1)).*,
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_block_protect_set(c.k_ra8_flash_world_s, true, true));
}

test "flash pe_mode round trip" {
    c.ra8_fake_mmap_reset();

    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mentryr)).* = @intCast(soc.flash.k_ra8_mentryr_mask_pe_mode);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_enter_pe_mode());

    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mentryr)).* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_exit_pe_mode());
}

test "flash P/E transitions time out when MENTRYR status never converges" {
    const entry_reg: *const volatile anyopaque = @ptrCast(soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mentryr)));

    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(entry_reg));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_flash_enter_pe_mode());

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(entry_reg));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_flash_exit_pe_mode());

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(entry_reg));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_flash_suspend());

    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(entry_reg));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_flash_resume());

    c.ra8_fake_mmio_reset();
}

test "flash force_stop happy" {
    c.ra8_fake_mmap_reset();
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_force_stop());
}

test "flash force_stop cmdlk" {
    c.ra8_fake_mmap_reset();
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mastat)).* = @intCast(soc.flash.k_ra8_mastat_mask_cmdlk);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_flash_force_stop());
}

test "flash force_stop timeout" {
    c.ra8_fake_mmap_reset();
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_flash_force_stop());
}

test "flash reset happy" {
    c.ra8_fake_mmap_reset();
    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mentryr)).* = @intCast(soc.flash.k_ra8_mentryr_mask_pe_mode);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_reset());
}

test "flash reset not initialized and stop error" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_flash_deinit();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_flash_reset());

    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mastat)).* = @intCast(soc.flash.k_ra8_mastat_mask_cmdlk);
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_flash_reset());
}

test "flash set_startup_area temporary" {
    c.ra8_fake_mmap_reset();
    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mentryr)).* = @intCast(soc.flash.k_ra8_mentryr_mask_pe_mode);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_startup_area(c.k_ra8_flash_startup_alternate, true));
    const want: u16 = @intCast(soc.flash.k_ra8_msuacr_key | soc.flash.k_ra8_msuacr_swap_alternate);
    try std.testing.expectEqual(want, soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_msuacr)).*);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_set_startup_area(99, true));
}

test "flash set_startup_area default and permanent" {
    c.ra8_fake_mmap_reset();
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_startup_area(c.k_ra8_flash_startup_default, true));
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.flash.k_ra8_msuacr_key | soc.flash.k_ra8_msuacr_swap_default)),
        soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_msuacr)).*,
    );

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_startup_area(c.k_ra8_flash_startup_default, false));
    try std.testing.expectEqual(
        @as(u32, @intCast(soc.flash.k_ra8_msaddr_config_set_startup)),
        soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_msaddr)).*,
    );
}

test "flash get_startup_area" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_get_startup_area(null, null));

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_msuasmon)).* = @intCast(
        soc.flash.k_ra8_msuasmon_mask_btflg | soc.flash.k_ra8_msuasmon_mask_fspr,
    );
    var btflg: u8 = 0;
    var fspr: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_get_startup_area(&btflg, &fspr));
    try std.testing.expectEqual(@as(u8, 1), btflg);
    try std.testing.expectEqual(@as(u8, 1), fspr);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_get_startup_area(&btflg, null));
}
