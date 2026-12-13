//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the Zig jof_worker transcode contract.

const std = @import("std");
const jof_worker = @import("jof_worker");

test "convert rejects empty paths and missing inputs without leaving output" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    try std.testing.expectEqual(jof_worker.Result.usage, jof_worker.convert(alloc, io, "", "/tmp/out.jof"));
    try std.testing.expectEqual(jof_worker.Result.input, jof_worker.convert(alloc, io, "/nonexistent_jof_in.png", "/tmp/nonexistent_jof_out.jof"));
}

test "convert rejects invalid encoded bytes and removes partial output" {
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    const root = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root);

    try tmp.dir.writeFile(io, .{ .sub_path = "bad.bin", .data = "not-an-image" });
    const in_path = try std.fs.path.join(alloc, &.{ root, "bad.bin" });
    defer alloc.free(in_path);
    const out_path = try std.fs.path.join(alloc, &.{ root, "bad.jof" });
    defer alloc.free(out_path);

    try std.testing.expectEqual(jof_worker.Result.geometry, jof_worker.convert(alloc, io, in_path, out_path));
    try std.testing.expectError(error.FileNotFound, tmp.dir.statFile(io, "bad.jof", .{}));
}
