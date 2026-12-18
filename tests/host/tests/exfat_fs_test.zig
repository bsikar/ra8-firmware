//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone host test for fw_fs exFAT read, the leading-slash open
//! regression, and the exFAT write path (create / multi-cluster write +
//! read-back / rename / unlink).
//! Ported from `tests/host/src/exfat_fs_test.c`.

const std = @import("std");
const c = @import("special_host_test_compat");

const k_exfat_test_block_bytes: u32 = 512;
const k_exfat_names_cap: usize = 1024;
const k_exfat_read_chunk: usize = 128;
const k_exfat_name_cap: usize = 64;
const k_exfat_pattern_stride: u32 = 31;
const k_exfat_pattern_bias: u32 = 7;
const k_mc_payload_bytes: u32 = 12425;

const s_expect = "Hello exFAT from the ra_fs standalone test 1234567890\n";

var s_img: []u8 = &.{};
var s_blocks: u32 = 0;
var s_found_hello: bool = false;
var s_names_len: usize = 0;
var s_names: [k_exfat_names_cap]u8 = @splat(0);

fn beRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    const off: usize = @intCast(lba * k_exfat_test_block_bytes);
    const len: usize = @intCast(count * k_exfat_test_block_bytes);
    @memcpy(buf[0..len], s_img[off .. off + len]);
    return c.k_ra8_ok;
}

fn beWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: [*c]const u8) callconv(.c) c.ra8_err_t {
    _ = ctx;
    const off: usize = @intCast(lba * k_exfat_test_block_bytes);
    const len: usize = @intCast(count * k_exfat_test_block_bytes);
    @memcpy(s_img[off .. off + len], buf[0..len]);
    return c.k_ra8_ok;
}

fn beCap(ctx: ?*anyopaque, bc: [*c]u64, bs: [*c]u32) callconv(.c) c.ra8_err_t {
    _ = ctx;
    bc.* = s_blocks;
    bs.* = k_exfat_test_block_bytes;
    return c.k_ra8_ok;
}

fn onEntry(name: [*c]const u8, attr: u8, size: u64, ctx: ?*anyopaque) callconv(.c) void {
    _ = attr;
    _ = size;
    _ = ctx;
    const slice = std.mem.span(name);
    if (std.mem.eql(u8, slice, "HELLO.TXT")) {
        s_found_hello = true;
    }
    const room = s_names.len - s_names_len;
    if (slice.len + 1 < room) {
        @memcpy(s_names[s_names_len .. s_names_len + slice.len], slice);
        s_names_len += slice.len;
        s_names[s_names_len] = '|';
        s_names_len += 1;
        s_names[s_names_len] = 0;
    }
}

fn namePresent(mnt: *c.ra8_fs_mount_t, name: []const u8) bool {
    s_names_len = 0;
    s_names[0] = 0;
    _ = c.ra8_fs_listdir(mnt, "/", onEntry, null);
    var needle_buf: [k_exfat_name_cap]u8 = @splat(0);
    if (name.len + 1 > needle_buf.len) return false;
    @memcpy(needle_buf[0..name.len], name);
    needle_buf[name.len] = '|';
    return std.mem.indexOf(u8, s_names[0..s_names_len], needle_buf[0 .. name.len + 1]) != null;
}

fn loadFixtureFromPath(path: [*:0]const u8) ![]u8 {
    const probe = c.internal_test_file_read(path, null, 0, null, 0);
    if (probe.status != c.k_ra8_test_file_capacity or probe.required == 0) {
        return error.FixtureLoadFailed;
    }
    const img = try std.testing.allocator.alloc(u8, probe.required);
    errdefer std.testing.allocator.free(img);
    const staging = try std.testing.allocator.alloc(u8, probe.required);
    defer std.testing.allocator.free(staging);

    const result = c.internal_test_file_read(path, img.ptr, img.len, staging.ptr, staging.len);
    if (result.status != c.k_ra8_test_file_ok) {
        return error.FixtureShortRead;
    }
    s_img = img;
    s_blocks = @intCast(result.transferred / k_exfat_test_block_bytes);
    return img;
}

fn loadFixture() ![]u8 {
    if (c.getenv("RA8_EXFAT_FIXTURE")) |env_path| {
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
                s_img = res.stdout;
                s_blocks = @intCast(res.stdout.len / k_exfat_test_block_bytes);
                return res.stdout;
            },
            else => {},
        }
        std.testing.allocator.free(res.stdout);
    }
    return loadFixtureFromPath("exfat_small.img");
}

fn checkOpenReadsHello(mnt: *c.ra8_fs_mount_t, path: [*:0]const u8) !void {
    var fp: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mnt, path, c.k_ra8_fs_mode_read, &fp));
    var buf: [k_exfat_read_chunk]u8 = @splat(0);
    var got: u32 = 0;
    const e = c.ra8_fs_read(fp.?, &buf, buf.len - 1, &got);
    _ = c.ra8_fs_close(fp.?);
    try std.testing.expectEqual(c.k_ra8_ok, e);
    try std.testing.expectEqual(@as(u32, @intCast(s_expect.len)), got);
    try std.testing.expectEqualStrings(s_expect, buf[0..s_expect.len]);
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
        s_img = &.{};
        s_blocks = 0;
    }

    s_found_hello = false;
    s_names_len = 0;
    s_names[0] = 0;

    const be: c.ra8_fs_backend_t = .{
        .read_block = beRead,
        .write_block = beWrite,
        .get_capacity = beCap,
        .erase_blocks = null,
        .ctx = null,
    };
    var mnt_opt: ?*c.ra8_fs_mount_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_mount(&be, &mnt_opt));
    try std.testing.expect(mnt_opt != null);
    const mnt = mnt_opt.?;
    try std.testing.expectEqual(c.k_ra8_fs_type_exfat, mnt.type);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_listdir(mnt, "/", onEntry, null));
    try std.testing.expect(s_found_hello);

    // A leading slash must resolve on exFAT just like it does on FAT.
    try checkOpenReadsHello(mnt, "/HELLO.TXT");
    try checkOpenReadsHello(mnt, "HELLO.TXT");

    // Negative: a missing file still reports not-found.
    var nf: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.ra8_fs_open(mnt, "/NOPE.TXT", c.k_ra8_fs_mode_read, &nf),
    );

    // Stat paths: directory, ordinary file, missing name, volume root.
    var dir = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mnt, "/.fseventsd", &dir));
    try std.testing.expect(dir.is_directory);
    try std.testing.expectEqual(@as(u32, 0), dir.size_bytes);
    try std.testing.expect((dir.attr & @as(u8, c.k_ra8_fs_attr_directory)) != 0);
    try std.testing.expect((dir.attr & @as(u8, c.k_ra8_fs_attr_hidden)) != 0);

    var file = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mnt, "/HELLO.TXT", &file));
    try std.testing.expect(!file.is_directory);
    try std.testing.expectEqual(@as(u32, @intCast(s_expect.len)), file.size_bytes);

    var gone = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_err_not_found, c.ra8_fs_stat(mnt, "/NOPE.TXT", &gone));

    var root = std.mem.zeroes(c.ra8_fs_stat_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_stat(mnt, "/", &root));
    try std.testing.expect(root.is_directory);

    // Single-cluster write/create/rename/unlink round-trip, all with leading slashes.
    const data = "exFAT write-path payload 0123456789ABCDEF";
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fs_write_file(mnt, "/W83.TXT", data.ptr, @intCast(data.len)),
    );
    try std.testing.expect(namePresent(mnt, "W83.TXT"));

    var fp: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mnt, "/W83.TXT", c.k_ra8_fs_mode_read, &fp));
    var buf: [k_exfat_name_cap]u8 = @splat(0);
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
    var big: [k_mc_payload_bytes]u8 = undefined;
    var back: [k_mc_payload_bytes]u8 = @splat(0);
    for (0..k_mc_payload_bytes) |i| {
        big[i] = @truncate(((@as(u32, @intCast(i)) * k_exfat_pattern_stride) + k_exfat_pattern_bias) & 0xFF);
    }

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fs_write_file(mnt, "/BIG.BIN", &big, k_mc_payload_bytes),
    );
    try std.testing.expect(namePresent(mnt, "BIG.BIN"));

    var big_fp: ?*c.ra8_fs_file_t = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fs_open(mnt, "/BIG.BIN", c.k_ra8_fs_mode_read, &big_fp));
    var total: u32 = 0;
    var mc_err: c.ra8_err_t = c.k_ra8_ok;
    while (total < k_mc_payload_bytes) {
        var mc_got: u32 = 0;
        mc_err = c.ra8_fs_read(big_fp.?, &back[total], k_mc_payload_bytes - total, &mc_got);
        if (mc_err != c.k_ra8_ok or mc_got == 0) break;
        total += mc_got;
    }
    _ = c.ra8_fs_close(big_fp.?);
    try std.testing.expectEqual(c.k_ra8_ok, mc_err);
    try std.testing.expectEqual(k_mc_payload_bytes, total);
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
