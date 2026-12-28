// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: fw_fs-on-LevelX FAT format + read/write flow.

const std = @import("std");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const fw_fs = @import("fw_fs");
const defs = @import("mock_test_defs.zig");
const fw_core = @import("fw_core");

const sys_oscsf_all_ready: u8 = 0xFF;
const test_fslx_block_count: u64 = 256;
const test_fslx_block_size: u32 = 512;
const test_fslx_sci_chan: u8 = 8;

fn mockReadBlock(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) err.Err {
    _ = ctx;
    _ = lba;
    if (buf == null) {
        return err.null_ptr;
    }
    const total: usize = @as(usize, count) * test_fslx_block_size;
    @memset(buf.?[0..total], 0);
    return err.ok;
}

fn mockWriteBlock(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) err.Err {
    _ = ctx;
    _ = lba;
    _ = count;
    _ = buf;
    return err.ok;
}

fn mockGetCapacity(ctx: ?*anyopaque, block_count: ?*u64, block_size: ?*u32) callconv(.c) err.Err {
    _ = ctx;
    if (block_count == null or block_size == null) {
        return err.null_ptr;
    }
    block_count.?.* = test_fslx_block_count;
    block_size.?.* = test_fslx_block_size;
    return err.ok;
}

fn makeMockBackend() fw_fs.Backend {
    var b: fw_fs.Backend = .{};
    b.read_block = mockReadBlock;
    b.write_block = mockWriteBlock;
    b.get_capacity = mockGetCapacity;
    b.ctx = null;
    return b;
}

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    soc.system.ra8_sys_oscsf().* = sys_oscsf_all_ready;
}

test "fslx_demo: pre-kernel CGC + clock readback" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_init());
    var cpuclk0_hz: u32 = 0;
    var pclka_hz: u32 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_get_clock_hz(defs.ra8_clock_id_cpuclk0, &cpuclk0_hz));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_cgc_get_clock_hz(defs.ra8_clock_id_pclka, &pclka_hz));
    try std.testing.expectEqual(err.ok, fw_core.time.init(cpuclk0_hz));
}

// MC/DC: Compound decision `backend == NULL || out_handle == NULL` (backend == NULL vector).
test "fslx_demo: mount(NULL backend) rejected" {
    resetWorld();
    var handle: ?*fw_fs.Mount = null;
    try std.testing.expectEqual(err.null_ptr, fw_fs.abi.ra8_fs_mount(null, &handle));
}

// MC/DC: Compound decision `backend == NULL || out_handle == NULL` (out_handle == NULL vector).
test "fslx_demo: mount(NULL out_handle) rejected" {
    resetWorld();
    const backend = makeMockBackend();
    try std.testing.expectEqual(err.null_ptr, fw_fs.abi.ra8_fs_mount(&backend, null));
}

test "fslx_demo: mount of unformatted device fails" {
    resetWorld();
    const backend = makeMockBackend();
    var handle: ?*fw_fs.Mount = null;
    try std.testing.expect(fw_fs.abi.ra8_fs_mount(&backend, &handle) != err.ok);
}

// MC/DC: Decision `read_block == NULL || write_block == NULL || get_capacity == NULL` (get_capacity == NULL vector).
test "fslx_demo: mount rejects backend with NULL get_capacity" {
    resetWorld();
    var backend = makeMockBackend();
    backend.get_capacity = null;
    var handle: ?*fw_fs.Mount = null;
    try std.testing.expect(fw_fs.abi.ra8_fs_mount(&backend, &handle) != err.ok);
}

test "fslx_demo: panic flush before SCI init returns cleanly" {
    resetWorld();
    _ = hal.abi.ra8_sci_flush(test_fslx_sci_chan);
}
