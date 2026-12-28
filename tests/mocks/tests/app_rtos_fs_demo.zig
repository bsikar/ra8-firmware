// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: rtos_fs_demo's FAT mount + precondition flow.

const std = @import("std");
const fw_err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const fw_fs = @import("fw_fs");
const defs = @import("mock_test_defs.zig");
const fw_core = @import("fw_core");

const sys_oscsf_all_ready: u8 = 0xFF;
const test_fs_demo_block_count: u64 = 128;
const test_fs_demo_block_size: u32 = 512;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    soc.system.ra8_sys_oscsf().* = sys_oscsf_all_ready;
}

fn mockReadBlock(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = lba;
    if (buf == null) {
        return fw_err.null_ptr;
    }
    const total: usize = @as(usize, count) * test_fs_demo_block_size;
    @memset(buf.?[0..total], 0);
    return fw_err.ok;
}

fn mockWriteBlock(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) fw_err.Err {
    _ = ctx;
    _ = lba;
    _ = count;
    _ = buf;
    return fw_err.ok;
}

fn mockGetCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) fw_err.Err {
    _ = ctx;
    if (block_count == null or block_size == null) {
        return fw_err.null_ptr;
    }
    block_count.?.* = test_fs_demo_block_count;
    block_size.?.* = test_fs_demo_block_size;
    return fw_err.ok;
}

fn makeMockBackend() fw_fs.Backend {
    var b: fw_fs.Backend = .{};
    b.read_block = mockReadBlock;
    b.write_block = mockWriteBlock;
    b.get_capacity = mockGetCapacity;
    b.ctx = null;
    return b;
}

test "fs_demo: pre-kernel CGC + SysTick" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_cgc_init());
    var hz: u32 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_cgc_get_clock_hz(defs.ra8_clock_id_cpuclk0, &hz));
    try std.testing.expectEqual(fw_err.ok, fw_core.time.init(hz));
}

// MC/DC: Compound decision `backend == NULL || out_handle == NULL` (backend == NULL vector).
test "fs_demo: mount(NULL backend) rejected" {
    resetWorld();
    var handle: ?*fw_fs.Mount = null;
    try std.testing.expectEqual(fw_err.null_ptr, fw_fs.abi.ra8_fs_mount(null, &handle));
}

// MC/DC: Compound decision `backend == NULL || out_handle == NULL` (out_handle == NULL vector).
test "fs_demo: mount(NULL out_handle) rejected" {
    resetWorld();
    const backend = makeMockBackend();
    try std.testing.expectEqual(fw_err.null_ptr, fw_fs.abi.ra8_fs_mount(&backend, null));
}

// MC/DC: Decision `read_block == NULL || write_block == NULL || get_capacity == NULL` (read_block == NULL vector).
test "fs_demo: mount rejects partial backend" {
    resetWorld();
    var backend = makeMockBackend();
    backend.read_block = null;
    var handle: ?*fw_fs.Mount = null;
    try std.testing.expect(fw_fs.abi.ra8_fs_mount(&backend, &handle) != fw_err.ok);
}

test "fs_demo: mount of unformatted device fails cleanly" {
    resetWorld();
    const backend = makeMockBackend();
    var handle: ?*fw_fs.Mount = null;
    const err = fw_fs.abi.ra8_fs_mount(&backend, &handle);
    try std.testing.expect(err != fw_err.ok);
}
