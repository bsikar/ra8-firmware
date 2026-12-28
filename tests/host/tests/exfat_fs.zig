//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone host test for fw_fs exFAT read, the leading-slash open
//! regression, and the exFAT write path (create / multi-cluster write +
//! read-back / rename / unlink).
//! Unit tests for `exfat_fs`.

const std = @import("std");
const c = @import("special_host_api");

const exfat_test_block_bytes: u32 = 512;
const exfat_names_cap: usize = 1024;
const exfat_read_chunk: usize = 128;
const exfat_name_cap: usize = 64;
const exfat_pattern_stride: u32 = 31;
const exfat_pattern_bias: u32 = 7;
const mc_payload_bytes: u32 = 12425;

const state_expect = "Hello exFAT from the ra_fs standalone test 1234567890\n";

var state_img: []u8 = &.{};
var blocks: u32 = 0;
var found_hello: bool = false;
var names_len: usize = 0;
var names: [exfat_names_cap]u8 = @splat(0);

fn beRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) callconv(.c) c.Ra8Err {
    _ = ctx;
    const off: usize = @intCast(lba * exfat_test_block_bytes);
    const len: usize = @intCast(count * exfat_test_block_bytes);
    @memcpy(buf.?[0..len], state_img[off .. off + len]);
    return c.k_ra8_ok;
}

fn beWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) callconv(.c) c.Ra8Err {
    _ = ctx;
    const off: usize = @intCast(lba * exfat_test_block_bytes);
    const len: usize = @intCast(count * exfat_test_block_bytes);
    @memcpy(state_img[off .. off + len], buf.?[0..len]);
    return c.k_ra8_ok;
}

fn beCap(ctx: ?*anyopaque, bc: ?*u64, bs: ?*u32) callconv(.c) c.Ra8Err {
    _ = ctx;
    bc.?.* = blocks;
    bs.?.* = exfat_test_block_bytes;
    return c.k_ra8_ok;
}

fn onEntry(name: ?[*:0]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = attr;
    _ = size;
    _ = ctx;
    const slice = std.mem.sliceTo(name.?, 0);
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

fn namePresent(mnt: *c.Ra8FsMount, name: []const u8) bool {
    names_len = 0;
    names[0] = 0;
    _ = c.ra8_fs_listdir(mnt, "/", onEntry, null);
    var needle_buf: [exfat_name_cap]u8 = @splat(0);
    if (name.len + 1 > needle_buf.len) return false;
    @memcpy(needle_buf[0..name.len], name);
    needle_buf[name.len] = '|';
    return std.mem.indexOf(u8, names[0..names_len], needle_buf[0 .. name.len + 1]) != null;
}

fn loadFixtureFromPath(path: [:0]const u8) ![]u8 {
    const probe = c.internal_test_file_read(path.ptr, null, 0, null, 0);
    if (probe.status != c.k_ra8_test_file_capacity or probe.required == 0) {
        return error.FixtureLoadFailed;
    }
    const img = try std.testing.allocator.alloc(u8, probe.required);
    errdefer std.testing.allocator.free(img);
    const staging = try std.testing.allocator.alloc(u8, probe.required);
    defer std.testing.allocator.free(staging);

    const result = c.internal_test_file_read(path.ptr, img.ptr, img.len, staging.ptr, staging.len);
    if (result.status != c.k_ra8_test_file_ok) {
        return error.FixtureShortRead;
    }
    state_img = img;
    blocks = @intCast(result.transferred / exfat_test_block_bytes);
    return img;
}

fn loadFixture() ![]u8 {
    if (std.testing.environ.getPosix("RA8_EXFAT_FIXTURE")) |env_path| {
        return loadFixtureFromPath(env_path);
    }
    if (@hasDecl(c, "RA8_EXFAT_FIXTURE")) {
        return loadFixtureFromPath(c.RA8_EXFAT_FIXTURE);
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
                state_img = res.stdout;
                blocks = @intCast(res.stdout.len / exfat_test_block_bytes);
                return res.stdout;
            },
            else => {},
        }
        std.testing.allocator.free(res.stdout);
    }
    return loadFixtureFromPath("exfat_small.img");
}

fn checkOpenReadsHello(mnt: *c.Ra8FsMount, path: [*:0]const u8) !void {
    var fp: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mnt, path, c.k_ra8_fs_mode_read, &fp));
    var buf: [exfat_read_chunk]u8 = @splat(0);
    var got: u32 = 0;
    const e = c.ra8_fs_read(fp.?, &buf, buf.len - 1, &got);
    _ = c.ra8_fs_close(fp.?);
    try std.testing.expectEqual(c.k_ra8_ok, e);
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
    defer {
        std.testing.allocator.free(img);
        state_img = &.{};
        blocks = 0;
    }

    found_hello = false;
    names_len = 0;
    names[0] = 0;

    const be: c.Ra8FsBackend = .{
        .read_block = beRead,
        .write_block = beWrite,
        .get_capacity = beCap,
        .erase_blocks = null,
        .ctx = null,
    };
    var mnt_opt: ?*c.Ra8FsMount = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &mnt_opt));
    try std.testing.expect(mnt_opt != null);
    const mnt = mnt_opt.?;
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, mnt.type);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mnt, "/", onEntry, null));
    try std.testing.expect(found_hello);

    // A leading slash must resolve on exFAT just like it does on FAT.
    try checkOpenReadsHello(mnt, "/HELLO.TXT");
    try checkOpenReadsHello(mnt, "HELLO.TXT");

    // Negative: a missing file still reports not-found.
    var nf: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.ra8_fs_open(mnt, "/NOPE.TXT", c.k_ra8_fs_mode_read, &nf),
    );

    // Stat paths: directory, ordinary file, missing name, volume root.
    var dir: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mnt, "/.fseventsd", &dir));
    try std.testing.expect(dir.is_directory);
    try std.testing.expectEqual(@as(u32, 0), dir.size_bytes);
    try std.testing.expect((dir.attr & @as(u8, c.k_ra8_fs_attr_directory)) != 0);
    try std.testing.expect((dir.attr & @as(u8, c.k_ra8_fs_attr_hidden)) != 0);

    var file: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mnt, "/HELLO.TXT", &file));
    try std.testing.expect(!file.is_directory);
    try std.testing.expectEqual(@as(u32, @intCast(state_expect.len)), file.size_bytes);

    var gone: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(mnt, "/NOPE.TXT", &gone));

    var root: c.Ra8FsStat = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mnt, "/", &root));
    try std.testing.expect(root.is_directory);

    // Single-cluster write/create/rename/unlink round-trip, all with leading slashes.
    const data = "exFAT write-path payload 0123456789ABCDEF";
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fs_write_file(mnt, "/W83.TXT", data.ptr, @intCast(data.len)),
    );
    try std.testing.expect(namePresent(mnt, "W83.TXT"));

    var fp: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mnt, "/W83.TXT", c.k_ra8_fs_mode_read, &fp));
    var buf: [exfat_name_cap]u8 = @splat(0);
    var got: u32 = 0;
    const read_err = c.ra8_fs_read(fp.?, &buf, buf.len - 1, &got);
    _ = c.ra8_fs_close(fp.?);
    try std.testing.expectEqual(c.k_ra8_ok, read_err);
    try std.testing.expectEqual(@as(u32, @intCast(data.len)), got);
    try std.testing.expectEqualStrings(data, buf[0..data.len]);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(mnt, "/W83.TXT", "/W83R.TXT"));
    try std.testing.expect(namePresent(mnt, "W83R.TXT") and !namePresent(mnt, "W83.TXT"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(mnt, "/W83R.TXT"));
    try std.testing.expect(!namePresent(mnt, "W83R.TXT"));

    // Multi-cluster exFAT write (> 3 clusters).
    var big: [mc_payload_bytes]u8 = undefined;
    var back: [mc_payload_bytes]u8 = @splat(0);
    for (0..mc_payload_bytes) |i| {
        big[i] = @truncate(((@as(u32, @intCast(i)) * exfat_pattern_stride) + exfat_pattern_bias) & 0xFF);
    }

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fs_write_file(mnt, "/BIG.BIN", &big, mc_payload_bytes),
    );
    try std.testing.expect(namePresent(mnt, "BIG.BIN"));

    var big_fp: ?*c.Ra8FsFile = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mnt, "/BIG.BIN", c.k_ra8_fs_mode_read, &big_fp));
    var total: u32 = 0;
    var mc_err: c.Ra8Err = c.k_ra8_ok;
    while (total < mc_payload_bytes) {
        var mc_got: u32 = 0;
        mc_err = c.ra8_fs_read(big_fp.?, &back[total], mc_payload_bytes - total, &mc_got);
        if (mc_err != c.k_ra8_ok or mc_got == 0) break;
        total += mc_got;
    }
    _ = c.ra8_fs_close(big_fp.?);
    try std.testing.expectEqual(c.k_ra8_ok, mc_err);
    try std.testing.expectEqual(mc_payload_bytes, total);
    try std.testing.expectEqualSlices(u8, &big, &back);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_rename(mnt, "/BIG.BIN", "/BIG2.BIN"));
    try std.testing.expect(namePresent(mnt, "BIG2.BIN") and !namePresent(mnt, "BIG.BIN"));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_unlink(mnt, "/BIG2.BIN"));
    try std.testing.expect(!namePresent(mnt, "BIG2.BIN"));

    // Lookup mismatch branches: same-length wrong name + different-length name.
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.ra8_fs_open(mnt, "/WORLD.TXT", c.k_ra8_fs_mode_read, &nf),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.ra8_fs_open(mnt, "/AB.TX", c.k_ra8_fs_mode_read, &nf),
    );
}
