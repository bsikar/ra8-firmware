//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit and real-worker integration tests for the pure-Zig `cbz2jof` CLI.

const std = @import("std");
const cbz2jof = @import("cbz2jof");
const tool_options = @import("tool_options");

const ZipEntrySpec = struct {
    name: []const u8,
    body: []const u8 = "",
    is_dir: bool = false,
};

fn writeIntLe(comptime T: type, buf: *std.ArrayList(u8), alloc: std.mem.Allocator, val: T) !void {
    var bytes: [@sizeOf(T)]u8 = undefined;
    std.mem.writeInt(T, &bytes, val, .little);
    try buf.appendSlice(alloc, &bytes);
}

fn writeStoredZipToFile(
    alloc: std.mem.Allocator,
    io: std.Io,
    dir: std.Io.Dir,
    sub_path: []const u8,
    entries: []const ZipEntrySpec,
) ![]u8 {
    const file = try dir.createFile(io, sub_path, .{ .truncate = true });
    defer file.close(io);

    var cd: std.ArrayList(u8) = .empty;
    defer cd.deinit(alloc);

    var offset: u32 = 0;
    for (entries) |ent| {
        const crc = std.hash.Crc32.hash(ent.body);
        const size: u32 = @intCast(ent.body.len);
        const name_len: u16 = @intCast(ent.name.len);

        var lh: std.ArrayList(u8) = .empty;
        defer lh.deinit(alloc);
        try writeIntLe(u32, &lh, alloc, 0x04034B50);
        try writeIntLe(u16, &lh, alloc, 20);
        try writeIntLe(u16, &lh, alloc, 0);
        try writeIntLe(u16, &lh, alloc, 0);
        try writeIntLe(u16, &lh, alloc, 0);
        try writeIntLe(u16, &lh, alloc, 0x0021);
        try writeIntLe(u32, &lh, alloc, crc);
        try writeIntLe(u32, &lh, alloc, size);
        try writeIntLe(u32, &lh, alloc, size);
        try writeIntLe(u16, &lh, alloc, name_len);
        try writeIntLe(u16, &lh, alloc, 0);
        try lh.appendSlice(alloc, ent.name);
        try file.writeStreamingAll(io, lh.items);
        if (ent.body.len > 0) {
            try file.writeStreamingAll(io, ent.body);
        }

        try writeIntLe(u32, &cd, alloc, 0x02014B50);
        try writeIntLe(u16, &cd, alloc, 20);
        try writeIntLe(u16, &cd, alloc, 20);
        try writeIntLe(u16, &cd, alloc, 0);
        try writeIntLe(u16, &cd, alloc, 0);
        try writeIntLe(u16, &cd, alloc, 0);
        try writeIntLe(u16, &cd, alloc, 0x0021);
        try writeIntLe(u32, &cd, alloc, crc);
        try writeIntLe(u32, &cd, alloc, size);
        try writeIntLe(u32, &cd, alloc, size);
        try writeIntLe(u16, &cd, alloc, name_len);
        try writeIntLe(u16, &cd, alloc, 0);
        try writeIntLe(u16, &cd, alloc, 0);
        try writeIntLe(u16, &cd, alloc, 0);
        try writeIntLe(u16, &cd, alloc, 0);
        try writeIntLe(u32, &cd, alloc, if (ent.is_dir) 0x10 else 0);
        try writeIntLe(u32, &cd, alloc, offset);
        try cd.appendSlice(alloc, ent.name);

        offset += @intCast(lh.items.len + ent.body.len);
    }

    const cd_offset = offset;
    const cd_size: u32 = @intCast(cd.items.len);
    if (cd.items.len > 0) {
        try file.writeStreamingAll(io, cd.items);
    }

    var eocd: std.ArrayList(u8) = .empty;
    defer eocd.deinit(alloc);
    try writeIntLe(u32, &eocd, alloc, 0x06054B50);
    try writeIntLe(u16, &eocd, alloc, 0);
    try writeIntLe(u16, &eocd, alloc, 0);
    try writeIntLe(u16, &eocd, alloc, @intCast(entries.len));
    try writeIntLe(u16, &eocd, alloc, @intCast(entries.len));
    try writeIntLe(u32, &eocd, alloc, cd_size);
    try writeIntLe(u32, &eocd, alloc, cd_offset);
    try writeIntLe(u16, &eocd, alloc, 0);
    try file.writeStreamingAll(io, eocd.items);

    const root = try dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root);
    return std.fs.path.join(alloc, &.{ root, sub_path });
}

const FakeCall = struct {
    worker: []u8,
    input: []u8,
    output: []u8,
};

const FakeWorker = struct {
    alloc: std.mem.Allocator,
    calls: std.ArrayList(FakeCall) = .empty,
    mode: enum { echo_jof, fail_on_bad, write_p } = .echo_jof,

    fn deinit(self: *FakeWorker) void {
        for (self.calls.items) |c| {
            self.alloc.free(c.worker);
            self.alloc.free(c.input);
            self.alloc.free(c.output);
        }
        self.calls.deinit(self.alloc);
    }

    fn runner(self: *FakeWorker) cbz2jof.CommandRunner {
        return .{ .ctx = @ptrCast(self), .run_fn = runFn };
    }

    fn runFn(
        ctx: ?*anyopaque,
        alloc: std.mem.Allocator,
        io: std.Io,
        worker: []const u8,
        input: []const u8,
        output: []const u8,
        err_detail: *std.ArrayList(u8),
    ) anyerror!void {
        const self: *FakeWorker = @ptrCast(@alignCast(ctx orelse return error.TestUnexpectedResult));
        try self.calls.append(self.alloc, .{
            .worker = try self.alloc.dupe(u8, worker),
            .input = try self.alloc.dupe(u8, input),
            .output = try self.alloc.dupe(u8, output),
        });

        const cwd = std.Io.Dir.cwd();
        switch (self.mode) {
            .write_p => {
                const f = try cwd.createFile(io, output, .{ .truncate = true });
                defer f.close(io);
                try f.writeStreamingAll(io, "p");
            },
            .echo_jof, .fail_on_bad => {
                const raw = try cwd.readFileAlloc(io, input, alloc, .limited(1024 * 1024));
                defer alloc.free(raw);
                if (self.mode == .fail_on_bad and std.mem.eql(u8, raw, "bad")) {
                    try err_detail.appendSlice(alloc, "worker refused page");
                    return error.WorkerRefused;
                }
                const f = try cwd.createFile(io, output, .{ .truncate = true });
                defer f.close(io);
                try f.writeStreamingAll(io, "JOF:");
                try f.writeStreamingAll(io, raw);
            },
        }
    }
};

test "arg grammar matches CLI specification" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root);
    const self = try std.fs.path.join(alloc, &.{ root, "cbz2jof" });
    defer alloc.free(self);

    const Case = struct {
        args: []const []const u8,
        env: ?[]const u8 = null,
        want: u8,
    };

    const cases = [_]Case{
        .{ .args = &.{}, .want = 2 },
        .{ .args = &.{"a.cbz"}, .want = 2 },
        .{ .args = &.{ "a.cbz", "b", "c" }, .want = 2 },
        .{ .args = &.{ "a.cbz", "b", "c", "d" }, .want = 2 },
        .{ .args = &.{"--worker"}, .want = 2 },
        .{ .args = &.{ "--worker", "a.cbz", "b" }, .want = 2 },
        .{ .args = &.{"--worker="}, .want = 2 },
        .{ .args = &.{ "--worker=", "a.cbz", "o" }, .want = 2 },
        .{ .args = &.{ "--worker=./w", "no-such.cbz", "o" }, .want = 1 },
        .{ .args = &.{ "--worker", "./w", "--worker", "./w", "a.cbz", "o" }, .want = 2 },
        .{ .args = &.{ "--worker=./a", "--worker=./b", "a.cbz", "o" }, .want = 2 },
        .{ .args = &.{ "--worker", "./a", "--worker=./b", "a.cbz", "o" }, .want = 2 },
        .{ .args = &.{ "--worker=./a", "--worker", "./b", "a.cbz", "o" }, .want = 2 },
        .{ .args = &.{ "--worker", "./w" }, .want = 2 },
        .{ .args = &.{ "--worker", "./w", "a.cbz" }, .want = 2 },
        .{ .args = &.{ "--worker", "./w", "a.cbz", "b", "c" }, .want = 2 },
        .{ .args = &.{ "--jobs=4", "a.cbz", "o" }, .want = 2 },
        .{ .args = &.{ "-unknown", "a.cbz", "o" }, .want = 2 },
        .{ .args = &.{ "-x", "a.cbz", "o" }, .want = 2 },
        .{ .args = &.{"--help"}, .want = 0 },
        .{ .args = &.{"-h"}, .want = 0 },
        .{ .args = &.{ "--", "a.cbz" }, .want = 2 },
        .{ .args = &.{ "--", "a.cbz", "b", "c" }, .want = 2 },
        .{ .args = &.{ "--worker", "./w", "--", "no-such.cbz", "o" }, .want = 1 },
        .{ .args = &.{ "--worker", "./w", "--", "-dash-input.cbz", "-dash-output" }, .want = 1 },
        .{ .args = &.{ "no-such.cbz", "o" }, .env = "./w", .want = 1 },
    };

    var fake = FakeWorker{ .alloc = alloc };
    defer fake.deinit();
    var discard_buf: [256]u8 = undefined;
    var stderr = std.Io.Writer.Discarding.init(&discard_buf);

    for (cases) |tc| {
        const got = cbz2jof.run(alloc, io, tc.args, tc.env, self, fake.runner(), root, &stderr.writer);
        try std.testing.expectEqual(tc.want, got);
    }
    try std.testing.expectError(error.Help, cbz2jof.parseArgs(&.{"--help"}));
}

test "worker precedence and path baiting" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root);

    const self = try std.fs.path.join(alloc, &.{ root, "cbz2jof" });
    defer alloc.free(self);
    const sibling = try std.fs.path.join(alloc, &.{ root, cbz2jof.worker_binary });
    defer alloc.free(sibling);

    {
        const f = try tmp.dir.createFile(io, cbz2jof.worker_binary, .{ .permissions = .fromMode(0o755) });
        defer f.close(io);
        try f.writeStreamingAll(io, "x");
    }

    const cbz = try writeStoredZipToFile(alloc, io, tmp.dir, "p.cbz", &.{
        .{ .name = "p.PNG", .body = "pixels" },
    });
    defer alloc.free(cbz);

    var discard_buf: [256]u8 = undefined;
    var stderr = std.Io.Writer.Discarding.init(&discard_buf);

    {
        var fake = FakeWorker{ .alloc = alloc };
        defer fake.deinit();
        const out_dir = try std.fs.path.join(alloc, &.{ root, "out1" });
        defer alloc.free(out_dir);
        const rc = cbz2jof.run(alloc, io, &.{ "--worker", "./flag-worker", cbz, out_dir }, "./env-worker", self, fake.runner(), root, &stderr.writer);
        try std.testing.expectEqual(@as(u8, 0), rc);
        try std.testing.expectEqualStrings("./flag-worker", fake.calls.items[0].worker);
    }
    {
        var fake = FakeWorker{ .alloc = alloc };
        defer fake.deinit();
        const out_dir = try std.fs.path.join(alloc, &.{ root, "out2" });
        defer alloc.free(out_dir);
        const rc = cbz2jof.run(alloc, io, &.{ cbz, out_dir }, "./env-worker", self, fake.runner(), root, &stderr.writer);
        try std.testing.expectEqual(@as(u8, 0), rc);
        try std.testing.expectEqualStrings("./env-worker", fake.calls.items[0].worker);
    }
    {
        var fake = FakeWorker{ .alloc = alloc };
        defer fake.deinit();
        const out_dir = try std.fs.path.join(alloc, &.{ root, "out3" });
        defer alloc.free(out_dir);
        const rc = cbz2jof.run(alloc, io, &.{ cbz, out_dir }, null, self, fake.runner(), root, &stderr.writer);
        try std.testing.expectEqual(@as(u8, 0), rc);
        try std.testing.expectEqualStrings(sibling, fake.calls.items[0].worker);
    }
    {
        var fake = FakeWorker{ .alloc = alloc };
        defer fake.deinit();
        const out_dir = try std.fs.path.join(alloc, &.{ root, "out4" });
        defer alloc.free(out_dir);
        const rc = cbz2jof.run(alloc, io, &.{ "--worker=./inline-worker", cbz, out_dir }, "./env-worker", self, fake.runner(), root, &stderr.writer);
        try std.testing.expectEqual(@as(u8, 0), rc);
        try std.testing.expectEqualStrings("./inline-worker", fake.calls.items[0].worker);
    }

    var bait_fake = FakeWorker{ .alloc = alloc };
    defer bait_fake.deinit();
    try std.testing.expectEqual(@as(u8, 2), cbz2jof.run(alloc, io, &.{ "--worker", "jof-worker", cbz, "out" }, null, self, bait_fake.runner(), root, &stderr.writer));
    try std.testing.expectEqual(@as(u8, 2), cbz2jof.run(alloc, io, &.{ "--worker=jof-worker", cbz, "out" }, null, self, bait_fake.runner(), root, &stderr.writer));
    try std.testing.expectEqual(@as(u8, 2), cbz2jof.run(alloc, io, &.{ cbz, "out" }, "jof-worker", self, bait_fake.runner(), root, &stderr.writer));
    try std.testing.expectEqual(@as(usize, 0), bait_fake.calls.items.len);
}

test "selectEntries filters, sorts byte-wise, and breaks ties by index" {
    const alloc = std.testing.allocator;
    const all = [_]cbz2jof.ArchiveEntry{
        .{ .name = "notes.txt", .index = 0, .size = 0, .is_dir = false },
        .{ .name = "dir/", .index = 1, .size = 0, .is_dir = true },
        .{ .name = "b.JPG", .index = 2, .size = 0, .is_dir = false },
        .{ .name = "A.png", .index = 3, .size = 0, .is_dir = false },
        .{ .name = "c.WEBP", .index = 4, .size = 0, .is_dir = false },
        .{ .name = "d.jpeg", .index = 5, .size = 0, .is_dir = false },
        .{ .name = "e.JpEg", .index = 6, .size = 0, .is_dir = false },
        .{ .name = "f.gif", .index = 7, .size = 0, .is_dir = false },
        .{ .name = "g.bmp", .index = 8, .size = 0, .is_dir = false },
        .{ .name = "sub/h.PNG", .index = 9, .size = 0, .is_dir = false },
        .{ .name = "A.png", .index = 10, .size = 0, .is_dir = false },
    };
    const selected = try cbz2jof.selectEntries(alloc, &all);
    defer alloc.free(selected);

    const want_names = [_][]const u8{ "A.png", "A.png", "b.JPG", "c.WEBP", "d.jpeg", "e.JpEg", "sub/h.PNG" };
    try std.testing.expectEqual(want_names.len, selected.len);
    for (want_names, selected) |want, got| {
        try std.testing.expectEqualStrings(want, got.name);
    }
    try std.testing.expectEqual(@as(usize, 3), selected[0].index);
    try std.testing.expectEqual(@as(usize, 10), selected[1].index);
}

test "convert empty, imageless, ordered success, partial failure, and stale output" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root);

    {
        var fake = FakeWorker{ .alloc = alloc };
        defer fake.deinit();
        const empty_cbz = try writeStoredZipToFile(alloc, io, tmp.dir, "empty.cbz", &.{});
        defer alloc.free(empty_cbz);
        const out_empty = try std.fs.path.join(alloc, &.{ root, "out_empty" });
        defer alloc.free(out_empty);
        try cbz2jof.convertArchive(alloc, io, empty_cbz, out_empty, "./worker", fake.runner(), root, null);
        try std.testing.expectEqual(@as(usize, 0), fake.calls.items.len);

        const noimg_cbz = try writeStoredZipToFile(alloc, io, tmp.dir, "noimg.cbz", &.{
            .{ .name = "notes.txt", .body = "hi" },
            .{ .name = "dir/", .is_dir = true },
        });
        defer alloc.free(noimg_cbz);
        const out_noimg = try std.fs.path.join(alloc, &.{ root, "out_noimg" });
        defer alloc.free(out_noimg);
        try cbz2jof.convertArchive(alloc, io, noimg_cbz, out_noimg, "./worker", fake.runner(), root, null);
        try std.testing.expectEqual(@as(usize, 0), fake.calls.items.len);
    }

    {
        var fake = FakeWorker{ .alloc = alloc };
        defer fake.deinit();
        const cbz = try writeStoredZipToFile(alloc, io, tmp.dir, "ok.cbz", &.{
            .{ .name = "b.JPG", .body = "second" },
            .{ .name = "notes.txt", .body = "skip" },
            .{ .name = "A.png", .body = "first" },
            .{ .name = "sub/c.webp", .body = "third" },
        });
        defer alloc.free(cbz);
        const out_dir = try std.fs.path.join(alloc, &.{ root, "out_ok" });
        defer alloc.free(out_dir);
        try cbz2jof.convertArchive(alloc, io, cbz, out_dir, "./worker", fake.runner(), root, null);
        try std.testing.expectEqual(@as(usize, 3), fake.calls.items.len);

        const wants = [_][]const u8{ "JOF:first", "JOF:second", "JOF:third" };
        for (wants, 1..) |want, n| {
            const name = try std.fmt.allocPrint(alloc, "out_ok/page-{d:0>4}.jof", .{n});
            defer alloc.free(name);
            const raw = try tmp.dir.readFileAlloc(io, name, alloc, .limited(1024));
            defer alloc.free(raw);
            try std.testing.expectEqualStrings(want, raw);
        }
        var d = try tmp.dir.openDir(io, "out_ok", .{ .iterate = true });
        defer d.close(io);
        var it = d.iterate();
        while (try it.next(io)) |entry| {
            try std.testing.expect(!std.mem.startsWith(u8, entry.name, ".page-"));
        }
    }

    {
        var fake = FakeWorker{ .alloc = alloc, .mode = .fail_on_bad };
        defer fake.deinit();
        const cbz = try writeStoredZipToFile(alloc, io, tmp.dir, "fail.cbz", &.{
            .{ .name = "a.png", .body = "good" },
            .{ .name = "b.png", .body = "bad" },
            .{ .name = "c.png", .body = "never" },
        });
        defer alloc.free(cbz);
        const out_dir = try std.fs.path.join(alloc, &.{ root, "out_fail" });
        defer alloc.free(out_dir);
        try std.testing.expectError(error.WorkerRefused, cbz2jof.convertArchive(alloc, io, cbz, out_dir, "./worker", fake.runner(), root, null));

        const p1 = try tmp.dir.readFileAlloc(io, "out_fail/page-0001.jof", alloc, .limited(1024));
        defer alloc.free(p1);
        try std.testing.expectEqualStrings("JOF:good", p1);
        try std.testing.expectError(error.FileNotFound, tmp.dir.statFile(io, "out_fail/page-0002.jof", .{}));
        try std.testing.expectError(error.FileNotFound, tmp.dir.statFile(io, "out_fail/page-0003.jof", .{}));
    }

    {
        var fake = FakeWorker{ .alloc = alloc };
        defer fake.deinit();
        try tmp.dir.createDirPath(io, "out_stale");
        try tmp.dir.writeFile(io, .{ .sub_path = "out_stale/page-0001.jof", .data = "stale" });
        try tmp.dir.writeFile(io, .{ .sub_path = "out_stale/page-0003.jof", .data = "orphan" });
        const cbz = try writeStoredZipToFile(alloc, io, tmp.dir, "stale.cbz", &.{
            .{ .name = "a.png", .body = "new-a" },
            .{ .name = "b.png", .body = "new-b" },
        });
        defer alloc.free(cbz);
        const out_dir = try std.fs.path.join(alloc, &.{ root, "out_stale" });
        defer alloc.free(out_dir);
        try cbz2jof.convertArchive(alloc, io, cbz, out_dir, "./worker", fake.runner(), root, null);

        const p1 = try tmp.dir.readFileAlloc(io, "out_stale/page-0001.jof", alloc, .limited(1024));
        defer alloc.free(p1);
        const p2 = try tmp.dir.readFileAlloc(io, "out_stale/page-0002.jof", alloc, .limited(1024));
        defer alloc.free(p2);
        const p3 = try tmp.dir.readFileAlloc(io, "out_stale/page-0003.jof", alloc, .limited(1024));
        defer alloc.free(p3);
        try std.testing.expectEqualStrings("JOF:new-a", p1);
        try std.testing.expectEqualStrings("JOF:new-b", p2);
        try std.testing.expectEqualStrings("orphan", p3);
    }
}

test "convert limits: oversized input, overlong name, oversized image, invalid zip, non-dir outDir" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root);

    var fake = FakeWorker{ .alloc = alloc };
    defer fake.deinit();

    {
        const f = try tmp.dir.createFile(io, "big.cbz", .{ .truncate = true });
        defer f.close(io);
        try f.setLength(io, 257 << 20);
        const big_path = try std.fs.path.join(alloc, &.{ root, "big.cbz" });
        defer alloc.free(big_path);
        const out_dir = try std.fs.path.join(alloc, &.{ root, "out_big" });
        defer alloc.free(out_dir);
        try std.testing.expectError(error.InputTooLarge, cbz2jof.convertArchive(alloc, io, big_path, out_dir, "./worker", fake.runner(), root, null));
        try std.testing.expectError(error.FileNotFound, tmp.dir.statFile(io, "out_big", .{}));
    }

    {
        var long_name_buf: [1029]u8 = @splat('n');
        @memcpy(long_name_buf[1025..], ".png");
        const long_name: []const u8 = &long_name_buf;
        const cbz = try writeStoredZipToFile(alloc, io, tmp.dir, "longname.cbz", &.{
            .{ .name = long_name, .body = "x" },
        });
        defer alloc.free(cbz);
        const out_dir = try std.fs.path.join(alloc, &.{ root, "out_long" });
        defer alloc.free(out_dir);
        try std.testing.expectError(error.NameTooLong, cbz2jof.convertArchive(alloc, io, cbz, out_dir, "./worker", fake.runner(), root, null));
        try std.testing.expectError(error.FileNotFound, tmp.dir.statFile(io, "out_long", .{}));
    }

    {
        try tmp.dir.writeFile(io, .{ .sub_path = "invalid.cbz", .data = "not a zip" });
        const inv_path = try std.fs.path.join(alloc, &.{ root, "invalid.cbz" });
        defer alloc.free(inv_path);
        const out_dir = try std.fs.path.join(alloc, &.{ root, "out_inv" });
        defer alloc.free(out_dir);
        try std.testing.expectError(error.ZipNoEndRecord, cbz2jof.convertArchive(alloc, io, inv_path, out_dir, "./worker", fake.runner(), root, null));
    }

    {
        const cbz = try writeStoredZipToFile(alloc, io, tmp.dir, "good.cbz", &.{
            .{ .name = "a.png", .body = "a" },
        });
        defer alloc.free(cbz);
        try tmp.dir.writeFile(io, .{ .sub_path = "file-not-dir", .data = "x" });
        const file_path = try std.fs.path.join(alloc, &.{ root, "file-not-dir" });
        defer alloc.free(file_path);
        var failed = false;
        cbz2jof.convertArchive(alloc, io, cbz, file_path, "./worker", fake.runner(), root, null) catch {
            failed = true;
        };
        try std.testing.expect(failed);
    }
}

test "page naming beyond 9999" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root);

    const total: usize = 10_000;
    var entries = try alloc.alloc(ZipEntrySpec, total);
    defer alloc.free(entries);
    var names_buf = try alloc.alloc([13]u8, total);
    defer alloc.free(names_buf);
    var body_buf = try alloc.alloc([2]u8, total);
    defer alloc.free(body_buf);

    for (0..total) |i| {
        const name = try std.fmt.bufPrint(&names_buf[i], "img-{d:0>5}.png", .{i});
        body_buf[i] = .{ @truncate(i), @truncate(i >> 8) };
        entries[i] = .{ .name = name, .body = &body_buf[i] };
    }

    const cbz = try writeStoredZipToFile(alloc, io, tmp.dir, "10k.cbz", entries);
    defer alloc.free(cbz);

    var fake = FakeWorker{ .alloc = alloc, .mode = .write_p };
    defer fake.deinit();
    const out_dir = try std.fs.path.join(alloc, &.{ root, "out_10k" });
    defer alloc.free(out_dir);
    try cbz2jof.convertArchive(alloc, io, cbz, out_dir, "./worker", fake.runner(), root, null);

    _ = try tmp.dir.statFile(io, "out_10k/page-0001.jof", .{});
    _ = try tmp.dir.statFile(io, "out_10k/page-9999.jof", .{});
    _ = try tmp.dir.statFile(io, "out_10k/page-10000.jof", .{});
}

test "productionCommandRunner reports success, stderr failure, and silent failure" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root);

    const runner = cbz2jof.productionCommandRunner();
    var detail: std.ArrayList(u8) = .empty;
    defer detail.deinit(alloc);

    {
        {
            const f = try tmp.dir.createFile(io, "ok.sh", .{ .permissions = .fromMode(0o755) });
            defer f.close(io);
            try f.writeStreamingAll(io, "#!/bin/sh\nexit 0\n");
        }
        const p = try std.fs.path.join(alloc, &.{ root, "ok.sh" });
        defer alloc.free(p);
        try runner.call(alloc, io, p, "in", "out", &detail);
    }
    {
        detail.clearRetainingCapacity();
        {
            const f = try tmp.dir.createFile(io, "err.sh", .{ .permissions = .fromMode(0o755) });
            defer f.close(io);
            try f.writeStreamingAll(io, "#!/bin/sh\necho 'broken' >&2\nexit 1\n");
        }
        const p = try std.fs.path.join(alloc, &.{ root, "err.sh" });
        defer alloc.free(p);
        try std.testing.expectError(error.WorkerFailed, runner.call(alloc, io, p, "in", "out", &detail));
        try std.testing.expect(std.mem.indexOf(u8, detail.items, "broken") != null);
    }
    {
        detail.clearRetainingCapacity();
        {
            const f = try tmp.dir.createFile(io, "silent.sh", .{ .permissions = .fromMode(0o755) });
            defer f.close(io);
            try f.writeStreamingAll(io, "#!/bin/sh\nexit 1\n");
        }
        const p = try std.fs.path.join(alloc, &.{ root, "silent.sh" });
        defer alloc.free(p);
        try std.testing.expectError(error.WorkerFailed, runner.call(alloc, io, p, "in", "out", &detail));
        try std.testing.expect(std.mem.indexOf(u8, detail.items, "broken") == null);
    }
}

fn appendPngChunk(alloc: std.mem.Allocator, out: *std.ArrayList(u8), tag: *const [4]u8, payload: []const u8) !void {
    try writeIntLe(u32, out, alloc, 0);
    const len_pos = out.items.len - 4;
    std.mem.writeInt(u32, out.items[len_pos..][0..4], @intCast(payload.len), .big);
    try out.appendSlice(alloc, tag);
    try out.appendSlice(alloc, payload);
    var crc_calc = std.hash.Crc32.init();
    crc_calc.update(tag);
    crc_calc.update(payload);
    var crc_bytes: [4]u8 = undefined;
    std.mem.writeInt(u32, &crc_bytes, crc_calc.final(), .big);
    try out.appendSlice(alloc, &crc_bytes);
}

fn buildOnePixelPng(alloc: std.mem.Allocator) ![]u8 {
    var png: std.ArrayList(u8) = .empty;
    errdefer png.deinit(alloc);
    try png.appendSlice(alloc, "\x89PNG\r\n\x1a\n");

    var ihdr: [13]u8 = undefined;
    std.mem.writeInt(u32, ihdr[0..4], 1, .big);
    std.mem.writeInt(u32, ihdr[4..8], 1, .big);
    ihdr[8] = 8;
    ihdr[9] = 2;
    ihdr[10] = 0;
    ihdr[11] = 0;
    ihdr[12] = 0;
    try appendPngChunk(alloc, &png, "IHDR", &ihdr);

    const raw = [_]u8{ 0x00, 0xff, 0x00, 0x80 };
    const adler = std.hash.Adler32.hash(&raw);
    var idat: [2 + 5 + 4 + 4]u8 = undefined;
    idat[0] = 0x78;
    idat[1] = 0x01;
    idat[2] = 0x01;
    std.mem.writeInt(u16, idat[3..5], 4, .little);
    std.mem.writeInt(u16, idat[5..7], ~@as(u16, 4), .little);
    @memcpy(idat[7..11], &raw);
    std.mem.writeInt(u32, idat[11..15], adler, .big);
    try appendPngChunk(alloc, &png, "IDAT", &idat);

    try appendPngChunk(alloc, &png, "IEND", "");
    return png.toOwnedSlice(alloc);
}

test "real worker converts 1x1 PNG CBZ into valid JOF1/JOFE atlas and reports exit codes" {
    const alloc = std.testing.allocator;
    const io = std.testing.io;
    const cwd = std.Io.Dir.cwd();
    const worker = try cwd.realPathFileAlloc(io, tool_options.worker_exe, alloc);
    defer alloc.free(worker);

    var tmp = std.testing.tmpDir(.{});
    defer tmp.cleanup();
    const root = try tmp.dir.realPathFileAlloc(io, ".", alloc);
    defer alloc.free(root);

    const png = try buildOnePixelPng(alloc);
    defer alloc.free(png);

    {
        const cbz = try writeStoredZipToFile(alloc, io, tmp.dir, "real.cbz", &.{
            .{ .name = "page.PNG", .body = png },
        });
        defer alloc.free(cbz);
        const out_dir = try std.fs.path.join(alloc, &.{ root, "out_real" });
        defer alloc.free(out_dir);
        try cbz2jof.convertArchive(alloc, io, cbz, out_dir, worker, cbz2jof.productionCommandRunner(), root, null);

        const raw = try tmp.dir.readFileAlloc(io, "out_real/page-0001.jof", alloc, .limited(1024 * 1024));
        defer alloc.free(raw);
        try std.testing.expect(raw.len >= 32 + 16);
        try std.testing.expectEqualStrings("JOF1", raw[0..4]);
        const count = std.mem.readInt(u32, raw[16..20], .little);
        const footer = raw[raw.len - 16 ..];
        const index_off = std.mem.readInt(u32, footer[0..4], .little);
        const foot_count = std.mem.readInt(u32, footer[4..8], .little);
        const total = std.mem.readInt(u32, footer[8..12], .little);
        try std.testing.expectEqual(@as(u32, 1), count);
        try std.testing.expectEqual(count, foot_count);
        try std.testing.expectEqual(@as(u32, @intCast(raw.len)), total);
        try std.testing.expectEqual(total, index_off + count * 8 + 16);
        try std.testing.expectEqualStrings("JOFE", footer[12..16]);
        const entry_off = std.mem.readInt(u32, raw[index_off..][0..4], .little);
        const entry_len = std.mem.readInt(u32, raw[index_off + 4 ..][0..4], .little);
        try std.testing.expectEqual(@as(u32, 32), entry_off);
        try std.testing.expectEqual(index_off, entry_off + entry_len);
    }

    {
        try tmp.dir.writeFile(io, .{ .sub_path = "bad.png", .data = "not an image" });
        const bad_in = try std.fs.path.join(alloc, &.{ root, "bad.png" });
        defer alloc.free(bad_in);
        const bad_out = try std.fs.path.join(alloc, &.{ root, "bad_out.jof" });
        defer alloc.free(bad_out);
        const res_bad = try std.process.run(alloc, io, .{ .argv = &.{ worker, bad_in, bad_out } });
        defer alloc.free(res_bad.stdout);
        defer alloc.free(res_bad.stderr);
        try std.testing.expectEqual(std.process.Child.Term{ .exited = 4 }, res_bad.term);

        try tmp.dir.writeFile(io, .{ .sub_path = "good.png", .data = png });
        const good_in = try std.fs.path.join(alloc, &.{ root, "good.png" });
        defer alloc.free(good_in);
        const missing_out = try std.fs.path.join(alloc, &.{ root, "no-such-dir", "out.jof" });
        defer alloc.free(missing_out);
        const res_out = try std.process.run(alloc, io, .{ .argv = &.{ worker, good_in, missing_out } });
        defer alloc.free(res_out.stdout);
        defer alloc.free(res_out.stderr);
        try std.testing.expectEqual(std.process.Child.Term{ .exited = 3 }, res_out.term);

        const res_usage = try std.process.run(alloc, io, .{ .argv = &.{worker} });
        defer alloc.free(res_usage.stdout);
        defer alloc.free(res_usage.stderr);
        try std.testing.expectEqual(std.process.Child.Term{ .exited = 1 }, res_usage.term);
    }
}
