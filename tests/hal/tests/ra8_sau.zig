//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the Armv8-M SAU partition helper (ra8_sau).

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part2_api");

const test_sau_region_base: u32 = 0x22100000;
const test_sau_region_size: u32 = 0x00001000;
const test_sau_region_limit: u32 = 0x22100FE0;
const test_sau_sregion_count: u8 = 8;
const test_sau_probe_index: u8 = 5;

fn setSregion(n: u8) void {
    c.ra8_sau_regs().*.TYPE = @as(u32, n);
}

fn setup() void {
    c.ra8_fake_mmap_reset();
    c.ra8_sau_regs().* = .{ .CTRL = 0, .TYPE = 0, .RNR = 0, .RBAR = 0, .RLAR = 0 };
    setSregion(test_sau_sregion_count);
}

fn makeRegion(attr: c.Ra8SauAttr) c.Ra8SauRegion {
    return .{
        .base = test_sau_region_base,
        .size = test_sau_region_size,
        .attr = attr,
    };
}

test "r_sau_regs_t offsets match the Armv8-M ARM SAU summary" {
    try std.testing.expectEqual(@as(usize, 0x00), @offsetOf(c.RSauRegs, "CTRL"));
    try std.testing.expectEqual(@as(usize, 0x04), @offsetOf(c.RSauRegs, "TYPE"));
    try std.testing.expectEqual(@as(usize, 0x08), @offsetOf(c.RSauRegs, "RNR"));
    try std.testing.expectEqual(@as(usize, 0x0C), @offsetOf(c.RSauRegs, "RBAR"));
    try std.testing.expectEqual(@as(usize, 0x10), @offsetOf(c.RSauRegs, "RLAR"));
    try std.testing.expectEqual(@as(usize, 0x14), @sizeOf(c.RSauRegs));
    try std.testing.expectEqual(@as(usize, 0xE000EDDC), @intFromPtr(&c.ra8_sau_regs().*.RBAR));
}

test "ra8_sau_configure rejects null descriptors" {
    setup();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_sau_configure(null));

    const cfg: c.Ra8SauCfg = .{ .regions = null, .region_count = 1, .all_ns = false };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_sau_configure(&cfg));
    try std.testing.expectEqual(@as(u32, 0), c.ra8_sau_regs().*.CTRL);

    const empty: c.Ra8SauCfg = .{ .regions = null, .region_count = 0, .all_ns = false };
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sau_configure(&empty));
    try std.testing.expect(hal.direct.ra8_sau_is_enabled());
}

test "ra8_sau_configure rejects region_count > SREGION" {
    setup();
    setSregion(4);

    var regions: [8]c.Ra8SauRegion = undefined;
    for (&regions) |*r| {
        r.* = makeRegion(c.k_ra8_sau_attr_ns);
    }
    const cfg: c.Ra8SauCfg = .{ .regions = &regions, .region_count = 8, .all_ns = false };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_sau_configure(&cfg));
    try std.testing.expect(!hal.direct.ra8_sau_is_enabled());
}

test "ra8_sau_configure rejects every malformed region shape" {
    const idx = test_sau_probe_index;
    var bad = makeRegion(c.k_ra8_sau_attr_ns);

    setup();
    bad = makeRegion(c.k_ra8_sau_attr_ns);
    bad.attr = @as(c.Ra8SauAttr, 7);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_sau_set_region(idx, &bad));

    bad = makeRegion(c.k_ra8_sau_attr_ns);
    bad.size = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_sau_set_region(idx, &bad));

    bad = makeRegion(c.k_ra8_sau_attr_ns);
    bad.size = 16;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_sau_set_region(idx, &bad));

    bad = makeRegion(c.k_ra8_sau_attr_ns);
    bad.size = test_sau_region_size + 8;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_sau_set_region(idx, &bad));

    bad = makeRegion(c.k_ra8_sau_attr_ns);
    bad.base = test_sau_region_base + 8;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_sau_set_region(idx, &bad));

    bad = makeRegion(c.k_ra8_sau_attr_ns);
    bad.base = 0xFFFFF000;
    bad.size = 0x00002000;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_sau_set_region(idx, &bad));

    const top: c.Ra8SauRegion = .{
        .base = 0xFFFFF000,
        .size = 0x00001000,
        .attr = c.k_ra8_sau_attr_ns,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sau_set_region(idx, &top));

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_sau_set_region(idx, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_sau_set_region(test_sau_sregion_count, &top));
}

test "the driver derives the limit and the ENABLE / NSC bits" {
    setup();

    const ns = makeRegion(c.k_ra8_sau_attr_ns);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sau_set_region(0, &ns));
    try std.testing.expectEqual(test_sau_region_base, c.ra8_sau_regs().*.RBAR);
    try std.testing.expectEqual(
        test_sau_region_limit | @as(u32, c.k_ra8_sau_rlar_enable),
        c.ra8_sau_regs().*.RLAR,
    );
    try std.testing.expectEqual(@as(u32, 0), c.ra8_sau_regs().*.RLAR & @as(u32, c.k_ra8_sau_rlar_nsc));

    const nsc = makeRegion(c.k_ra8_sau_attr_nsc);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sau_set_region(1, &nsc));
    try std.testing.expectEqual(@as(u32, 1), c.ra8_sau_regs().*.RNR);
    try std.testing.expectEqual(
        test_sau_region_limit | @as(u32, c.k_ra8_sau_rlar_enable) | @as(u32, c.k_ra8_sau_rlar_nsc),
        c.ra8_sau_regs().*.RLAR,
    );
}

test "ra8_sau_configure clears stale regions and honours all_ns" {
    setup();

    const stale = makeRegion(c.k_ra8_sau_attr_nsc);
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sau_set_region(6, &stale));
    try std.testing.expect((c.ra8_sau_regs().*.RLAR & @as(u32, c.k_ra8_sau_rlar_enable)) != 0);

    const one = makeRegion(c.k_ra8_sau_attr_ns);
    const cfg: c.Ra8SauCfg = .{ .regions = @ptrCast(&one), .region_count = 1, .all_ns = false };
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sau_configure(&cfg));

    try std.testing.expectEqual(@as(u32, test_sau_sregion_count - 1), c.ra8_sau_regs().*.RNR);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_sau_regs().*.RLAR);
    try std.testing.expectEqual(@as(u32, 0), c.ra8_sau_regs().*.RBAR);
    try std.testing.expectEqual(@as(u32, c.k_ra8_sau_ctrl_enable), c.ra8_sau_regs().*.CTRL);

    const all_ns: c.Ra8SauCfg = .{ .regions = @ptrCast(&one), .region_count = 1, .all_ns = true };
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sau_configure(&all_ns));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_sau_ctrl_enable) | @as(u32, c.k_ra8_sau_ctrl_allns),
        c.ra8_sau_regs().*.CTRL,
    );
}

test "enable / disable toggle ENABLE and preserve ALLNS" {
    setup();
    c.ra8_sau_regs().*.CTRL = @as(u32, c.k_ra8_sau_ctrl_allns);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sau_enable());
    try std.testing.expect(hal.direct.ra8_sau_is_enabled());
    try std.testing.expectEqual(
        @as(u32, c.k_ra8_sau_ctrl_allns),
        c.ra8_sau_regs().*.CTRL & @as(u32, c.k_ra8_sau_ctrl_allns),
    );

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sau_disable());
    try std.testing.expect(!hal.direct.ra8_sau_is_enabled());
    try std.testing.expectEqual(@as(u32, c.k_ra8_sau_ctrl_allns), c.ra8_sau_regs().*.CTRL);

    try std.testing.expectEqual(test_sau_sregion_count, hal.direct.ra8_sau_region_count());
}

test "the boot partition matches the in-tree board partition" {
    const cfg = hal.direct.ra8_sau_boot_map();
    try std.testing.expectEqual(@as(u8, c.k_ra8_sau_boot_region_count), cfg.*.region_count);
    try std.testing.expect(!cfg.*.all_ns);

    try std.testing.expectEqual(@as(u32, 0x02080000), @as(u32, @intCast(cfg.*.regions.?[0].base)));
    try std.testing.expectEqual(
        @as(u32, 0x020FFFE0),
        @as(u32, @intCast(cfg.*.regions.?[0].base)) + cfg.*.regions.?[0].size - 32,
    );
    try std.testing.expectEqual(c.k_ra8_sau_attr_ns, cfg.*.regions.?[0].attr);

    try std.testing.expectEqual(@as(u32, 0x22100000), @as(u32, @intCast(cfg.*.regions.?[1].base)));
    try std.testing.expectEqual(
        @as(u32, 0x221FFFE0),
        @as(u32, @intCast(cfg.*.regions.?[1].base)) + cfg.*.regions.?[1].size - 32,
    );

    try std.testing.expectEqual(@as(u32, 0x6A000000), @as(u32, @intCast(cfg.*.regions.?[2].base)));
    try std.testing.expectEqual(
        @as(u32, 0x6BFFFFE0),
        @as(u32, @intCast(cfg.*.regions.?[2].base)) + cfg.*.regions.?[2].size - 32,
    );

    try std.testing.expectEqual(@as(u32, 0x10000000), @as(u32, @intCast(cfg.*.regions.?[3].base)));
    try std.testing.expectEqual(
        @as(u32, 0x100FFFE0),
        @as(u32, @intCast(cfg.*.regions.?[3].base)) + cfg.*.regions.?[3].size - 32,
    );
    try std.testing.expectEqual(c.k_ra8_sau_attr_nsc, cfg.*.regions.?[3].attr);
}

test "ra8_sau_apply_boot_map installs the partition or refuses" {
    setup();
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sau_apply_boot_map());
    try std.testing.expect(hal.direct.ra8_sau_is_enabled());
    try std.testing.expectEqual(@as(u32, 0), c.ra8_sau_regs().*.CTRL & @as(u32, c.k_ra8_sau_ctrl_allns));

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_sau_set_region(3, &hal.direct.ra8_sau_boot_map().*.regions.?[3]));
    try std.testing.expectEqual(@as(u32, 0x10000000), c.ra8_sau_regs().*.RBAR);
    try std.testing.expectEqual(
        @as(u32, 0x100FFFE0) | @as(u32, c.k_ra8_sau_rlar_enable) | @as(u32, c.k_ra8_sau_rlar_nsc),
        c.ra8_sau_regs().*.RLAR,
    );

    setup();
    setSregion(3);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_sau_apply_boot_map());
    try std.testing.expect(!hal.direct.ra8_sau_is_enabled());
}
