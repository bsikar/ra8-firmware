// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_flash_ops.c`.

const std = @import("std");
const c = @import("misc_part2_flash_img_compat");
const soc = @import("soc_ra8");

const k_flash_ops_stamp_mrcrtea: u32 = 0xC0DECAFE;
const k_flash_ops_stamp_mrcpea: u32 = 0x42424242;
const k_flash_ops_lit_xff: u8 = 0xFF;
const k_flash_ops_lit_64: usize = 64;

var s_cb_invocations: u32 = 0;
var s_cb_last_src: c.ra8_flash_irq_src_t = 0;
var s_cb_last_addr: u32 = 0;
var s_cb_last_status: u32 = 0;
var s_cb_last_ctx: ?*anyopaque = null;

fn internalTestCallback(ev: [*c]const c.ra8_flash_isr_event_t) callconv(.c) void {
    s_cb_invocations += 1;
    s_cb_last_src = ev.*.src;
    s_cb_last_addr = ev.*.fault_addr;
    s_cb_last_status = ev.*.status_word;
    s_cb_last_ctx = ev.*.user_ctx;
}

test "flash set_irq_enable" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_set_irq_enable(99, true));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_irq_enable(c.k_ra8_flash_irq_code_ecc_ted, true));
    try std.testing.expectEqual(
        @as(u8, @intCast(soc.flash.k_ra8_mrcraeint_mask_intenbtc)),
        soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcraeint)).*,
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_irq_enable(c.k_ra8_flash_irq_code_ecc_dec, true));
    try std.testing.expectEqual(
        @as(u8, @intCast(soc.flash.k_ra8_mrcraeint_mask_intenbtc | soc.flash.k_ra8_mrcraeint_mask_intenbdc)),
        soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcraeint)).*,
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_irq_enable(c.k_ra8_flash_irq_code_ecc_ted, false));
    try std.testing.expectEqual(
        @as(u8, @intCast(soc.flash.k_ra8_mrcraeint_mask_intenbdc)),
        soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcraeint)).*,
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_irq_enable(c.k_ra8_flash_irq_extra_ecc_dec, true));
    try std.testing.expectEqual(
        @as(u8, @intCast(soc.flash.k_ra8_mrcraeint_mask_intenbdc)),
        soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mreraint)).*,
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_irq_enable(c.k_ra8_flash_irq_extra_ecc_ted, true));
    try std.testing.expectEqual(
        @as(u8, @intCast(soc.flash.k_ra8_mrcraeint_mask_intenbdc | soc.flash.k_ra8_mrcraeint_mask_intenbtc)),
        soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mreraint)).*,
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_irq_enable(c.k_ra8_flash_irq_program_err, true));
    try std.testing.expectEqual(
        @as(u8, @intCast(soc.flash.k_ra8_mrcpaeint_mask_mrcaeie)),
        soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcpaeint)).*,
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_irq_enable(c.k_ra8_flash_irq_extra_err, true));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_irq_enable(c.k_ra8_flash_irq_extra_cmdlk, true));
    try std.testing.expectEqual(
        @as(u8, @intCast(soc.flash.k_ra8_mpaeint_mask_mreaeie | soc.flash.k_ra8_mpaeint_mask_cmdlkie)),
        soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mpaeint)).*,
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_irq_enable(c.k_ra8_flash_irq_extra_err, false));
    try std.testing.expectEqual(
        @as(u8, @intCast(soc.flash.k_ra8_mpaeint_mask_cmdlkie)),
        soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mpaeint)).*,
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_irq_enable(c.k_ra8_flash_irq_extra_ready, true));
    try std.testing.expectEqual(
        @as(u8, @intCast(soc.flash.k_ra8_mrdyie_mask_mrdyie)),
        soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrdyie)).*,
    );

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_irq_enable(c.k_ra8_flash_irq_program_err, false));
    try std.testing.expectEqual(@as(u8, 0), soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcpaeint)).*);
}

test "flash dispatch_isr" {
    c.ra8_fake_mmap_reset();
    s_cb_invocations = 0;

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcraes)).* = @intCast(soc.flash.k_ra8_mrcraes_mask_any);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_callback_set(null, null));
    _ = c.ra8_flash_dispatch_isr();
    try std.testing.expectEqual(@as(u32, 0), s_cb_invocations);
    try std.testing.expectEqual(@as(u8, 0), soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcraes)).*);

    const sentinel: *anyopaque = @ptrFromInt(0xDEADBEEF);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_callback_set(internalTestCallback, sentinel));
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcraes)).* = @intCast(soc.flash.k_ra8_mrcraes_mask_tederrc);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mrcrtea)).* = k_flash_ops_stamp_mrcrtea;
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(soc.flash.k_ra8_mrcps_mask_prgerrc);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mrcpea)).* = k_flash_ops_stamp_mrcpea;
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);

    const n = c.ra8_flash_dispatch_isr();
    try std.testing.expectEqual(@as(u32, 3), n);
    try std.testing.expectEqual(@as(u32, 3), s_cb_invocations);
    try std.testing.expectEqual(c.k_ra8_flash_irq_extra_ready, s_cb_last_src);
    try std.testing.expectEqual(@as(usize, 0xDEADBEEF), @intFromPtr(s_cb_last_ctx));
    try std.testing.expectEqual(@as(u8, 0), soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcraes)).*);
    try std.testing.expectEqual(
        @as(u8, 0),
        soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* & @as(u8, @intCast(soc.flash.k_ra8_mrcps_mask_errors)),
    );
}

test "flash callback_set idempotent" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_callback_set(internalTestCallback, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_callback_set(null, null));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_flash_dispatch_isr());
}

test "flash open/close aliases" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_open(null));
    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_open(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_close());
}

test "flash set_window paths" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_window(0, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_set_window(0x100, 0x100));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_set_window(0x200, 0x100));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_set_window(soc.flash.k_ra8_flash_code_start, soc.flash.k_ra8_flash_code_start + 0x100),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_window(0, 0));
}

test "flash erase validation" {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_flash_deinit();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_flash_erase(c.k_test_addr_in_mram, 1));
    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_erase(c.k_test_addr_in_mram, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_erase(c.k_test_addr_misaligned, 1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_erase(c.k_test_addr_below_mram, 1));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_erase(soc.flash.k_ra8_flash_code_start + soc.flash.k_ra8_flash_code_size, 1),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_set_window(soc.flash.k_ra8_flash_code_start, soc.flash.k_ra8_flash_code_start + 0x40),
    );
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_flash_erase(soc.flash.k_ra8_flash_code_start + 0x40, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_window(0, 0));
}

test "flash write validation" {
    c.ra8_fake_mmap_reset();
    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));
    const buf: [64]u8 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_write(c.k_test_addr_in_mram, null, 32));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_write(c.k_test_addr_in_mram, &buf, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_write(c.k_test_addr_in_mram, &buf, 33));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_write(c.k_test_addr_misaligned, &buf, 32));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_write(soc.flash.k_ra8_flash_code_start + soc.flash.k_ra8_flash_code_size, &buf, 32),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_set_window(soc.flash.k_ra8_flash_code_start, soc.flash.k_ra8_flash_code_start + 0x20),
    );
    try std.testing.expectEqual(c.k_ra8_err_out_of_range, c.ra8_flash_write(soc.flash.k_ra8_flash_code_start + 0x40, &buf, 32));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_window(0, 0));
}

test "flash blank_check paths" {
    c.ra8_fake_mmap_reset();
    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    var blank: bool = false;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_blank_check(soc.flash.k_ra8_flash_code_start, 1, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_blank_check(soc.flash.k_ra8_flash_code_start, 0, &blank));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_blank_check(0x10000000, 4, &blank));

    const ofs_ptr: [*]volatile u8 = @ptrFromInt(c.k_test_addr_extra_in);
    for (0..16) |i| {
        ofs_ptr[i] = k_flash_ops_lit_xff;
    }
    blank = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_blank_check(c.k_test_addr_extra_in, 16, &blank));
    try std.testing.expect(blank);

    ofs_ptr[8] = 0x00;
    blank = true;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_blank_check(c.k_test_addr_extra_in, 16, &blank));
    try std.testing.expect(!blank);
}

test "flash status decoder" {
    c.ra8_fake_mmap_reset();
    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_flash_status(null));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(
        soc.flash.k_ra8_mrcps_mask_prgbsyc | soc.flash.k_ra8_mrcps_mask_prgerrc | soc.flash.k_ra8_mrcps_mask_eccerrc,
    );
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mastat)).* = @intCast(soc.flash.k_ra8_mastat_mask_cmdlk);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(
        soc.flash.k_ra8_mstatr_mask_oterr | soc.flash.k_ra8_mstatr_mask_ilgcomerr,
    );
    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcbprot0)).* = @intCast(soc.flash.k_ra8_mrcbprot0_key_lock);
    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcbprot1)).* = @intCast(soc.flash.k_ra8_mrcbprot1_key_unlock);

    var s = std.mem.zeroes(c.ra8_flash_status_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_status(&s));
    try std.testing.expect(s.programming_busy);
    try std.testing.expect(s.erase_busy);
    try std.testing.expect(s.illegal_command);
    try std.testing.expect(s.voltage_error);
    try std.testing.expect(s.sector_protected);
    try std.testing.expect(s.program_error);
    try std.testing.expect(s.ecc_error);
}

test "flash status clean" {
    c.ra8_fake_mmap_reset();
    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcbprot0)).* = @intCast(soc.flash.k_ra8_mrcbprot0_key_unlock);
    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcbprot1)).* = @intCast(soc.flash.k_ra8_mrcbprot1_key_unlock);

    var s = std.mem.zeroes(c.ra8_flash_status_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_status(&s));
    try std.testing.expect(!s.programming_busy);
    try std.testing.expect(!s.illegal_command);
    try std.testing.expect(!s.voltage_error);
    try std.testing.expect(!s.sector_protected);
}

test "flash suspend/resume round-trip via MENTRYR.PCKA" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_suspend());
    const after_suspend = soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mentryr)).*;
    try std.testing.expect((after_suspend & @as(u16, @intCast(soc.flash.k_ra8_mentryr_mask_pcka))) != 0);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_resume());
    const after_resume = soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mentryr)).*;
    try std.testing.expectEqual(@as(u16, 0), after_resume & @as(u16, @intCast(soc.flash.k_ra8_mentryr_mask_pcka)));
}

test "flash lock_set programs MRCBPROT0 for NS addresses" {
    c.ra8_fake_mmap_reset();

    const ns_addr: usize = soc.flash.k_ra8_flash_code_start + 0x100;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_lock_set(ns_addr, @intCast(soc.flash.k_ra8_mrcbprot0_key_lock)),
    );
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.flash.k_ra8_mrcbprot0_key_lock)),
        soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcbprot0)).*,
    );
}

test "flash lock_set programs MRCBPROT1 for S addresses" {
    c.ra8_fake_mmap_reset();

    const s_addr: usize = soc.flash.k_ra8_flash_code_start + 0x80000;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_lock_set(s_addr, @intCast(soc.flash.k_ra8_mrcbprot1_key_lock)),
    );
    try std.testing.expectEqual(
        @as(u16, @intCast(soc.flash.k_ra8_mrcbprot1_key_lock)),
        soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcbprot1)).*,
    );
}

test "flash lock_set rejects bad address / bad key" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_lock_set(0x01FFFFFC, @intCast(soc.flash.k_ra8_mrcbprot0_key_lock)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_lock_set(0x02100000, @intCast(soc.flash.k_ra8_mrcbprot0_key_lock)),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_lock_set(soc.flash.k_ra8_flash_code_start, 0x1234),
    );
}

test "flash block_protect_set MC/DC: permanent && !lock" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_block_protect_set(c.k_ra8_flash_world_ns, false, false));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_block_protect_set(c.k_ra8_flash_world_ns, true, true));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_block_protect_set(c.k_ra8_flash_world_ns, false, true),
    );
}

test "flash set_window MC/DC: low==0 && high==0" {
    c.ra8_fake_mmap_reset();
    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_window(1, 2));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_window(0, 1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_set_window(0, 0));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_deinit());
}

test "flash write MC/DC: len==0 || (len % page) != 0" {
    c.ra8_fake_mmap_reset();
    const cfg = c.make_cfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    const buf: [k_flash_ops_lit_64]u8 = @splat(0);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_write(soc.flash.k_ra8_flash_code_start, &buf, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_write(soc.flash.k_ra8_flash_code_start, &buf, 33));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_write(0xDEADBEEF, &buf, 32));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_deinit());
}

test "flash blank_check MC/DC: !in_code && !in_extra && !in_ofs" {
    c.ra8_fake_mmap_reset();
    var blank: bool = false;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_blank_check(soc.flash.k_ra8_flash_code_start, 4, &blank));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_blank_check(0x05000000, 4, &blank));
}

test "flash blank_check MC/DC: in_code window AND (both bounds)" {
    c.ra8_fake_mmap_reset();
    var blank: bool = false;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_blank_check(soc.flash.k_ra8_flash_code_start, 4, &blank));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_blank_check(0x01000000, 4, &blank));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_blank_check(soc.flash.k_ra8_flash_code_start, @intCast(soc.flash.k_ra8_flash_code_size + 1), &blank),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_blank_check(soc.flash.k_ra8_flash_code_start, @intCast(soc.flash.k_ra8_flash_code_size), &blank),
    );
}

test "flash status MC/DC: OR pairs in busy/illegal/protected" {
    c.ra8_fake_mmap_reset();
    var s = std.mem.zeroes(c.ra8_flash_status_t);

    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcbprot0)).* = 0x0001;
    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcbprot1)).* = 0x0001;

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(soc.flash.k_ra8_mrcps_mask_prgbsyc);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mentryr)).* = 0;
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mastat)).* = 0;
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_status(&s));
    try std.testing.expect(s.programming_busy);
    try std.testing.expect(!s.illegal_command);
    try std.testing.expect(!s.sector_protected);

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = 0;
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mentryr)).* = @intCast(soc.flash.k_ra8_mentryr_mask_pe_mode);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_status(&s));
    try std.testing.expect(s.programming_busy);

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mentryr)).* = 0;
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mastat)).* = @intCast(soc.flash.k_ra8_mastat_mask_cmdlk);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_status(&s));
    try std.testing.expect(s.illegal_command);

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mastat)).* = 0;
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_ilgcomerr);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_status(&s));
    try std.testing.expect(s.illegal_command);

    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcbprot0)).* = 0x0000;
    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcbprot1)).* = 0x0001;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_status(&s));
    try std.testing.expect(s.sector_protected);

    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcbprot0)).* = 0x0001;
    soc.flash.ra8_mram_reg16(@intCast(soc.flash.k_ra8_mram_off_mrcbprot1)).* = 0x0000;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_status(&s));
    try std.testing.expect(s.sector_protected);
}
