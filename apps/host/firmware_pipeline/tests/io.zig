// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `apps/host/firmware_pipeline/tests/src/test_io.c`.

const std = @import("std");
const io = @import("io");

const FailureStage = enum {
    none,
    open,
    seek_end,
    tell,
    oversize,
    max_i64_tell,
    seek_start,
    allocate,
    read,
    close,
    empty_success,
    empty_close_failure,
};

const fake_image_size: i64 = 4;
const fake_oversize: i64 = (16 * 1024 * 1024) + 1;
const fake_fill: u8 = 0x5a;

const FakeIo = struct {
    stage: FailureStage = .none,
    open_count: u32 = 0,
    seek_count: u32 = 0,
    allocate_count: u32 = 0,
    read_count: u32 = 0,
    close_count: u32 = 0,
    release_count: u32 = 0,
    storage: [fake_image_size]u8 = @splat(0),
};

fn fakeOpen(context: ?*anyopaque, path: ?[*:0]const u8) callconv(.c) ?*anyopaque {
    const fake: *FakeIo = @ptrCast(@alignCast(context orelse return null));
    fake.open_count += 1;
    return if (fake.stage == .open or path == null) null else fake;
}

fn fakeSeek(context: ?*anyopaque, _: ?*anyopaque, _: i64, origin: i32) callconv(.c) i32 {
    const fake: *FakeIo = @ptrCast(@alignCast(context orelse return -1));
    fake.seek_count += 1;
    if ((fake.stage == .seek_end and origin == 2) or
        (fake.stage == .seek_start and origin == 0))
    {
        return -1;
    }
    return 0;
}

fn fakeTell(context: ?*anyopaque, _: ?*anyopaque) callconv(.c) i64 {
    const fake: *FakeIo = @ptrCast(@alignCast(context orelse return -1));
    if (fake.stage == .tell) return -1;
    if (fake.stage == .max_i64_tell) return std.math.maxInt(i64);
    if (fake.stage == .empty_success or fake.stage == .empty_close_failure) return 0;
    return if (fake.stage == .oversize) fake_oversize else fake_image_size;
}

fn fakeAllocate(context: ?*anyopaque, size: usize) callconv(.c) ?*anyopaque {
    const fake: *FakeIo = @ptrCast(@alignCast(context orelse return null));
    fake.allocate_count += 1;
    std.debug.assert(size == fake.storage.len);
    return if (fake.stage == .allocate) null else &fake.storage;
}

fn fakeRead(context: ?*anyopaque, bytes: ?*anyopaque, size: usize, _: ?*anyopaque) callconv(.c) usize {
    const fake: *FakeIo = @ptrCast(@alignCast(context orelse return 0));
    fake.read_count += 1;
    const dst: [*]u8 = @ptrCast(bytes orelse return 0);
    @memset(dst[0..size], fake_fill);
    return if (fake.stage == .read) size - 1 else size;
}

fn fakeClose(context: ?*anyopaque, _: ?*anyopaque) callconv(.c) i32 {
    const fake: *FakeIo = @ptrCast(@alignCast(context orelse return -1));
    fake.close_count += 1;
    return if (fake.stage == .close or fake.stage == .empty_close_failure) -1 else 0;
}

fn fakeRelease(context: ?*anyopaque, bytes: ?*anyopaque) callconv(.c) void {
    const fake: *FakeIo = @ptrCast(@alignCast(context orelse return));
    std.debug.assert(bytes == @as(?*anyopaque, &fake.storage));
    fake.release_count += 1;
}

fn makeOps(fake: *FakeIo) io.firmware_pipeline_io_ops_t {
    return .{
        .context = fake,
        .open = fakeOpen,
        .seek = fakeSeek,
        .tell = fakeTell,
        .allocate = fakeAllocate,
        .read = fakeRead,
        .close = fakeClose,
        .release = fakeRelease,
    };
}

fn expectInvalidOps(ops: *const io.firmware_pipeline_io_ops_t, fake: *FakeIo) !void {
    var image: io.firmware_pipeline_image_t = .{};
    const saved = image;
    try std.testing.expectEqual(
        io.k_firmware_pipeline_io_failed,
        io.priv_firmware_pipeline_read_image(ops, "image.bin", &image),
    );
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&saved), std.mem.asBytes(&image));
    try std.testing.expectEqual(@as(u32, 0), fake.open_count);
}

test "invalid io providers and inputs are rejected before acquisition" {
    var fake: FakeIo = .{};
    var ops = makeOps(&fake);
    ops.open = null;
    try expectInvalidOps(&ops, &fake);
    ops = makeOps(&fake);
    ops.seek = null;
    try expectInvalidOps(&ops, &fake);
    ops = makeOps(&fake);
    ops.tell = null;
    try expectInvalidOps(&ops, &fake);
    ops = makeOps(&fake);
    ops.allocate = null;
    try expectInvalidOps(&ops, &fake);
    ops = makeOps(&fake);
    ops.read = null;
    try expectInvalidOps(&ops, &fake);
    ops = makeOps(&fake);
    ops.close = null;
    try expectInvalidOps(&ops, &fake);
    ops = makeOps(&fake);
    ops.release = null;
    try expectInvalidOps(&ops, &fake);

    ops = makeOps(&fake);
    var image: io.firmware_pipeline_image_t = .{};
    try std.testing.expectEqual(io.k_firmware_pipeline_io_failed, io.priv_firmware_pipeline_read_image(null, "image.bin", &image));
    try std.testing.expectEqual(io.k_firmware_pipeline_io_failed, io.priv_firmware_pipeline_read_image(&ops, null, &image));
    try std.testing.expectEqual(io.k_firmware_pipeline_io_failed, io.priv_firmware_pipeline_read_image(&ops, "", &image));
    try std.testing.expectEqual(io.k_firmware_pipeline_io_failed, io.priv_firmware_pipeline_read_image(&ops, "image.bin", null));
    try std.testing.expectEqual(@as(u32, 0), fake.open_count);
    try std.testing.expectEqual(@as(?[*]const u8, null), @as(?[*]const u8, image.bytes));
    try std.testing.expectEqual(@as(usize, 0), image.size);
}

test "empty input success and close failure paths" {
    var fake_ok: FakeIo = .{ .stage = .empty_success };
    const ops_ok = makeOps(&fake_ok);
    var image_ok: io.firmware_pipeline_image_t = .{};
    try std.testing.expectEqual(io.k_firmware_pipeline_io_ok, io.priv_firmware_pipeline_read_image(&ops_ok, "empty.bin", &image_ok));
    try std.testing.expectEqual(@as(?[*]const u8, null), @as(?[*]const u8, image_ok.bytes));
    try std.testing.expectEqual(@as(usize, 0), image_ok.size);
    try std.testing.expectEqual(@as(u32, 1), fake_ok.close_count);
    try std.testing.expectEqual(@as(u32, 0), fake_ok.allocate_count);
    try std.testing.expectEqual(@as(u32, 0), fake_ok.read_count);
    try std.testing.expectEqual(@as(u32, 0), fake_ok.release_count);

    var fake_fail: FakeIo = .{ .stage = .empty_close_failure };
    const ops_fail = makeOps(&fake_fail);
    var image_fail: io.firmware_pipeline_image_t = .{};
    try std.testing.expectEqual(io.k_firmware_pipeline_io_failed, io.priv_firmware_pipeline_read_image(&ops_fail, "empty.bin", &image_fail));
    try std.testing.expectEqual(@as(?[*]const u8, null), @as(?[*]const u8, image_fail.bytes));
    try std.testing.expectEqual(@as(usize, 0), image_fail.size);
    try std.testing.expectEqual(@as(u32, 1), fake_fail.close_count);
    try std.testing.expectEqual(@as(u32, 0), fake_fail.allocate_count);
    try std.testing.expectEqual(@as(u32, 0), fake_fail.read_count);
    try std.testing.expectEqual(@as(u32, 0), fake_fail.release_count);
}

fn runFailure(stage: FailureStage, expected_close: u32, expected_release: u32) !void {
    var fake: FakeIo = .{ .stage = stage };
    const ops = makeOps(&fake);
    var image: io.firmware_pipeline_image_t = .{};
    const saved = image;
    try std.testing.expectEqual(io.k_firmware_pipeline_io_failed, io.priv_firmware_pipeline_read_image(&ops, "image.bin", &image));
    try std.testing.expectEqualSlices(u8, std.mem.asBytes(&saved), std.mem.asBytes(&image));
    try std.testing.expectEqual(expected_close, fake.close_count);
    try std.testing.expectEqual(expected_release, fake.release_count);
}

test "all acquisition failures and full success lifecycle release exact resources" {
    try runFailure(.open, 0, 0);
    try runFailure(.seek_end, 1, 0);
    try runFailure(.tell, 1, 0);
    try runFailure(.oversize, 1, 0);
    try runFailure(.seek_start, 1, 0);
    try runFailure(.allocate, 1, 0);
    try runFailure(.read, 1, 1);
    try runFailure(.close, 1, 1);

    var fake: FakeIo = .{};
    const ops = makeOps(&fake);
    var image: io.firmware_pipeline_image_t = .{};
    try std.testing.expectEqual(io.k_firmware_pipeline_io_ok, io.priv_firmware_pipeline_read_image(&ops, "image.bin", &image));
    try std.testing.expectEqual(@as(?[*]const u8, &fake.storage), @as(?[*]const u8, image.bytes));
    try std.testing.expectEqual(@as(usize, fake.storage.len), image.size);
    try std.testing.expectEqual(@as(u32, 1), fake.close_count);
    try std.testing.expectEqual(@as(u32, 0), fake.release_count);
    io.priv_firmware_pipeline_release_image(&ops, &image);
    try std.testing.expectEqual(@as(?[*]const u8, null), @as(?[*]const u8, image.bytes));
    try std.testing.expectEqual(@as(usize, 0), image.size);
    try std.testing.expectEqual(@as(u32, 1), fake.release_count);
}

test "host_io rejects null handles and maxInt(i64) tell cleanly" {
    try runFailure(.max_i64_tell, 1, 0);
    const host = io.priv_firmware_pipeline_host_io();
    const seek_fn = host.seek orelse return error.TestUnexpectedResult;
    const tell_fn = host.tell orelse return error.TestUnexpectedResult;
    const read_fn = host.read orelse return error.TestUnexpectedResult;
    const close_fn = host.close orelse return error.TestUnexpectedResult;
    var buf: [4]u8 = @splat(0);
    try std.testing.expectEqual(@as(i32, -1), seek_fn(host.context, null, 0, 0));
    try std.testing.expectEqual(@as(i64, -1), tell_fn(host.context, null));
    try std.testing.expectEqual(@as(usize, 0), read_fn(host.context, &buf, buf.len, null));
    try std.testing.expectEqual(@as(i32, -1), close_fn(host.context, null));
}
