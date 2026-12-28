// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: single-region MPU RO partition demo.
//! Mirrors examples/ek_ra8d2/mpu_partition_simple/src/main.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const soc = @import("ra8_regs");
const ra8_mpu = @import("ra8_mpu");
const defs = @import("mock_test_defs.zig");

const test_mpu_simple_size: u32 = 32;
const test_mpu_simple_size_bad: u32 = 17;
const test_mpu_simple_mair0: u32 = 0x0000_00FF;
const test_mpu_simple_dregion16: u32 = 0x0000_1000;

var buf: [test_mpu_simple_size]u8 align(32) = @splat(0);

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    soc.mpu.ra8_mpu_regs().*.TYPE = test_mpu_simple_dregion16;
}

fn makeRegion(size: u32) ra8_mpu.Region {
    var region: ra8_mpu.Region = .{ .base = 0, .size = 0, .priv = 0, .unpriv = 0, .executable = false, .shareable = 0, .attr_idx = 0 };
    region.base = @intFromPtr(&buf[0]);
    region.size = size;
    region.priv = defs.ra8_mpu_perm_ro;
    region.unpriv = defs.ra8_mpu_perm_ro;
    region.executable = false;
    region.shareable = defs.ra8_mpu_share_inner;
    region.attr_idx = defs.ra8_mpu_attr_idx_0;
    return region;
}

fn makeCfg(region: *const ra8_mpu.Region) ra8_mpu.Config {
    var cfg: ra8_mpu.Config = .{ .regions = null, .region_count = 0, .mair0 = 0, .mair1 = 0, .privdefena = false, .hfnmiena = false };
    cfg.regions = @ptrCast(region);
    cfg.region_count = 1;
    cfg.mair0 = test_mpu_simple_mair0;
    cfg.mair1 = 0;
    cfg.privdefena = true;
    cfg.hfnmiena = false;
    return cfg;
}

test "mpu_partition_simple: configure single RO region" {
    resetWorld();
    const region = makeRegion(test_mpu_simple_size);
    const cfg = makeCfg(&region);
    try std.testing.expectEqual(err.ok, ra8_mpu.abi.ra8_mpu_configure(&cfg));
}

test "mpu_partition_simple: NULL cfg rejected" {
    resetWorld();
    try std.testing.expect(ra8_mpu.abi.ra8_mpu_configure(null) != err.ok);
}

test "mpu_partition_simple: non-power-of-two size rejected" {
    resetWorld();
    const region = makeRegion(test_mpu_simple_size_bad);
    const cfg = makeCfg(&region);
    try std.testing.expect(ra8_mpu.abi.ra8_mpu_configure(&cfg) != err.ok);
}

test "mpu_partition_simple: enable/disable round-trip" {
    resetWorld();
    try std.testing.expectEqual(err.ok, ra8_mpu.abi.ra8_mpu_disable());
    try std.testing.expectEqual(err.ok, ra8_mpu.abi.ra8_mpu_enable());
}
