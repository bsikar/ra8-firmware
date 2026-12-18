// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/core/src/test_ra8_io_stream_blockdev_cov.c`.

const std = @import("std");
const c = @import("core_if_test_compat");
const ra8_io = @import("ra8_io");

const k_cov_bd_ram_blocks: u32 = 4;
const k_cov_bd_stream_bytes: u32 = 600;
const k_cov_bd_one_sector: u32 = 512;
const k_cov_bd_start_lba: u32 = 0;
const k_cov_bd_fail_on_zero: u32 = 0;

const MockFaultState = struct {
    writes_until_fail: u32 = 0,
    write_count: u32 = 0,
};

fn internalMockFaultRead(
    ctx: ?*anyopaque,
    lba: u32,
    count: u32,
    buf: [*c]u8,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    _ = lba;
    const total = @as(usize, count) * @as(usize, c.k_ra8_io_block_size_bytes);
    @memset(@as([*]u8, @ptrCast(buf))[0..total], 0);
    return c.k_ra8_ok;
}

fn internalMockFaultWrite(
    ctx: ?*anyopaque,
    lba: u32,
    count: u32,
    buf: [*c]const u8,
) callconv(.c) c.ra8_err_t {
    _ = lba;
    _ = count;
    _ = buf;
    const st: *MockFaultState = @ptrCast(@alignCast(ctx.?));
    if (st.write_count >= st.writes_until_fail) {
        return c.k_ra8_err_hw_error;
    }
    st.write_count += 1;
    return c.k_ra8_ok;
}

fn internalMockFaultGetCaps(
    ctx: ?*const anyopaque,
    out: [*c]c.ra8_io_blockdev_caps_t,
) callconv(.c) c.ra8_err_t {
    _ = ctx;
    out.*.block_count = 16;
    out.*.erase_unit_blocks = 1;
    out.*.program_size_bytes = c.k_ra8_io_block_size_bytes;
    out.*.logical_block_bytes = @intCast(c.k_ra8_io_block_size_bytes);
    out.*.erase_value = @intCast(c.k_ra8_io_erase_value_zero);
    out.*.must_erase_before_write = false;
    out.*.read_only = false;
    return c.k_ra8_ok;
}

const s_mock_fault_iface: ra8_io.blockdev.Iface = .{
    .read = @ptrCast(&internalMockFaultRead),
    .write = @ptrCast(&internalMockFaultWrite),
    .erase = null,
    .get_caps = @ptrCast(&internalMockFaultGetCaps),
    .sync = null,
};

fn internalFixtureFaultInit(
    bd: *c.ra8_io_blockdev_t,
    st: *MockFaultState,
    writes_until_fail: u32,
) void {
    st.writes_until_fail = writes_until_fail;
    st.write_count = 0;
    bd.iface = @ptrCast(&s_mock_fault_iface);
    bd.ctx = st;
}

test "bdsink_flush fill==0 early return (line 227)" {
    var disk: [k_cov_bd_ram_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    var bstate: c.ra8_io_blockdev_ram_state_t = .{};
    var bd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_blockdev_ram_init(&bd, &bstate, &disk, k_cov_bd_ram_blocks, false),
    );
    var sstate: c.ra8_io_stream_blockdev_state_t = .{};
    var s: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_blockdev_init(&s, &sstate, &bd, k_cov_bd_start_lba),
    );
    // flush with nothing written: fill == 0 hits line 227
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_io_stream_flush(&s));
}

test "bdsink_write success *out_written = len (lines 193-195)" {
    var disk: [k_cov_bd_ram_blocks * c.k_ra8_io_block_size_bytes]u8 = @splat(0);
    var bstate: c.ra8_io_blockdev_ram_state_t = .{};
    var bd: c.ra8_io_blockdev_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_blockdev_ram_init(&bd, &bstate, &disk, k_cov_bd_ram_blocks, false),
    );
    var sstate: c.ra8_io_stream_blockdev_state_t = .{};
    var s: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_blockdev_init(&s, &sstate, &bd, k_cov_bd_start_lba),
    );
    const payload: [k_cov_bd_stream_bytes]u8 = @splat(0);
    var written: u32 = 0;
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_write(&s, &payload, k_cov_bd_stream_bytes, &written),
    );
    try std.testing.expectEqual(k_cov_bd_stream_bytes, written);
}

test "bdsink_write error path with out_written (lines 73, 187-190)" {
    var bd: c.ra8_io_blockdev_t = .{};
    var mst: MockFaultState = .{};
    internalFixtureFaultInit(&bd, &mst, k_cov_bd_fail_on_zero);
    var sstate: c.ra8_io_stream_blockdev_state_t = .{};
    var s: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_blockdev_init(&s, &sstate, &bd, k_cov_bd_start_lba),
    );
    const payload: [k_cov_bd_one_sector]u8 = @splat(0);
    var written: u32 = 0;
    const e = c.ra8_io_stream_write(&s, &payload, k_cov_bd_one_sector, &written);
    try std.testing.expect(e != c.k_ra8_ok);
    try std.testing.expectEqual(k_cov_bd_one_sector, written);
}

test "bdsink_write error path nullptr out_written (line 190)" {
    var bd: c.ra8_io_blockdev_t = .{};
    var mst: MockFaultState = .{};
    internalFixtureFaultInit(&bd, &mst, k_cov_bd_fail_on_zero);
    var sstate: c.ra8_io_stream_blockdev_state_t = .{};
    var s: c.ra8_io_stream_t = .{};
    try std.testing.expectEqual(
        @as(c.ra8_err_t, c.k_ra8_ok),
        c.ra8_io_stream_blockdev_init(&s, &sstate, &bd, k_cov_bd_start_lba),
    );
    const payload: [k_cov_bd_one_sector]u8 = @splat(0);
    const e = c.ra8_io_stream_write(&s, &payload, k_cov_bd_one_sector, null);
    try std.testing.expect(e != c.k_ra8_ok);
}
