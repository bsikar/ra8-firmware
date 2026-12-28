// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_flash_config_cov`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const fl = @import("flash_test_helpers.zig");
const soc = @import("ra8_regs");

const flash_poison_out: u32 = 0xFFFFFFFF;
const arc_page_arccs: usize = 0x02E17000;
const arc_page_data: usize = 0x02F27000;
const arc_page_size: usize = 0x1000;

const seed_sec_w0: u32 = 0x00000007;
const seed_sec_w1: u32 = 0x80000000;
const seed_sec_count: u32 = 4;
const seed_nsec0_w0: u32 = 0x00000003;
const seed_nsec0_pop: u32 = 2;
const seed_nsec1_w0: u32 = 0x00000001;
const seed_nsec1_pop: u32 = 1;
const seed_nsec2_w0: u32 = 0x0000000F;
const seed_nsec2_pop: u32 = 4;
const seed_nsec3_w0: u32 = 0x0000007F;
const seed_nsec3_pop: u32 = 7;
const arc_single_gap: u32 = 16;

var arc_pages_installed: bool = false;

fn ensureArcPagesInstalled() !void {
    if (arc_pages_installed) return;
    const prot: std.posix.PROT = .{
        .READ = true,
        .WRITE = true,
    };
    const flags: std.posix.MAP = .{
        .TYPE = .PRIVATE,
        .ANONYMOUS = true,
        .FIXED = true,
    };
    _ = try std.posix.mmap(@ptrFromInt(arc_page_arccs), arc_page_size, prot, flags, -1, 0);
    _ = try std.posix.mmap(@ptrFromInt(arc_page_data), arc_page_size, prot, flags, -1, 0);
    arc_pages_installed = true;
}

fn arcPagesReset() void {
    const arccs_bytes: *[arc_page_size]u8 = @ptrFromInt(arc_page_arccs);
    const data_bytes: *[arc_page_size]u8 = @ptrFromInt(arc_page_data);
    @memset(arccs_bytes, 0);
    @memset(data_bytes, 0);
}

fn arcSeedArccs(v: u16) void {
    const p: *volatile u16 = @ptrFromInt(@as(usize, soc.flash.ra8_flash_ofs_arccs_addr));
    p.* = v;
}

fn arcSeedSecWord(idx: usize, v: u32) void {
    const p: [*]volatile u32 = @ptrFromInt(@as(usize, soc.flash.ra8_flash_ofs_arc_sec_addr));
    p[idx] = v;
}

fn arcSeedNsecWord(idx: usize, v: u32) void {
    const p: [*]volatile u32 = @ptrFromInt(@as(usize, soc.flash.ra8_flash_ofs_arc_nsec_addr));
    p[idx] = v;
}

fn makeCfg() fl.Ra8FlashCfg {
    return .{
        .mrcfreq_mhz = 200,
        .mrefreq_mhz = 100,
        .prefetch_en = true,
        .ecc_encoder_enable = true,
        .ecc_decoder_enable = true,
    };
}

fn freshInit() !void {
    try ensureArcPagesInstalled();
    mocks.ra8_fake_mmap_reset();
    arcPagesReset();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_init(&cfg));
}

test "flash arc_read SEC counts bits" {
    try freshInit();

    arcSeedSecWord(0, seed_sec_w0);
    arcSeedSecWord(1, seed_sec_w1);

    var count: u32 = flash_poison_out;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_arc_read(fl.ra8_flash_arc_sec, &count));
    try std.testing.expectEqual(seed_sec_count, count);
}

test "flash arc_read NSEC all slots (single)" {
    try freshInit();

    arcSeedArccs(@intCast(soc.flash.ra8_arc_arcns_single));
    arcSeedNsecWord(0 * arc_single_gap, seed_nsec0_w0);
    arcSeedNsecWord(1 * arc_single_gap, seed_nsec1_w0);
    arcSeedNsecWord(2 * arc_single_gap, seed_nsec2_w0);
    arcSeedNsecWord(3 * arc_single_gap, seed_nsec3_w0);

    var c0: u32 = 0;
    var c1: u32 = 0;
    var c2: u32 = 0;
    var c3: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_arc_read(fl.ra8_flash_arc_nsec_0, &c0));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_arc_read(fl.ra8_flash_arc_nsec_1, &c1));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_arc_read(fl.ra8_flash_arc_nsec_2, &c2));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_arc_read(fl.ra8_flash_arc_nsec_3, &c3));
    try std.testing.expectEqual(seed_nsec0_pop, c0);
    try std.testing.expectEqual(seed_nsec1_pop, c1);
    try std.testing.expectEqual(seed_nsec2_pop, c2);
    try std.testing.expectEqual(seed_nsec3_pop, c3);
}

test "flash arc_read NSEC multiple mode" {
    try freshInit();

    arcSeedArccs(0);
    arcSeedNsecWord(2, seed_nsec1_w0);

    var c1: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_arc_read(fl.ra8_flash_arc_nsec_1, &c1));
    try std.testing.expectEqual(seed_nsec1_pop, c1);
}

test "flash arc_increment SEC ok" {
    try freshInit();

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.ra8_mram_off_mstatr)).* = @intCast(soc.flash.ra8_mstatr_mask_mrdy);
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.ra8_mram_off_mastat)).* = 0;

    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_arc_increment(fl.ra8_flash_arc_sec));
}

test "flash arc_increment SEC cmdlk" {
    try freshInit();

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.ra8_mram_off_mstatr)).* = @intCast(soc.flash.ra8_mstatr_mask_mrdy);
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.ra8_mram_off_mastat)).* = @intCast(soc.flash.ra8_mastat_mask_cmdlk);

    try std.testing.expectEqual(err.hw_error, hal.abi.ra8_flash_arc_increment(fl.ra8_flash_arc_sec));
}

test "flash arc_increment NSEC single max" {
    try freshInit();

    arcSeedArccs(@intCast(soc.flash.ra8_arc_arcns_single));
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.ra8_mram_off_mstatr)).* = @intCast(soc.flash.ra8_mstatr_mask_mrdy);
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.ra8_mram_off_mastat)).* = 0;

    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_arc_increment(fl.ra8_flash_arc_nsec_0));
}

test "flash arc_increment NSEC multiple max" {
    try freshInit();

    arcSeedArccs(0);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.ra8_mram_off_mstatr)).* = @intCast(soc.flash.ra8_mstatr_mask_mrdy);
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.ra8_mram_off_mastat)).* = 0;

    try std.testing.expectEqual(err.ok, hal.abi.ra8_flash_arc_increment(fl.ra8_flash_arc_nsec_1));
}

test "flash set_startup_area permanent hw error" {
    try ensureArcPagesInstalled();
    mocks.ra8_fake_mmap_reset();
    arcPagesReset();

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.ra8_mram_off_mstatr)).* = @intCast(
        soc.flash.ra8_mstatr_mask_mrdy | soc.flash.ra8_mstatr_mask_any_err,
    );

    try std.testing.expectEqual(
        err.hw_error,
        hal.abi.ra8_flash_set_startup_area(fl.ra8_flash_startup_default, false),
    );
}

test "flash extra_mram_write end past extra" {
    try ensureArcPagesInstalled();
    mocks.ra8_fake_mmap_reset();

    const buf: [soc.flash.ra8_mram_write_size_bytes]u8 = @splat(0);
    const near_end: u32 = @intCast(soc.flash.ra8_flash_extra_start + soc.flash.ra8_flash_extra_size - 16);
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.abi.ra8_flash_extra_mram_write(near_end, &buf, @intCast(soc.flash.ra8_mram_write_size_bytes)),
    );
}
