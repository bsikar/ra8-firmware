//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone host test for fw_fs exFAT read, the leading-slash open
//! regression, and the exFAT write path (create / multi-cluster write +
//! read-back / rename / unlink).
//! Unit tests for `exfat_fs`.

const std = @import("std");
const fs = @import("fw_fs");

const exfat_test_block_bytes: u32 = 512;
const exfat_names_cap: usize = 1024;
const exfat_read_chunk: usize = 128;
const exfat_name_cap: usize = 64;
const exfat_pattern_stride: u32 = 31;
const exfat_pattern_bias: u32 = 7;
const mc_payload_bytes: u32 = 12425;
const exfat_attr_hidden: u8 = 0x02;
const ok_code: fs.Err = 0;
const not_found_code: fs.Err = fs.toCode(error.NotFound);

const state_expect = "Hello exFAT from the ra_fs standalone test 1234567890\n";

const MemDisk = struct {
    img: []u8,
    blocks: u32,

    fn blockSlice(self: *@This(), lba: u64, count: u32, buf_len: usize) fs.Error![]u8 {
        if (count > self.blocks or lba > self.blocks - count) return error.OutOfRange;
        const off = std.math.mul(usize, @intCast(lba), exfat_test_block_bytes) catch return error.OutOfRange;
        const len = std.math.mul(usize, count, exfat_test_block_bytes) catch return error.OutOfRange;
        if (len > buf_len or off > self.img.len or len > self.img.len - off) return error.OutOfRange;
        return self.img[off..][0..len];
    }

    pub fn readBlocks(self: *@This(), lba: u64, count: u32, dst: []u8) fs.Error!void {
        const src = try self.blockSlice(lba, count, dst.len);
        @memcpy(dst[0..src.len], src);
    }

    pub fn writeBlocks(self: *@This(), lba: u64, count: u32, src: []const u8) fs.Error!void {
        const dst = try self.blockSlice(lba, count, src.len);
        @memcpy(dst, src[0..dst.len]);
    }

    pub fn getGeometry(self: *@This()) fs.Error!fs.BlockDevice.Geometry {
        return .{ .block_count = self.blocks, .block_size = exfat_test_block_bytes };
    }
};

var found_hello: bool = false;
var names_len: usize = 0;
var names: [exfat_names_cap]u8 = @splat(0);

// Note for W5C: `fw_fs.abi.ra8_fs_listdir` callback still requires C calling convention.
fn onEntry(name: [*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) void {
    _ = attr;
    _ = size;
    _ = ctx;
    const slice = std.mem.sliceTo(name, 0);
    if (std.mem.eql(u8, slice, "HELLO.TXT")) {
        found_hello = true;
    }
    const room = names.len - names_len;
    if (slice.len + 1 < room) {
        @memcpy(names[names_len .. names_len + slice.len], slice);
        names_len += slice.len;
        names[names_len] = '|';
        names_len += 1;
        names[names_len] = 0;
    }
}

fn namePresent(mnt: *fs.Mount, name: []const u8) bool {
    names_len = 0;
    names[0] = 0;
    _ = fs.abi.ra8_fs_listdir(mnt, "/", onEntry, null);
    var needle_buf: [exfat_name_cap]u8 = @splat(0);
    if (name.len + 1 > needle_buf.len) return false;
    @memcpy(needle_buf[0..name.len], name);
    needle_buf[name.len] = '|';
    return std.mem.indexOf(u8, names[0..names_len], needle_buf[0 .. name.len + 1]) != null;
}

fn loadFixtureFromPath(path: []const u8) ![]u8 {
    return std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, std.testing.allocator, .limited(32 * 1024 * 1024));
}

fn loadFixture() ![]u8 {
    if (std.testing.environ.getPosix("RA8_EXFAT_FIXTURE")) |env_path| {
        return loadFixtureFromPath(std.mem.sliceTo(env_path, 0));
    }

    const candidates = [_][]const u8{
        "fixtures/ra8_fs/exfat_small.img.gz",
        "tests/fixtures/ra8_fs/exfat_small.img.gz",
    };
    const io = std.testing.io;
    for (candidates) |gz_path| {
        const res = std.process.run(std.testing.allocator, io, .{
            .argv = &.{ "gzip", "-dc", gz_path },
            .stdout_limit = .limited(32 * 1024 * 1024),
            .stderr_limit = .limited(64 * 1024),
        }) catch continue;
        defer std.testing.allocator.free(res.stderr);
        switch (res.term) {
            .exited => |code| if (code == 0 and res.stdout.len > 0) {
                return res.stdout;
            },
            else => {},
        }
        std.testing.allocator.free(res.stdout);
    }
    return loadFixtureFromPath("exfat_small.img");
}

fn checkOpenReadsHello(mnt: *fs.Mount, path: [*:0]const u8) !void {
    var fp: ?*fs.File = null;
    try std.testing.expectEqual(ok_code, fs.open(mnt, path, fs.mode_read, &fp));
    var buf: [exfat_read_chunk]u8 = @splat(0);
    var got: u32 = 0;
    const e = fs.read(fp.?, buf[0 .. buf.len - 1], &got);
    _ = fs.close(fp.?);
    try std.testing.expectEqual(ok_code, e);
    try std.testing.expectEqual(@as(u32, @intCast(state_expect.len)), got);
    try std.testing.expectEqualStrings(state_expect, buf[0..state_expect.len]);
}

// MC/DC:
// Every decision this harness reaches -- the entry-set builders, matchers and
// the cluster-free walk -- is single-condition, so MC/DC for them collapses to
// branch coverage: each must be taken both ways, and the cases below drive the
// match / mismatch and single- / multi-cluster branches accordingly.
test "exFAT mount, listdir, leading-slash open, stat, write, multicluster, and mismatch branches" {
    const img = try loadFixture();
    defer std.testing.allocator.free(img);

    found_hello = false;
    names_len = 0;
    names[0] = 0;

    var disk: MemDisk = .{
        .img = img,
        .blocks = @intCast(img.len / exfat_test_block_bytes),
    };
    const bd = fs.BlockDevice.init(&disk);
    const be = bd.asBackend();

    var mnt_opt: ?*fs.Mount = null;
    try std.testing.expectEqual(ok_code, fs.mount(&be, &mnt_opt));
    try std.testing.expect(mnt_opt != null);
    const mnt = mnt_opt.?;
    try std.testing.expectEqual(fs.fs_type_exfat, mnt.fs_type);

    try std.testing.expectEqual(ok_code, fs.abi.ra8_fs_listdir(mnt, "/", onEntry, null));
    try std.testing.expect(found_hello);

    // A leading slash must resolve on exFAT just like it does on FAT.
    try checkOpenReadsHello(mnt, "/HELLO.TXT");
    try checkOpenReadsHello(mnt, "HELLO.TXT");

    // Negative: a missing file still reports not-found.
    var nf: ?*fs.File = null;
    try std.testing.expectEqual(
        not_found_code,
        fs.open(mnt, "/NOPE.TXT", fs.mode_read, &nf),
    );

    // Stat paths: directory, ordinary file, missing name, volume root.
    var dir: fs.Stat = .{};
    try std.testing.expectEqual(ok_code, fs.abi.ra8_fs_stat(mnt, "/.fseventsd", &dir));
    try std.testing.expect(dir.is_directory);
    try std.testing.expectEqual(@as(u64, 0), dir.size_bytes);
    try std.testing.expect((dir.attr & fs.attr_directory) != 0);
    try std.testing.expect((dir.attr & exfat_attr_hidden) != 0);

    var file: fs.Stat = .{};
    try std.testing.expectEqual(ok_code, fs.abi.ra8_fs_stat(mnt, "/HELLO.TXT", &file));
    try std.testing.expect(!file.is_directory);
    try std.testing.expectEqual(@as(u64, @intCast(state_expect.len)), file.size_bytes);

    var gone: fs.Stat = .{};
    try std.testing.expectEqual(not_found_code, fs.abi.ra8_fs_stat(mnt, "/NOPE.TXT", &gone));

    var root: fs.Stat = .{};
    try std.testing.expectEqual(ok_code, fs.abi.ra8_fs_stat(mnt, "/", &root));
    try std.testing.expect(root.is_directory);

    // Single-cluster write/create/rename/unlink round-trip, all with leading slashes.
    const data = "exFAT write-path payload 0123456789ABCDEF";
    try std.testing.expectEqual(ok_code, fs.writeFile(mnt, "/W83.TXT", data));
    try std.testing.expect(namePresent(mnt, "W83.TXT"));

    var fp: ?*fs.File = null;
    try std.testing.expectEqual(ok_code, fs.open(mnt, "/W83.TXT", fs.mode_read, &fp));
    var buf: [exfat_name_cap]u8 = @splat(0);
    var got: u32 = 0;
    const read_err = fs.read(fp.?, buf[0 .. buf.len - 1], &got);
    _ = fs.close(fp.?);
    try std.testing.expectEqual(ok_code, read_err);
    try std.testing.expectEqual(@as(u32, @intCast(data.len)), got);
    try std.testing.expectEqualStrings(data, buf[0..data.len]);

    try std.testing.expectEqual(ok_code, fs.rename(mnt, "/W83.TXT", "/W83R.TXT"));
    try std.testing.expect(namePresent(mnt, "W83R.TXT") and !namePresent(mnt, "W83.TXT"));
    try std.testing.expectEqual(ok_code, fs.unlink(mnt, "/W83R.TXT"));
    try std.testing.expect(!namePresent(mnt, "W83R.TXT"));

    // Multi-cluster exFAT write (> 3 clusters).
    var big: [mc_payload_bytes]u8 = undefined;
    var back: [mc_payload_bytes]u8 = @splat(0);
    for (0..mc_payload_bytes) |i| {
        big[i] = @truncate(((@as(u32, @intCast(i)) * exfat_pattern_stride) + exfat_pattern_bias) & 0xFF);
    }

    try std.testing.expectEqual(ok_code, fs.writeFile(mnt, "/BIG.BIN", &big));
    try std.testing.expect(namePresent(mnt, "BIG.BIN"));

    var big_fp: ?*fs.File = null;
    try std.testing.expectEqual(ok_code, fs.open(mnt, "/BIG.BIN", fs.mode_read, &big_fp));
    var total: u32 = 0;
    var mc_err: fs.Err = ok_code;
    while (total < mc_payload_bytes) {
        var mc_got: u32 = 0;
        mc_err = fs.read(big_fp.?, back[total..mc_payload_bytes], &mc_got);
        if (mc_err != ok_code or mc_got == 0) break;
        total += mc_got;
    }
    _ = fs.close(big_fp.?);
    try std.testing.expectEqual(ok_code, mc_err);
    try std.testing.expectEqual(mc_payload_bytes, total);
    try std.testing.expectEqualSlices(u8, &big, &back);

    try std.testing.expectEqual(ok_code, fs.rename(mnt, "/BIG.BIN", "/BIG2.BIN"));
    try std.testing.expect(namePresent(mnt, "BIG2.BIN") and !namePresent(mnt, "BIG.BIN"));
    try std.testing.expectEqual(ok_code, fs.unlink(mnt, "/BIG2.BIN"));
    try std.testing.expect(!namePresent(mnt, "BIG2.BIN"));

    // Lookup mismatch branches: same-length wrong name + different-length name.
    try std.testing.expectEqual(
        not_found_code,
        fs.open(mnt, "/WORLD.TXT", fs.mode_read, &nf),
    );
    try std.testing.expectEqual(
        not_found_code,
        fs.open(mnt, "/AB.TX", fs.mode_read, &nf),
    );
}
