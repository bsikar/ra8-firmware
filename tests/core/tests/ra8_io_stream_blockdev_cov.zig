// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_io = @import("ra8_io");

const cov_bd_ram_blocks: u32 = 4;
const cov_bd_stream_bytes: u32 = 600;
const cov_bd_one_sector: u32 = 512;
const cov_bd_start_lba: u32 = 0;
const cov_bd_fail_on_zero: u32 = 0;

const MockFaultState = struct {
    writes_until_fail: u32 = 0,
    write_count: u32 = 0,
};

fn mockFaultRead(
    ctx: ?*anyopaque,
    lba: u32,
    count: u32,
    buf: ?[*]u8,
) callconv(.c) fw_core.err.Err {
    _ = ctx;
    _ = lba;
    const total = @as(usize, count) * @as(usize, ra8_io.blockdev_sdhi.block_bytes);
    @memset(@as([*]u8, @ptrCast(buf))[0..total], 0);
    return fw_core.err.ok;
}

fn mockFaultWrite(
    ctx: ?*anyopaque,
    lba: u32,
    count: u32,
    buf: ?[*]const u8,
) callconv(.c) fw_core.err.Err {
    _ = lba;
    _ = count;
    _ = buf;
    const st: *MockFaultState = @ptrCast(@alignCast(ctx.?));
    if (st.write_count >= st.writes_until_fail) {
        return fw_core.err.hw_error;
    }
    st.write_count += 1;
    return fw_core.err.ok;
}

fn mockFaultGetCaps(
    ctx: ?*const anyopaque,
    out: ?*ra8_io.blockdev.Caps,
) callconv(.c) fw_core.err.Err {
    _ = ctx;
    out.?.*.block_count = 16;
    out.?.*.erase_unit_blocks = 1;
    out.?.*.program_size_bytes = ra8_io.blockdev_sdhi.block_bytes;
    out.?.*.logical_block_bytes = @intCast(ra8_io.blockdev_sdhi.block_bytes);
    out.?.*.erase_value = @intCast(ra8_io.blockdev_sdhi.erase_value_zero);
    out.?.*.must_erase_before_write = false;
    out.?.*.read_only = false;
    return fw_core.err.ok;
}

const mock_fault_iface: ra8_io.blockdev.Iface = .{
    .read = @ptrCast(&mockFaultRead),
    .write = @ptrCast(&mockFaultWrite),
    .erase = null,
    .get_caps = @ptrCast(&mockFaultGetCaps),
    .sync = null,
};

fn fixtureFaultInit(
    bd: *ra8_io.blockdev.Device,
    st: *MockFaultState,
    writes_until_fail: u32,
) void {
    st.writes_until_fail = writes_until_fail;
    st.write_count = 0;
    bd.iface = @ptrCast(&mock_fault_iface);
    bd.ctx = st;
}

test "bdsink_flush fill==0 early return (line 227)" {
    var disk: [cov_bd_ram_blocks * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    var bstate: ra8_io.blockdev_ram.State = undefined;
    var bd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &bstate, &disk, cov_bd_ram_blocks, false),
    );
    var sstate: ra8_io.stream_blockdev.State = undefined;
    var s: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.stream_blockdev.ra8_io_stream_blockdev_init(&s, &sstate, &bd, cov_bd_start_lba),
    );
    // flush with nothing written: fill == 0 hits line 227
    try std.testing.expectEqual(@as(fw_core.err.Err, fw_core.err.ok), ra8_io.stream.ra8_io_stream_flush(&s));
}

test "bdsink_write success *out_written = len (lines 193-195)" {
    var disk: [cov_bd_ram_blocks * ra8_io.blockdev_sdhi.block_bytes]u8 = @splat(0);
    var bstate: ra8_io.blockdev_ram.State = undefined;
    var bd: ra8_io.blockdev.Device = .{};
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.blockdev_ram.ra8_io_blockdev_ram_init(&bd, &bstate, &disk, cov_bd_ram_blocks, false),
    );
    var sstate: ra8_io.stream_blockdev.State = undefined;
    var s: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.stream_blockdev.ra8_io_stream_blockdev_init(&s, &sstate, &bd, cov_bd_start_lba),
    );
    const payload: [cov_bd_stream_bytes]u8 = @splat(0);
    var written: u32 = 0;
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.stream.ra8_io_stream_write(&s, &payload, cov_bd_stream_bytes, &written),
    );
    try std.testing.expectEqual(cov_bd_stream_bytes, written);
}

test "bdsink_write error path with out_written (lines 73, 187-190)" {
    var bd: ra8_io.blockdev.Device = .{};
    var mst: MockFaultState = .{};
    fixtureFaultInit(&bd, &mst, cov_bd_fail_on_zero);
    var sstate: ra8_io.stream_blockdev.State = undefined;
    var s: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.stream_blockdev.ra8_io_stream_blockdev_init(&s, &sstate, &bd, cov_bd_start_lba),
    );
    const payload: [cov_bd_one_sector]u8 = @splat(0);
    var written: u32 = 0;
    const e = ra8_io.stream.ra8_io_stream_write(&s, &payload, cov_bd_one_sector, &written);
    try std.testing.expect(e != fw_core.err.ok);
    try std.testing.expectEqual(cov_bd_one_sector, written);
}

test "bdsink_write error path nullptr out_written (line 190)" {
    var bd: ra8_io.blockdev.Device = .{};
    var mst: MockFaultState = .{};
    fixtureFaultInit(&bd, &mst, cov_bd_fail_on_zero);
    var sstate: ra8_io.stream_blockdev.State = undefined;
    var s: ra8_io.stream.Stream = .{};
    try std.testing.expectEqual(
        @as(fw_core.err.Err, fw_core.err.ok),
        ra8_io.stream_blockdev.ra8_io_stream_blockdev_init(&s, &sstate, &bd, cov_bd_start_lba),
    );
    const payload: [cov_bd_one_sector]u8 = @splat(0);
    const e = ra8_io.stream.ra8_io_stream_write(&s, &payload, cov_bd_one_sector, null);
    try std.testing.expect(e != fw_core.err.ok);
}
