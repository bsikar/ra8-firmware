//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the declarative TrustZone partition (ra8_tz_partition).

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ra8_tz = @import("ra8_tz_secure_boot");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const test_tz_ns_base: u32 = ht.ra8_board_noinit_base + ht.ra8_board_noinit_size;
const test_tz_ns_size: u32 = 0x00001000;
const test_tz_nsc_base: u32 = 0x10000000;
const test_tz_nsc_size: u32 = 0x00000040;
const test_tz_sram_split: u32 = 0x00040000;
const test_tz_bad_split: u32 = 0x00040001;
const test_tz_sregion_count: u8 = 8;
const test_tz_sram_banks: usize = 4;

fn setSregion(n: u8) void {
    soc.sau.ra8_sau_regs().*.TYPE = @as(u32, n);
}

fn setup() void {
    mocks.ra8_fake_mmap_reset();
    soc.sau.ra8_sau_regs().* = .{ .CTRL = 0, .TYPE = 0, .RNR = 0, .RBAR = 0, .RLAR = 0 };
    setSregion(test_tz_sregion_count);
}

fn nsRegion() ra8_tz.tz.partition.SauRegion {
    return .{
        .base = test_tz_ns_base,
        .size = test_tz_ns_size,
        .attr = .ns,
    };
}

test "a NULL descriptor and a NULL region table are refused" {
    setup();
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_tz.abi.ra8_tz_partition_validate(null));
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_tz.abi.ra8_tz_partition_apply(null));

    const headless: ra8_tz.tz.partition.Partition = .{
        .sau_regions = null,
        .sram_boundary = null,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_tz.abi.ra8_tz_partition_validate(&headless));
    try std.testing.expectEqual(fw_core.err.null_ptr, ra8_tz.abi.ra8_tz_partition_apply(&headless));
}

test "a region count above SAU_TYPE.SREGION is not supported" {
    setup();
    setSregion(2);

    const regions = [_]ra8_tz.tz.partition.SauRegion{nsRegion()};
    const partition: ra8_tz.tz.partition.Partition = .{
        .sau_regions = &regions,
        .sram_boundary = null,
        .sau_region_count = 3,
        .sau_all_ns = false,
    };
    try std.testing.expectEqual(fw_core.err.not_supported, ra8_tz.abi.ra8_tz_partition_validate(&partition));
}

test "misaligned, empty and wrapping windows are invalid" {
    setup();

    var region = nsRegion();
    region.base = test_tz_ns_base + 1;
    const partition: ra8_tz.tz.partition.Partition = .{
        .sau_regions = @ptrCast(&region),
        .sram_boundary = null,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_tz.abi.ra8_tz_partition_validate(&partition));

    region = nsRegion();
    region.size = 0;
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_tz.abi.ra8_tz_partition_validate(&partition));

    region = nsRegion();
    region.size = test_tz_ns_size + 1;
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_tz.abi.ra8_tz_partition_validate(&partition));

    region = nsRegion();
    region.base = 0xFFFFF000;
    region.size = 0x00002000;
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_tz.abi.ra8_tz_partition_validate(&partition));
}

test "a refused descriptor leaves the SAU untouched" {
    setup();

    var region = nsRegion();
    region.size = test_tz_ns_size + 1;
    const partition: ra8_tz.tz.partition.Partition = .{
        .sau_regions = @ptrCast(&region),
        .sram_boundary = null,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };

    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_tz.abi.ra8_tz_partition_apply(&partition));
    try std.testing.expectEqual(@as(u32, 0), soc.sau.ra8_sau_regs().*.CTRL);
    try std.testing.expectEqual(@as(u32, 0), soc.sau.ra8_sau_regs().*.RBAR);
    try std.testing.expectEqual(@as(u32, 0), soc.sau.ra8_sau_regs().*.RLAR);
}

test "apply programmes and enables the SAU" {
    setup();

    const regions = [_]ra8_tz.tz.partition.SauRegion{nsRegion()};
    const partition: ra8_tz.tz.partition.Partition = .{
        .sau_regions = &regions,
        .sram_boundary = null,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };

    try std.testing.expectEqual(fw_core.err.ok, ra8_tz.abi.ra8_tz_partition_apply(&partition));
    try std.testing.expect(hal.direct.ra8_sau_is_enabled());
}

test "NSC is accepted and an unknown attribute is not" {
    setup();

    var region: ra8_tz.tz.partition.SauRegion = .{
        .base = test_tz_nsc_base,
        .size = test_tz_nsc_size,
        .attr = .nsc,
    };
    const partition: ra8_tz.tz.partition.Partition = .{
        .sau_regions = @ptrCast(&region),
        .sram_boundary = null,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };
    try std.testing.expectEqual(fw_core.err.ok, ra8_tz.abi.ra8_tz_partition_validate(&partition));

    region.attr = @fromBackingInt(@intCast(7));
    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_tz.abi.ra8_tz_partition_validate(&partition));
}

test "a misaligned SRAM boundary is refused before any write" {
    setup();

    const regions = [_]ra8_tz.tz.partition.SauRegion{nsRegion()};
    const bad = [test_tz_sram_banks]u32{ test_tz_sram_split, test_tz_bad_split, 0, 0 };
    const partition: ra8_tz.tz.partition.Partition = .{
        .sau_regions = &regions,
        .sram_boundary = &bad,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };

    try std.testing.expectEqual(fw_core.err.invalid_arg, ra8_tz.abi.ra8_tz_partition_apply(&partition));
    try std.testing.expectEqual(@as(u32, 0), soc.sau.ra8_sau_regs().*.CTRL);
}

test "a boundary array reaches all four SRAMSABARn registers" {
    setup();

    const regions = [_]ra8_tz.tz.partition.SauRegion{nsRegion()};
    const split = [test_tz_sram_banks]u32{ test_tz_sram_split, test_tz_sram_split, 0, test_tz_sram_split };
    const partition: ra8_tz.tz.partition.Partition = .{
        .sau_regions = &regions,
        .sram_boundary = &split,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };

    try std.testing.expectEqual(fw_core.err.ok, ra8_tz.abi.ra8_tz_partition_apply(&partition));
    const cpscu = soc.sram.ra8_sram_cpscu_regs();
    try std.testing.expectEqual(test_tz_sram_split, cpscu.*.SRAMSABAR[0]);
    try std.testing.expectEqual(test_tz_sram_split, cpscu.*.SRAMSABAR[1]);
    try std.testing.expectEqual(@as(u32, 0), cpscu.*.SRAMSABAR[2]);
    try std.testing.expectEqual(test_tz_sram_split, cpscu.*.SRAMSABAR[3]);
}

test "applying an SRAM boundary operates the PRC4 gate" {
    setup();
    soc.system.ra8_sys_prcr().* = 0;

    const region = nsRegion();
    const offsets = [test_tz_sram_banks]u32{
        test_tz_sram_split,
        test_tz_sram_split,
        test_tz_sram_split,
        test_tz_sram_split,
    };
    const partition: ra8_tz.tz.partition.Partition = .{
        .sau_regions = @ptrCast(&region),
        .sram_boundary = &offsets,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };

    try std.testing.expectEqual(fw_core.err.ok, ra8_tz.abi.ra8_tz_partition_apply(&partition));
    try std.testing.expectEqual(@as(u16, soc.system.ra8_prcr_lock_all), soc.system.ra8_sys_prcr().*);
    for (0..test_tz_sram_banks) |bank| {
        try std.testing.expectEqual(test_tz_sram_split, soc.sram.ra8_sram_cpscu_regs().*.SRAMSABAR[bank]);
    }
}

test "a SAU-only partition never opens the PRC4 gate" {
    setup();
    soc.system.ra8_sys_prcr().* = 0;

    const region = nsRegion();
    const partition: ra8_tz.tz.partition.Partition = .{
        .sau_regions = @ptrCast(&region),
        .sram_boundary = null,
        .sau_region_count = 1,
        .sau_all_ns = false,
    };

    try std.testing.expectEqual(fw_core.err.ok, ra8_tz.abi.ra8_tz_partition_apply(&partition));
    try std.testing.expectEqual(@as(u16, 0), soc.system.ra8_sys_prcr().*);
}

test "the canonical board map is applicable and default-deny" {
    setup();

    const map = ra8_tz.abi.ra8_tz_partition_board_map();
    try std.testing.expectEqual(@as(u8, ht.ra8_sau_boot_region_count), map.*.sau_region_count);
    try std.testing.expect(map.*.sram_boundary == null);
    try std.testing.expect(!map.*.sau_all_ns);
    try std.testing.expectEqual(fw_core.err.ok, ra8_tz.abi.ra8_tz_partition_validate(map));

    for (0..map.*.sau_region_count) |i| {
        try std.testing.expect(map.*.sau_regions.?[i].base != ht.ra8_board_mram_base);
        try std.testing.expect(map.*.sau_regions.?[i].base != ht.ra8_board_sram_base);
    }

    try std.testing.expectEqual(fw_core.err.ok, ra8_tz.abi.ra8_tz_partition_apply(map));
    try std.testing.expect(hal.direct.ra8_sau_is_enabled());
}
