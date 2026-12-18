// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: threadx_fs_demo's FAT mount + precondition flow.

const std = @import("std");
const c = @import("mocks_part2_compat");
const fw_core = @import("fw_core");

const k_sys_oscsf_all_ready: u8 = 0xFF;
const k_test_fs_demo_block_count: u64 = 128;
const k_test_fs_demo_block_size: u32 = 512;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    c.ra8_sys_oscsf().* = k_sys_oscsf_all_ready;
}

fn mockReadBlock(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = lba;
    if (buf == null) {
        return c.k_ra8_err_null_ptr;
    }
    const total: usize = @as(usize, count) * k_test_fs_demo_block_size;
    @memset(buf[0..total], 0);
    return c.k_ra8_ok;
}

fn mockWriteBlock(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = lba;
    _ = count;
    _ = buf;
    return c.k_ra8_ok;
}

fn mockGetCapacity(ctx: ?*anyopaque, block_count: [*c]u64, block_size: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    if (block_count == null or block_size == null) {
        return c.k_ra8_err_null_ptr;
    }
    block_count.* = k_test_fs_demo_block_count;
    block_size.* = k_test_fs_demo_block_size;
    return c.k_ra8_ok;
}

fn makeMockBackend() c.ra8_fs_backend_t {
    var b: c.ra8_fs_backend_t = .{};
    b.read_block = mockReadBlock;
    b.write_block = mockWriteBlock;
    b.get_capacity = mockGetCapacity;
    b.ctx = null;
    return b;
}

test "fs_demo: pre-kernel CGC + SysTick" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_init());
    var hz: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_get_clock_hz(c.k_ra8_clock_id_cpuclk0, &hz));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_time_init(hz));
}

// MC/DC: Compound decision `backend == NULL || out_handle == NULL` (backend == NULL vector).
test "fs_demo: mount(NULL backend) rejected" {
    resetWorld();
    var handle: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_mount(null, &handle));
}

// MC/DC: Compound decision `backend == NULL || out_handle == NULL` (out_handle == NULL vector).
test "fs_demo: mount(NULL out_handle) rejected" {
    resetWorld();
    const backend = makeMockBackend();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fs_mount(&backend, null));
}

// MC/DC: Decision `read_block == NULL || write_block == NULL || get_capacity == NULL` (read_block == NULL vector).
test "fs_demo: mount rejects partial backend" {
    resetWorld();
    var backend = makeMockBackend();
    backend.read_block = null;
    var handle: ?*c.ra8_fs_mount_t = null;
    try std.testing.expect(c.ra8_fs_mount(&backend, &handle) != c.k_ra8_ok);
}

test "fs_demo: mount of unformatted device fails cleanly" {
    resetWorld();
    const backend = makeMockBackend();
    var handle: ?*c.ra8_fs_mount_t = null;
    const err = c.ra8_fs_mount(&backend, &handle);
    try std.testing.expect(err != c.k_ra8_ok);
}
