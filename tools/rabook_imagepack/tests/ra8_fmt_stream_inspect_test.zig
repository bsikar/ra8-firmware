//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Golden and fault tests for callback-driven JOF inspection.
//! Uses bounded memory source/sink callbacks to prove exact legacy text,
//! verbose sections, insufficient workspaces, and sink failure propagation.

const std = @import("std");
const c = @import("c");

const k_test_atlas_size: usize = 68;
const k_test_tile_count: usize = 2;
const k_test_tile_bytes: usize = 2;
const k_test_payload_a: usize = 32;
const k_test_payload_b: usize = 34;
const k_test_index: usize = 36;
const k_test_footer: usize = 52;
const k_test_text_cap: usize = 1024;
const k_test_sink_fail_at: usize = 20;

const TestSource = struct {
    bytes: []const u8,
};

const TestSink = struct {
    bytes: [k_test_text_cap]u8 = @splat(0),
    len: usize = 0,
    fail_at: usize = k_test_text_cap,
};

fn putU16(bytes: []u8, value: u16) void {
    std.mem.writeInt(u16, bytes[0..2], value, .little);
}

fn putU32(bytes: []u8, value: u32) void {
    std.mem.writeInt(u32, bytes[0..4], value, .little);
}

fn buildAtlas(atlas: *[k_test_atlas_size]u8) void {
    @memset(atlas, 0);
    @memcpy(atlas[c.k_jof_ofs_magic..][0..c.k_jof_magic_len], "JOF1");
    putU16(atlas[c.k_jof_ofs_width..], 2);
    putU16(atlas[c.k_jof_ofs_height..], 2);
    putU16(atlas[c.k_jof_ofs_tile_w..], 2);
    putU16(atlas[c.k_jof_ofs_tile_h..], 1);
    atlas[c.k_jof_ofs_bpp] = 1;
    atlas[c.k_jof_ofs_codec] = c.k_jof_codec_raw;
    putU32(atlas[c.k_jof_ofs_tile_count..], k_test_tile_count);
    atlas[k_test_payload_a] = 1;
    atlas[k_test_payload_a + 1] = 2;
    atlas[k_test_payload_b] = 3;
    atlas[k_test_payload_b + 1] = 4;
    putU32(atlas[k_test_index..], k_test_payload_a);
    putU32(atlas[k_test_index + c.k_jof_idx_ofs_length ..], k_test_tile_bytes);
    putU32(atlas[k_test_index + c.k_jof_index_entry ..], k_test_payload_b);
    putU32(atlas[k_test_index + c.k_jof_index_entry + c.k_jof_idx_ofs_length ..], k_test_tile_bytes);
    putU32(atlas[k_test_footer + c.k_jof_ftr_index_off ..], k_test_index);
    putU32(atlas[k_test_footer + c.k_jof_ftr_tile_count ..], k_test_tile_count);
    putU32(atlas[k_test_footer + c.k_jof_ftr_total_size ..], k_test_atlas_size);
    @memcpy(atlas[k_test_footer + c.k_jof_ftr_magic ..][0..c.k_jof_magic_len], "JOFE");
}

fn internalRead(
    ctx: ?*anyopaque,
    offset: u64,
    bytes: [*c]u8,
    len: usize,
    got: [*c]usize,
) callconv(.c) c.ra8_err_t {
    const source: *const TestSource = @ptrCast(@alignCast(ctx.?));
    got.* = 0;
    if (offset >= source.bytes.len) return c.k_ra8_ok;
    const off: usize = @intCast(offset);
    const count = @min(source.bytes.len - off, len);
    @memcpy(bytes[0..count], source.bytes[off .. off + count]);
    got.* = count;
    return c.k_ra8_ok;
}

fn internalWrite(ctx: ?*anyopaque, bytes: [*c]const u8, len: usize) callconv(.c) c.ra8_err_t {
    const sink: *TestSink = @ptrCast(@alignCast(ctx.?));
    if (sink.len + len > sink.bytes.len or sink.len + len > sink.fail_at) {
        return c.k_ra8_fail;
    }
    @memcpy(sink.bytes[sink.len .. sink.len + len], bytes[0..len]);
    sink.len += len;
    return c.k_ra8_ok;
}

test "JOF stream inspect golden, verbose, undersized workspace, and sink fault" {
    const expected =
        "JOF atlas: 68 bytes\n" ++
        "  image      : 2 x 2 px\n" ++
        "  tile       : 2 x 1 px\n" ++
        "  grid       : 1 cols x 2 rows\n" ++
        "  bpp        : 1\n" ++
        "  codec      : 0 (raw)\n" ++
        "  tile_count : 2\n" ++
        "  index_off  : 36\n" ++
        "  total_size : 68\n" ++
        "  longstrip  : YES (tile_w == width)\n" ++
        "verdict: VALID (coverage exact, no duplicate tiles)\n";

    var atlas: [k_test_atlas_size]u8 = @splat(0);
    buildAtlas(&atlas);

    var backing: TestSource = .{ .bytes = &atlas };
    const source: c.ra8_fmt_source_t = .{
        .read_at = internalRead,
        .validate = null,
        .ctx = &backing,
        .size = atlas.len,
    };
    var records: [k_test_tile_count]c.jof_audit_record_t =
        std.mem.zeroes([k_test_tile_count]c.jof_audit_record_t);
    var tile: [k_test_tile_bytes]u8 = @splat(0);
    var workspace: c.ra8_fmt_jof_inspect_workspace_t = .{
        .records = &records,
        .record_cap = k_test_tile_count,
        .tile = &tile,
        .tile_cap = tile.len,
    };
    var sink: TestSink = .{};
    const report: c.ra8_fmt_sink_t = .{
        .write = internalWrite,
        .ctx = &sink,
    };

    // Golden non-verbose report.
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fmt_jof_inspect_stream(&source, false, &workspace, &report),
    );
    try std.testing.expectEqualStrings(expected, sink.bytes[0..sink.len]);

    // Verbose section markers.
    sink = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_fmt_jof_inspect_stream(&source, true, &workspace, &report),
    );
    try std.testing.expect(std.mem.indexOf(u8, sink.bytes[0..sink.len], "header (32 bytes at +0):") != null);
    try std.testing.expect(std.mem.indexOf(u8, sink.bytes[0..sink.len], "  tile      offset") != null);

    // Undersized tile workspace.
    workspace.tile_cap = k_test_tile_bytes - 1;
    sink = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_fmt_jof_inspect_stream(&source, false, &workspace, &report),
    );
    try std.testing.expectEqual(@as(usize, 0), sink.len);
    workspace.tile_cap = tile.len;

    // Sink failure mid-report.
    sink = .{ .fail_at = k_test_sink_fail_at };
    try std.testing.expectEqual(
        c.k_ra8_fail,
        c.ra8_fmt_jof_inspect_stream(&source, false, &workspace, &report),
    );
    try std.testing.expect(sink.len <= k_test_sink_fail_at);
}
