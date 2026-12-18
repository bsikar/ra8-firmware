// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_flash_config_cov.c`.

const std = @import("std");
const c = @import("misc_part2_flash_img_compat");
const soc = @import("soc_ra8");

const k_flash_poison_out: u32 = 0xFFFFFFFF;
const k_arc_page_arccs: usize = 0x02E17000;
const k_arc_page_data: usize = 0x02F27000;
const k_arc_page_size: usize = 0x1000;

const k_seed_sec_w0: u32 = 0x00000007;
const k_seed_sec_w1: u32 = 0x80000000;
const k_seed_sec_count: u32 = 4;
const k_seed_nsec0_w0: u32 = 0x00000003;
const k_seed_nsec0_pop: u32 = 2;
const k_seed_nsec1_w0: u32 = 0x00000001;
const k_seed_nsec1_pop: u32 = 1;
const k_seed_nsec2_w0: u32 = 0x0000000F;
const k_seed_nsec2_pop: u32 = 4;
const k_seed_nsec3_w0: u32 = 0x0000007F;
const k_seed_nsec3_pop: u32 = 7;
const k_arc_single_gap: u32 = 16;

var s_arc_pages_installed: bool = false;

fn internalEnsureArcPagesInstalled() !void {
    if (s_arc_pages_installed) return;
    const prot: std.c.PROT = .{
        .READ = true,
        .WRITE = true,
    };
    const flags: std.c.MAP = .{
        .TYPE = .PRIVATE,
        .ANONYMOUS = true,
        .FIXED = true,
    };
    const a = std.c.mmap(@ptrFromInt(k_arc_page_arccs), k_arc_page_size, prot, flags, -1, 0);
    const b = std.c.mmap(@ptrFromInt(k_arc_page_data), k_arc_page_size, prot, flags, -1, 0);
    try std.testing.expect(a != std.c.MAP_FAILED);
    try std.testing.expect(b != std.c.MAP_FAILED);
    s_arc_pages_installed = true;
}

fn internalArcPagesReset() void {
    const arccs_bytes: *[k_arc_page_size]u8 = @ptrFromInt(k_arc_page_arccs);
    const data_bytes: *[k_arc_page_size]u8 = @ptrFromInt(k_arc_page_data);
    @memset(arccs_bytes, 0);
    @memset(data_bytes, 0);
}

fn internalArcSeedArccs(v: u16) void {
    const p: *volatile u16 = @ptrFromInt(@as(usize, soc.flash.k_ra8_flash_ofs_arccs_addr));
    p.* = v;
}

fn internalArcSeedSecWord(idx: usize, v: u32) void {
    const p: [*]volatile u32 = @ptrFromInt(@as(usize, soc.flash.k_ra8_flash_ofs_arc_sec_addr));
    p[idx] = v;
}

fn internalArcSeedNsecWord(idx: usize, v: u32) void {
    const p: [*]volatile u32 = @ptrFromInt(@as(usize, soc.flash.k_ra8_flash_ofs_arc_nsec_addr));
    p[idx] = v;
}

fn internalMakeCfg() c.ra8_flash_cfg_t {
    return .{
        .mrcfreq_mhz = 200,
        .mrefreq_mhz = 100,
        .prefetch_en = true,
        .ecc_encoder_enable = true,
        .ecc_decoder_enable = true,
    };
}

fn internalFreshInit() !void {
    try internalEnsureArcPagesInstalled();
    c.ra8_fake_mmap_reset();
    internalArcPagesReset();
    const cfg = internalMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_init(&cfg));
}

test "flash arc_read SEC counts bits" {
    try internalFreshInit();

    internalArcSeedSecWord(0, k_seed_sec_w0);
    internalArcSeedSecWord(1, k_seed_sec_w1);

    var count: u32 = k_flash_poison_out;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_arc_read(c.k_ra8_flash_arc_sec, &count));
    try std.testing.expectEqual(k_seed_sec_count, count);
}

test "flash arc_read NSEC all slots (single)" {
    try internalFreshInit();

    internalArcSeedArccs(@intCast(soc.flash.k_ra8_arc_arcns_single));
    internalArcSeedNsecWord(0 * k_arc_single_gap, k_seed_nsec0_w0);
    internalArcSeedNsecWord(1 * k_arc_single_gap, k_seed_nsec1_w0);
    internalArcSeedNsecWord(2 * k_arc_single_gap, k_seed_nsec2_w0);
    internalArcSeedNsecWord(3 * k_arc_single_gap, k_seed_nsec3_w0);

    var c0: u32 = 0;
    var c1: u32 = 0;
    var c2: u32 = 0;
    var c3: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_arc_read(c.k_ra8_flash_arc_nsec_0, &c0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_arc_read(c.k_ra8_flash_arc_nsec_1, &c1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_arc_read(c.k_ra8_flash_arc_nsec_2, &c2));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_arc_read(c.k_ra8_flash_arc_nsec_3, &c3));
    try std.testing.expectEqual(k_seed_nsec0_pop, c0);
    try std.testing.expectEqual(k_seed_nsec1_pop, c1);
    try std.testing.expectEqual(k_seed_nsec2_pop, c2);
    try std.testing.expectEqual(k_seed_nsec3_pop, c3);
}

test "flash arc_read NSEC multiple mode" {
    try internalFreshInit();

    internalArcSeedArccs(0);
    internalArcSeedNsecWord(2, k_seed_nsec1_w0);

    var c1: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_arc_read(c.k_ra8_flash_arc_nsec_1, &c1));
    try std.testing.expectEqual(k_seed_nsec1_pop, c1);
}

test "flash arc_increment SEC ok" {
    try internalFreshInit();

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mastat)).* = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_arc_increment(c.k_ra8_flash_arc_sec));
}

test "flash arc_increment SEC cmdlk" {
    try internalFreshInit();

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mastat)).* = @intCast(soc.flash.k_ra8_mastat_mask_cmdlk);

    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.ra8_flash_arc_increment(c.k_ra8_flash_arc_sec));
}

test "flash arc_increment NSEC single max" {
    try internalFreshInit();

    internalArcSeedArccs(@intCast(soc.flash.k_ra8_arc_arcns_single));
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mastat)).* = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_arc_increment(c.k_ra8_flash_arc_nsec_0));
}

test "flash arc_increment NSEC multiple max" {
    try internalFreshInit();

    internalArcSeedArccs(0);
    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(soc.flash.k_ra8_mstatr_mask_mrdy);
    soc.flash.ra8_mram_reg8(@intCast(soc.flash.k_ra8_mram_off_mastat)).* = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_flash_arc_increment(c.k_ra8_flash_arc_nsec_1));
}

test "flash set_startup_area permanent hw error" {
    try internalEnsureArcPagesInstalled();
    c.ra8_fake_mmap_reset();
    internalArcPagesReset();

    soc.flash.ra8_mram_reg32(@intCast(soc.flash.k_ra8_mram_off_mstatr)).* = @intCast(
        soc.flash.k_ra8_mstatr_mask_mrdy | soc.flash.k_ra8_mstatr_mask_any_err,
    );

    try std.testing.expectEqual(
        c.k_ra8_err_hw_error,
        c.ra8_flash_set_startup_area(c.k_ra8_flash_startup_default, false),
    );
}

test "flash extra_mram_write end past extra" {
    try internalEnsureArcPagesInstalled();
    c.ra8_fake_mmap_reset();

    const buf: [soc.flash.k_ra8_mram_write_size_bytes]u8 = @splat(0);
    const near_end: u32 = @intCast(soc.flash.k_ra8_flash_extra_start + soc.flash.k_ra8_flash_extra_size - 16);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_flash_extra_mram_write(near_end, &buf, @intCast(soc.flash.k_ra8_mram_write_size_bytes)),
    );
}
