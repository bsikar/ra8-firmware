// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_flash_irq_cov.c`.

const std = @import("std");
const c = @import("misc_part2_flash_img_compat");
const soc = @import("soc_ra8");

const k_flash_core_clock_mhz: u16 = 200;
const k_flash_periph_clock_mhz: u8 = 100;
const k_flash_erased_byte: u8 = 0xFF;
const k_test_below_code_aligned: usize = 0x01FFE000;

var s_cov_cb_count: u32 = 0;
var s_cov_cb_last: c.ra8_flash_irq_src_t = 0;

fn internalCovCallback(ev: [*c]const c.ra8_flash_isr_event_t) callconv(.c) void {
    s_cov_cb_count += 1;
    s_cov_cb_last = ev.*.src;
}

fn internalHostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

fn internalCfgMake() c.ra8_flash_cfg_t {
    return .{
        .mrcfreq_mhz = k_flash_core_clock_mhz,
        .mrefreq_mhz = k_flash_periph_clock_mhz,
        .prefetch_en = true,
        .ecc_encoder_enable = true,
        .ecc_decoder_enable = true,
    };
}

test "flash dispatch: MASTAT.MREAE fires extra_err callback" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.ra8_fake_mmap_reset();
    s_cov_cb_count = 0;
    s_cov_cb_last = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_callback_set(internalCovCallback, null));
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mastat)).* = @intCast(soc.flash.k_ra8_mastat_mask_mreae);
    const n = c.ra8_flash_dispatch_isr();
    try std.testing.expectEqual(@as(u32, 1), n);
    try std.testing.expectEqual(@as(u32, 1), s_cov_cb_count);
    try std.testing.expectEqual(c.k_ra8_flash_irq_extra_err, s_cov_cb_last);
}

test "flash dispatch: MASTAT.CMDLK fires extra_cmdlk callback" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.ra8_fake_mmap_reset();
    s_cov_cb_count = 0;
    s_cov_cb_last = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_callback_set(internalCovCallback, null));
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mastat)).* = @intCast(soc.flash.k_ra8_mastat_mask_cmdlk);
    const n = c.ra8_flash_dispatch_isr();
    try std.testing.expectEqual(@as(u32, 1), n);
    try std.testing.expectEqual(@as(u32, 1), s_cov_cb_count);
    try std.testing.expectEqual(c.k_ra8_flash_irq_extra_cmdlk, s_cov_cb_last);
}

test "flash erase: aligned addr below code-MRAM rejected (line 418)" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.ra8_fake_mmap_reset();
    _ = c.ra8_flash_deinit();
    const cfg = internalCfgMake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_flash_erase(k_test_below_code_aligned, 1));
}

test "flash erase: happy path covers loop and success return" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.ra8_fake_mmap_reset();
    _ = c.ra8_flash_deinit();
    const cfg = internalCfgMake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(soc.flash.k_ra8_mrcps_mask_abufemp);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_erase(@intCast(soc.flash.k_ra8_flash_code_start), 1));
}

test "flash erase: loop propagates erase_block hw error (line 446)" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.ra8_fake_mmap_reset();
    _ = c.ra8_flash_deinit();
    const cfg = internalCfgMake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(
        soc.flash.k_ra8_mrcps_mask_abufemp | soc.flash.k_ra8_mrcps_mask_prgerrc,
    );
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_flash_erase(@intCast(soc.flash.k_ra8_flash_code_start), 1));
}

test "flash write: happy path covers loop and success return" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.ra8_fake_mmap_reset();
    _ = c.ra8_flash_deinit();
    const cfg = internalCfgMake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(soc.flash.k_ra8_mrcps_mask_abufemp);
    const buf: [soc.flash.k_ra8_mram_write_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_write(@intCast(soc.flash.k_ra8_flash_code_start), &buf, soc.flash.k_ra8_mram_write_size_bytes),
    );
}

test "flash write: loop propagates write_block hw error (line 473)" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.ra8_fake_mmap_reset();
    _ = c.ra8_flash_deinit();
    const cfg = internalCfgMake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(
        soc.flash.k_ra8_mrcps_mask_abufemp | soc.flash.k_ra8_mrcps_mask_prgerrc,
    );
    const buf: [soc.flash.k_ra8_mram_write_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_error,
        c.ra8_flash_write(@intCast(soc.flash.k_ra8_flash_code_start), &buf, soc.flash.k_ra8_mram_write_size_bytes),
    );
}

test "flash write_block: busy wait timeout propagates" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.ra8_fake_mmap_reset();
    _ = c.ra8_flash_deinit();
    const cfg = internalCfgMake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = @intCast(soc.flash.k_ra8_mrcps_mask_prgbsyc);
    const buf: [soc.flash.k_ra8_mram_write_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_flash_write_block(
            @intCast(soc.flash.k_ra8_flash_code_start),
            &buf,
            soc.flash.k_ra8_mram_write_size_bytes,
            c.k_ra8_flash_world_s,
        ),
    );
}

test "flash write_block: commit wait timeout propagates" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.ra8_fake_mmap_reset();
    _ = c.ra8_flash_deinit();
    const cfg = internalCfgMake();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mrcps)).* = 0;
    const buf: [soc.flash.k_ra8_mram_write_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_flash_write_block(
            @intCast(soc.flash.k_ra8_flash_code_start),
            &buf,
            soc.flash.k_ra8_mram_write_size_bytes,
            c.k_ra8_flash_world_s,
        ),
    );
}

test "flash blank_check: in_extra RHS evaluated for extra-MRAM addr" {
    c.ra8_log_set_byte_sink(internalHostLogSink, null);
    defer c.ra8_log_set_byte_sink(null, null);

    c.ra8_fake_mmap_reset();

    const p: [*]volatile u8 = @ptrFromInt(@as(usize, soc.flash.k_ra8_flash_extra_start));
    for (0..16) |i| {
        p[i] = k_flash_erased_byte;
    }

    var blank: bool = false;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_flash_blank_check(@intCast(soc.flash.k_ra8_flash_extra_start), 16, &blank),
    );
    try std.testing.expect(blank);
}
