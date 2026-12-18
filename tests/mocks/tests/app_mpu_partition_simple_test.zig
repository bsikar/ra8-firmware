// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: single-region MPU RO partition demo.
//! Mirrors examples/ek_ra8d2/hil_needs_revalidation/mpu_partition_simple/src/main.c.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_test_mpu_simple_size: u32 = 32;
const k_test_mpu_simple_size_bad: u32 = 17;
const k_test_mpu_simple_mair0: u32 = 0x0000_00FF;
const k_test_mpu_simple_dregion16: u32 = 0x0000_1000;

var s_buf: [k_test_mpu_simple_size]u8 align(32) = @splat(0);

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    c.ra8_mpu_regs().*.TYPE = k_test_mpu_simple_dregion16;
}

fn makeRegion(size: u32) c.ra8_mpu_region_t {
    var region = std.mem.zeroes(c.ra8_mpu_region_t);
    region.base = @intFromPtr(&s_buf[0]);
    region.size = size;
    region.priv = c.k_ra8_mpu_perm_ro;
    region.unpriv = c.k_ra8_mpu_perm_ro;
    region.executable = false;
    region.shareable = c.k_ra8_mpu_share_inner;
    region.attr_idx = c.k_ra8_mpu_attr_idx_0;
    return region;
}

fn makeCfg(region: *const c.ra8_mpu_region_t) c.ra8_mpu_cfg_t {
    var cfg = std.mem.zeroes(c.ra8_mpu_cfg_t);
    cfg.regions = region;
    cfg.region_count = 1;
    cfg.mair0 = k_test_mpu_simple_mair0;
    cfg.mair1 = 0;
    cfg.privdefena = true;
    cfg.hfnmiena = false;
    return cfg;
}

test "mpu_partition_simple: configure single RO region" {
    resetWorld();
    const region = makeRegion(k_test_mpu_simple_size);
    const cfg = makeCfg(&region);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mpu_configure(&cfg));
}

test "mpu_partition_simple: NULL cfg rejected" {
    resetWorld();
    try std.testing.expect(c.ra8_mpu_configure(null) != c.k_ra8_ok);
}

test "mpu_partition_simple: non-power-of-two size rejected" {
    resetWorld();
    const region = makeRegion(k_test_mpu_simple_size_bad);
    const cfg = makeCfg(&region);
    try std.testing.expect(c.ra8_mpu_configure(&cfg) != c.k_ra8_ok);
}

test "mpu_partition_simple: enable/disable round-trip" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mpu_disable());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mpu_enable());
}
