// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_flash_irq_cov`.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const fl = @import("flash_test_helpers.zig");
const soc = @import("ra8_regs");

const flash_core_clock_mhz: u16 = 200;
const flash_periph_clock_mhz: u8 = 100;
const flash_erased_byte: u8 = 0xFF;
const test_below_code_aligned: usize = 0x01FFE000;

var cov_cb_count: u32 = 0;
var cov_cb_last: fl.Ra8FlashIrqSrc = 0;

fn covCallback(ev: ?*const fl.Ra8FlashIsrEvent) callconv(.c) void {
    cov_cb_count += 1;
    cov_cb_last = ev.?.*.src;
}

fn hostLogSink(context: ?*anyopaque, byte: u8) callconv(.c) void {
    _ = context;
    _ = byte;
}

fn cfgMake() fl.Ra8FlashCfg {
    return .{
        .mrcfreq_mhz = flash_core_clock_mhz,
        .mrefreq_mhz = flash_periph_clock_mhz,
        .prefetch_en = true,
        .ecc_encoder_enable = true,
        .ecc_decoder_enable = true,
    };
}

test "flash dispatch: MASTAT.MREAE fires extra_err callback" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    mocks.ra8_fake_mmap_reset();
    cov_cb_count = 0;
    cov_cb_last = 0;

    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_callback_set(covCallback, null));
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.ra8_mram_off_mastat)).* = @intCast(soc.flash.ra8_mastat_mask_mreae);
    const n = hal.abi.ra8_flash_dispatch_isr();
    try std.testing.expectEqual(@as(u32, 1), n);
    try std.testing.expectEqual(@as(u32, 1), cov_cb_count);
    try std.testing.expectEqual(fl.ra8_flash_irq_extra_err, cov_cb_last);
}

test "flash dispatch: MASTAT.CMDLK fires extra_cmdlk callback" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    mocks.ra8_fake_mmap_reset();
    cov_cb_count = 0;
    cov_cb_last = 0;

    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_callback_set(covCallback, null));
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.ra8_mram_off_mastat)).* = @intCast(soc.flash.ra8_mastat_mask_cmdlk);
    const n = hal.abi.ra8_flash_dispatch_isr();
    try std.testing.expectEqual(@as(u32, 1), n);
    try std.testing.expectEqual(@as(u32, 1), cov_cb_count);
    try std.testing.expectEqual(fl.ra8_flash_irq_extra_cmdlk, cov_cb_last);
}

test "flash erase: aligned addr below code-MRAM rejected (line 418)" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_flash_deinit();
    const cfg = cfgMake();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_init(&cfg));

    try std.testing.expectEqual(err.invalid_arg, hal.abi.ra8_flash_erase(test_below_code_aligned, 1));
}

test "flash erase: happy path covers loop and success return" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_flash_deinit();
    const cfg = cfgMake();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.ra8_mram_off_mrcps)).* = @intCast(soc.flash.ra8_mrcps_mask_abufemp);
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_erase(@intCast(soc.flash.ra8_flash_code_start), 1));
}

test "flash erase: loop propagates erase_block hw error (line 446)" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_flash_deinit();
    const cfg = cfgMake();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.ra8_mram_off_mrcps)).* = @intCast(
        soc.flash.ra8_mrcps_mask_abufemp | soc.flash.ra8_mrcps_mask_prgerrc,
    );
    try std.testing.expectEqual(err.hw_error, hal.abi.ra8_flash_erase(@intCast(soc.flash.ra8_flash_code_start), 1));
}

test "flash write: happy path covers loop and success return" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_flash_deinit();
    const cfg = cfgMake();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.ra8_mram_off_mrcps)).* = @intCast(soc.flash.ra8_mrcps_mask_abufemp);
    const buf: [soc.flash.ra8_mram_write_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_flash_write(@intCast(soc.flash.ra8_flash_code_start), &buf, soc.flash.ra8_mram_write_size_bytes),
    );
}

test "flash write: loop propagates write_block hw error (line 473)" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_flash_deinit();
    const cfg = cfgMake();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.ra8_mram_off_mrcps)).* = @intCast(
        soc.flash.ra8_mrcps_mask_abufemp | soc.flash.ra8_mrcps_mask_prgerrc,
    );
    const buf: [soc.flash.ra8_mram_write_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        err.hw_error,
        hal.abi.ra8_flash_write(@intCast(soc.flash.ra8_flash_code_start), &buf, soc.flash.ra8_mram_write_size_bytes),
    );
}

test "flash write_block: busy wait timeout propagates" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_flash_deinit();
    const cfg = cfgMake();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.ra8_mram_off_mrcps)).* = @intCast(soc.flash.ra8_mrcps_mask_prgbsyc);
    const buf: [soc.flash.ra8_mram_write_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        err.hw_timeout,
        hal.abi.ra8_flash_write_block(
            @intCast(soc.flash.ra8_flash_code_start),
            &buf,
            soc.flash.ra8_mram_write_size_bytes,
            fl.ra8_flash_world_s,
        ),
    );
}

test "flash write_block: commit wait timeout propagates" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_flash_deinit();
    const cfg = cfgMake();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_init(&cfg));

    soc.flash.ra8_mram_reg8(@intCast(soc.flash.ra8_mram_off_mrcps)).* = 0;
    const buf: [soc.flash.ra8_mram_write_size_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        err.hw_timeout,
        hal.abi.ra8_flash_write_block(
            @intCast(soc.flash.ra8_flash_code_start),
            &buf,
            soc.flash.ra8_mram_write_size_bytes,
            fl.ra8_flash_world_s,
        ),
    );
}

test "flash blank_check: in_extra RHS evaluated for extra-MRAM addr" {
    fw_core.log.setByteSink(hostLogSink, null);
    defer fw_core.log.setByteSink(null, null);

    mocks.ra8_fake_mmap_reset();

    const p: [*]volatile u8 = @ptrFromInt(@as(usize, soc.flash.ra8_flash_extra_start));
    for (0..16) |i| {
        p[i] = flash_erased_byte;
    }

    var blank: bool = false;
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_flash_blank_check(@intCast(soc.flash.ra8_flash_extra_start), 16, &blank),
    );
    try std.testing.expect(blank);
}
