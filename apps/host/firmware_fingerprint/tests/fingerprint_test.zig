//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit and contract tests for firmware_fingerprint.

const std = @import("std");
const lib = @import("firmware_fingerprint");

const FailingWriter = struct {
    interface: std.Io.Writer = .{ .vtable = &.{ .drain = drain }, .buffer = &.{} },

    fn drain(_: *std.Io.Writer, _: []const []const u8, _: usize) std.Io.Writer.Error!usize {
        return error.WriteFailed;
    }
};

const StaticReader = struct {
    payload: []const u8 = &.{},
    err: ?anyerror = null,
    called: bool = false,

    pub fn readFile(self: *StaticReader, _: []const u8) anyerror![]const u8 {
        self.called = true;
        if (self.err) |e| return e;
        return self.payload;
    }
};

test "fingerprints empty image" {
    const result = lib.fingerprint(&.{});
    try std.testing.expectEqual(@as(usize, 0), result.bytes);
    try std.testing.expectEqual(@as(u64, 0xcbf2_9ce4_8422_2325), result.fnv1a64);
}

test "fingerprints known payload" {
    const result = lib.fingerprint("hello");
    try std.testing.expectEqual(@as(usize, 5), result.bytes);
    try std.testing.expectEqual(@as(u64, 0xa430_d846_80aa_bd0b), result.fnv1a64);
}

test "fingerprints binary boundary values" {
    const result = lib.fingerprint(&[_]u8{ 0x00, 0xff });
    try std.testing.expectEqual(@as(u64, 0x0831_c907_b4ea_2b60), result.fnv1a64);
}

test "run reports injected read failure" {
    var stdout: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer stdout.deinit();
    var stderr: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer stderr.deinit();

    var reader = StaticReader{ .err = error.AccessDenied };
    const args = [_][]const u8{"missing.bin"};
    const status = lib.run(&args, &reader, &stdout.writer, &stderr.writer);
    try std.testing.expectEqual(@as(u8, 2), status);
    try std.testing.expectEqual(@as(usize, 0), stdout.written().len);
    try std.testing.expectEqualStrings("firmware_fingerprint: missing.bin: denied\n", stderr.written());
}

test "run reports injected output failure" {
    var stderr: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer stderr.deinit();
    var failing = FailingWriter{};
    var reader = StaticReader{ .payload = &[_]u8{1} };
    const args = [_][]const u8{"image.bin"};
    const status = lib.run(&args, &reader, &failing.interface, &stderr.writer);
    try std.testing.expectEqual(@as(u8, 2), status);
    try std.testing.expectEqualStrings("firmware_fingerprint: failed to write output\n", stderr.written());
}

test "run rejects missing path" {
    var stdout: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer stdout.deinit();
    var stderr: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer stderr.deinit();

    var reader = StaticReader{};
    const status = lib.run(&.{}, &reader, &stdout.writer, &stderr.writer);
    try std.testing.expectEqual(@as(u8, 2), status);
    try std.testing.expect(!reader.called);
    try std.testing.expectEqual(@as(usize, 0), stdout.written().len);
    try std.testing.expectEqualStrings("usage: firmware_fingerprint <firmware-image>\n", stderr.written());
}

test "run rejects extra argument without reading" {
    var stdout: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer stdout.deinit();
    var stderr: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer stderr.deinit();

    var reader = StaticReader{};
    const args = [_][]const u8{ "one", "two" };
    const status = lib.run(&args, &reader, &stdout.writer, &stderr.writer);
    try std.testing.expectEqual(@as(u8, 2), status);
    try std.testing.expect(!reader.called);
    try std.testing.expectEqual(@as(usize, 0), stdout.written().len);
    try std.testing.expectEqualStrings("usage: firmware_fingerprint <firmware-image>\n", stderr.written());
}

test "run formats deterministic output for valid payload" {
    var stdout: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer stdout.deinit();
    var stderr: std.Io.Writer.Allocating = .init(std.testing.allocator);
    defer stderr.deinit();

    var reader = StaticReader{ .payload = "hello" };
    const args = [_][]const u8{"fixture.bin"};
    const status = lib.run(&args, &reader, &stdout.writer, &stderr.writer);
    try std.testing.expectEqual(@as(u8, 0), status);
    try std.testing.expect(reader.called);
    try std.testing.expectEqualStrings("bytes=5\nfnv1a64=a430d84680aabd0b\n", stdout.written());
    try std.testing.expectEqual(@as(usize, 0), stderr.written().len);
}
