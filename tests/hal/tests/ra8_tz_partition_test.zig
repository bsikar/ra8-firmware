//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the declarative TrustZone partition (ra8_tz_partition.c).

const std = @import("std");
const c = @import("hal_part2_compat");

const k_test_tz_ns_base: u32 = c.k_ra8_board_noinit_base + c.k_ra8_board_noinit_size;
const k_test_tz_ns_size: u32 = 0x00001000;
const k_test_tz_nsc_base: u32 = 0x10000000;
const k_test_tz_nsc_size: u32 = 0x00000040;
const k_test_tz_sram_split: u32 = 0x00040000;
const k_test_tz_bad_split: u32 = 0x00040001;
const k_test_tz_sregion_count: u8 = 8;
const k_test_tz_sram_banks: usize = 4;

fn setSregion(n: u8) void {
    c.ra8_sau_regs().*.TYPE = @as(u32, n);
}

fn setup() void {
    c.ra8_fake_mmap_reset();
    c.ra8_sau_regs().* = std.mem.zeroes(c.r_sau_regs_t);
    setSregion(k_test_tz_sregion_count);
}

fn nsRegion() c.ra8_sau_region_t {
    return .{
        .base = k_test_tz_ns_base,
        .size = k_test_tz_ns_size,
        .attr = c.k_ra8_sau_attr_ns,
    };
}

test "a NULL descriptor and a NULL region table are refused" {
    setup();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_tz_partition_validate(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_tz_partition_apply(null));

    const headless: c.ra8_tz_partition_t = .{
        .sau_regions = null,
        .sram_boundary = null,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_tz_partition_validate(&headless));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_tz_partition_apply(&headless));
}

test "a region count above SAU_TYPE.SREGION is not supported" {
    setup();
    setSregion(2);

    const regions = [_]c.ra8_sau_region_t{nsRegion()};
    const partition: c.ra8_tz_partition_t = .{
        .sau_regions = &regions,
        .sram_boundary = null,
        .sau_region_count = 3,
        .sau_all_ns = false,
    };
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_tz_partition_validate(&partition));
}

test "misaligned, empty and wrapping windows are invalid" {
    setup();

    var region = nsRegion();
    region.base = k_test_tz_ns_base + 1;
    const partition: c.ra8_tz_partition_t = .{
        .sau_regions = &region,
        .sram_boundary = null,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_tz_partition_validate(&partition));

    region = nsRegion();
    region.size = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_tz_partition_validate(&partition));

    region = nsRegion();
    region.size = k_test_tz_ns_size + 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_tz_partition_validate(&partition));

    region = nsRegion();
    region.base = 0xFFFFF000;
    region.size = 0x00002000;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_tz_partition_validate(&partition));
}

test "a refused descriptor leaves the SAU untouched" {
    setup();

    var region = nsRegion();
    region.size = k_test_tz_ns_size + 1;
    const partition: c.ra8_tz_partition_t = .{
        .sau_regions = &region,
        .sram_boundary = null,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_tz_partition_apply(&partition));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_sau_regs().*.CTRL);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_sau_regs().*.RBAR);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_sau_regs().*.RLAR);
}

test "apply programmes and enables the SAU" {
    setup();

    const regions = [_]c.ra8_sau_region_t{nsRegion()};
    const partition: c.ra8_tz_partition_t = .{
        .sau_regions = &regions,
        .sram_boundary = null,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_partition_apply(&partition));
    try std.testing.expect(c.ra8_sau_is_enabled());
}

test "NSC is accepted and an unknown attribute is not" {
    setup();

    var region: c.ra8_sau_region_t = .{
        .base = k_test_tz_nsc_base,
        .size = k_test_tz_nsc_size,
        .attr = c.k_ra8_sau_attr_nsc,
    };
    const partition: c.ra8_tz_partition_t = .{
        .sau_regions = &region,
        .sram_boundary = null,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_partition_validate(&partition));

    region.attr = @as(c.ra8_sau_attr_t, 7);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_tz_partition_validate(&partition));
}

test "a misaligned SRAM boundary is refused before any write" {
    setup();

    const regions = [_]c.ra8_sau_region_t{nsRegion()};
    const bad = [k_test_tz_sram_banks]u32{ k_test_tz_sram_split, k_test_tz_bad_split, 0, 0 };
    const partition: c.ra8_tz_partition_t = .{
        .sau_regions = &regions,
        .sram_boundary = &bad,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_tz_partition_apply(&partition));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_sau_regs().*.CTRL);
}

test "a boundary array reaches all four SRAMSABARn registers" {
    setup();

    const regions = [_]c.ra8_sau_region_t{nsRegion()};
    const split = [k_test_tz_sram_banks]u32{ k_test_tz_sram_split, k_test_tz_sram_split, 0, k_test_tz_sram_split };
    const partition: c.ra8_tz_partition_t = .{
        .sau_regions = &regions,
        .sram_boundary = &split,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_partition_apply(&partition));
    const cpscu = c.ra8_sram_cpscu_regs();
    try std.testing.expectEqual(k_test_tz_sram_split, cpscu.*.SRAMSABAR[0]);
    try std.testing.expectEqual(k_test_tz_sram_split, cpscu.*.SRAMSABAR[1]);
    try std.testing.expectEqual(@as(u32, 0), cpscu.*.SRAMSABAR[2]);
    try std.testing.expectEqual(k_test_tz_sram_split, cpscu.*.SRAMSABAR[3]);
}

test "applying an SRAM boundary operates the PRC4 gate" {
    setup();
    c.ra8_sys_prcr().* = 0;

    const region = nsRegion();
    const offsets = [k_test_tz_sram_banks]u32{
        k_test_tz_sram_split,
        k_test_tz_sram_split,
        k_test_tz_sram_split,
        k_test_tz_sram_split,
    };
    const partition: c.ra8_tz_partition_t = .{
        .sau_regions = &region,
        .sram_boundary = &offsets,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_partition_apply(&partition));
    try std.testing.expectEqual(@as(u16, c.k_ra8_prcr_lock_all), c.ra8_sys_prcr().*);
    for (0..k_test_tz_sram_banks) |bank| {
        try std.testing.expectEqual(k_test_tz_sram_split, c.ra8_sram_cpscu_regs().*.SRAMSABAR[bank]);
    }
}

test "a SAU-only partition never opens the PRC4 gate" {
    setup();
    c.ra8_sys_prcr().* = 0;

    const region = nsRegion();
    const partition: c.ra8_tz_partition_t = .{
        .sau_regions = &region,
        .sram_boundary = null,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_partition_apply(&partition));
    try std.testing.expectEqual(@as(u16, 0), c.ra8_sys_prcr().*);
}

test "the canonical board map is applicable and default-deny" {
    setup();

    const map = c.ra8_tz_partition_board_map();
    try std.testing.expect(map != null);
    try std.testing.expectEqual(@as(u8, c.k_ra8_sau_boot_region_count), map.*.sau_region_count);
    try std.testing.expect(map.*.sram_boundary == null);
    try std.testing.expect(!map.*.sau_all_ns);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_partition_validate(map));

    for (0..map.*.sau_region_count) |i| {
        try std.testing.expect(map.*.sau_regions[i].base != c.k_ra8_board_mram_base);
        try std.testing.expect(map.*.sau_regions[i].base != c.k_ra8_board_sram_base);
    }

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_tz_partition_apply(map));
    try std.testing.expect(c.ra8_sau_is_enabled());
}
