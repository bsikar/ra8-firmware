//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exact-capacity and corruption tests for the portable JOF audit.

const std = @import("std");
const testing = std.testing;
const jof = @import("fw_jof");
const jt = jof.types;
const ja = jof.c_abi;

const k_test_atlas_size: usize = 68;
const k_test_tile_count: u32 = 2;
const k_test_tile_bytes: usize = 2;
const k_test_first_payload_off: u32 = 32;
const k_test_second_payload_off: u32 = 34;
const k_test_index_off: u32 = 36;
const k_test_footer_off: usize = 52;
const k_test_u16_hi_shift: u5 = 8;
const k_test_u32_b2_shift: u5 = 16;
const k_test_u32_b3_shift: u5 = 24;
const k_test_magic_bytes: usize = 4;
const k_test_record_poison: u32 = 0xA5A5A5A5;
const k_test_record_poison_byte: u8 = 0xA5;
const k_test_tile_poison_byte: u8 = 0x5A;
const k_test_deflate_atlas_size: usize = 78;
const k_test_deflate_stream: usize = 7;
const k_test_deflate_second_off: u32 = 39;
const k_test_deflate_index_off: u32 = 46;
const k_test_deflate_footer_off: usize = 62;
const k_test_deflate_scratch: usize = 258;

const k_test_geo_index_off: u32 = 32;
const k_test_geo_footer_off: usize = 40;
const k_test_geo_size: usize = 56;
const k_test_geo_tiles: u32 = 1;
const k_test_geo_dim: u16 = 1;

const k_test_geo_huge_tile: u16 = 65535;
const k_test_geo_bound_tile_w: u16 = 17920;
const k_test_geo_bound_tile_h: u16 = 53261;

const k_test_bpp_rgba: u8 = 4;
const k_test_ceiling_gap: usize = 1;
const k_test_offset_ceiling: u32 = std.math.maxInt(u32);
const k_test_reads_per_parse: u32 = 2;
const k_test_tiny_scratch: u32 = 1;

const TestStore = struct {
    bytes: [*]const u8,
    len: usize,
    fail: bool = false,
    fail_at_offset: bool = false,
    fail_offset: u64 = 0,
    calls: u32 = 0,
    fail_after: u32 = 0,
};

const TestAliasStorage = struct {
    bytes: [@max(@sizeOf(jt.jof_audit_record_t) * k_test_tile_count, @sizeOf(jt.jof_audit_result_t))]u8 align(16) = @splat(0),
};

const TestWsAliasStorage = struct {
    bytes: [@max(@sizeOf(jt.jof_audit_workspace_t), @sizeOf(jt.jof_audit_result_t))]u8 align(16) = @splat(0),
};

const TestTileAliasStorage = struct {
    bytes: [@sizeOf(jt.jof_audit_result_t)]u8 align(16) = @splat(0),
};

const TestDeflateBufs = extern struct {
    records: [k_test_tile_count]jt.jof_audit_record_t = std.mem.zeroes([k_test_tile_count]jt.jof_audit_record_t),
    pad_records: [k_test_deflate_scratch]u8 = @splat(0),
    tile: [k_test_tile_bytes]u8 = @splat(0),
    pad_tile: [k_test_deflate_scratch]u8 = @splat(0),
    scratch: [k_test_deflate_scratch]u8 = @splat(0),
};

var s_deflate_bufs: TestDeflateBufs = .{};

fn internalWriteU16(p: []u8, v: u16) void {
    p[0] = @truncate(v);
    p[1] = @truncate(v >> k_test_u16_hi_shift);
}

fn internalWriteU32(p: []u8, v: u32) void {
    p[0] = @truncate(v);
    p[1] = @truncate(v >> k_test_u16_hi_shift);
    p[2] = @truncate(v >> k_test_u32_b2_shift);
    p[3] = @truncate(v >> k_test_u32_b3_shift);
}

fn internalMakeAtlas(atlas: *[k_test_atlas_size]u8, top: *const [k_test_tile_bytes]u8, bottom: *const [k_test_tile_bytes]u8) void {
    @memset(atlas, 0);
    @memcpy(atlas[jt.k_jof_ofs_magic..][0..k_test_magic_bytes], "JOF1");
    internalWriteU16(atlas[jt.k_jof_ofs_width..][0..2], 2);
    internalWriteU16(atlas[jt.k_jof_ofs_height..][0..2], 2);
    internalWriteU16(atlas[jt.k_jof_ofs_tile_w..][0..2], 2);
    internalWriteU16(atlas[jt.k_jof_ofs_tile_h..][0..2], 1);
    atlas[jt.k_jof_ofs_bpp] = 1;
    atlas[jt.k_jof_ofs_codec] = jt.k_jof_codec_raw;
    internalWriteU32(atlas[jt.k_jof_ofs_tile_count..][0..4], k_test_tile_count);
    @memcpy(atlas[k_test_first_payload_off..][0..k_test_tile_bytes], top);
    @memcpy(atlas[k_test_second_payload_off..][0..k_test_tile_bytes], bottom);
    internalWriteU32(atlas[k_test_index_off..][0..4], k_test_first_payload_off);
    internalWriteU32(atlas[k_test_index_off + jt.k_jof_idx_ofs_length ..][0..4], k_test_tile_bytes);
    internalWriteU32(atlas[k_test_index_off + jt.k_jof_index_entry ..][0..4], k_test_second_payload_off);
    internalWriteU32(atlas[k_test_index_off + jt.k_jof_index_entry + jt.k_jof_idx_ofs_length ..][0..4], k_test_tile_bytes);
    internalWriteU32(atlas[k_test_footer_off + jt.k_jof_ftr_index_off ..][0..4], k_test_index_off);
    internalWriteU32(atlas[k_test_footer_off + jt.k_jof_ftr_tile_count ..][0..4], k_test_tile_count);
    internalWriteU32(atlas[k_test_footer_off + jt.k_jof_ftr_total_size ..][0..4], k_test_atlas_size);
    @memcpy(atlas[k_test_footer_off + jt.k_jof_ftr_magic ..][0..k_test_magic_bytes], "JOFE");
}

fn internalWriteStoredDeflate(dst: *[k_test_deflate_stream]u8, pixels: *const [k_test_tile_bytes]u8) void {
    dst[0] = 0x01;
    internalWriteU16(dst[1..3], k_test_tile_bytes);
    internalWriteU16(dst[3..5], ~@as(u16, k_test_tile_bytes));
    @memcpy(dst[5..][0..k_test_tile_bytes], pixels);
}

fn internalMakeDeflateAtlas(atlas: *[k_test_deflate_atlas_size]u8, top: *const [k_test_tile_bytes]u8, bottom: *const [k_test_tile_bytes]u8) void {
    @memset(atlas, 0);
    @memcpy(atlas[jt.k_jof_ofs_magic..][0..k_test_magic_bytes], "JOF1");
    internalWriteU16(atlas[jt.k_jof_ofs_width..][0..2], 2);
    internalWriteU16(atlas[jt.k_jof_ofs_height..][0..2], 2);
    internalWriteU16(atlas[jt.k_jof_ofs_tile_w..][0..2], 2);
    internalWriteU16(atlas[jt.k_jof_ofs_tile_h..][0..2], 1);
    atlas[jt.k_jof_ofs_bpp] = 1;
    atlas[jt.k_jof_ofs_codec] = jt.k_jof_codec_deflate;
    internalWriteU32(atlas[jt.k_jof_ofs_tile_count..][0..4], k_test_tile_count);
    internalWriteStoredDeflate(atlas[k_test_first_payload_off..][0..k_test_deflate_stream], top);
    internalWriteStoredDeflate(atlas[k_test_deflate_second_off..][0..k_test_deflate_stream], bottom);
    internalWriteU32(atlas[k_test_deflate_index_off..][0..4], k_test_first_payload_off);
    internalWriteU32(atlas[k_test_deflate_index_off + jt.k_jof_idx_ofs_length ..][0..4], k_test_deflate_stream);
    internalWriteU32(atlas[k_test_deflate_index_off + jt.k_jof_index_entry ..][0..4], k_test_deflate_second_off);
    internalWriteU32(atlas[k_test_deflate_index_off + jt.k_jof_index_entry + jt.k_jof_idx_ofs_length ..][0..4], k_test_deflate_stream);
    internalWriteU32(atlas[k_test_deflate_footer_off + jt.k_jof_ftr_index_off ..][0..4], k_test_deflate_index_off);
    internalWriteU32(atlas[k_test_deflate_footer_off + jt.k_jof_ftr_tile_count ..][0..4], k_test_tile_count);
    internalWriteU32(atlas[k_test_deflate_footer_off + jt.k_jof_ftr_total_size ..][0..4], k_test_deflate_atlas_size);
    @memcpy(atlas[k_test_deflate_footer_off + jt.k_jof_ftr_magic ..][0..k_test_magic_bytes], "JOFE");
}

fn internalTestPread(ctx: ?*anyopaque, offset: u64, buf: ?[*]u8, len: usize, got: ?*usize) callconv(.c) jt.ra8_err_t {
    const store: *TestStore = @ptrCast(@alignCast(ctx.?));
    got.?.* = 0;
    store.calls += 1;
    if (store.fail or (store.fail_at_offset and offset == store.fail_offset)) {
        return jt.k_ra8_fail;
    }
    if (store.fail_after != 0 and store.calls > store.fail_after) {
        return jt.k_ra8_fail;
    }
    if (offset >= store.len) {
        return jt.k_ra8_ok;
    }
    const off: usize = @intCast(offset);
    const n: usize = @min(store.len - off, len);
    @memcpy(buf.?[0..n], store.bytes[off..][0..n]);
    got.?.* = n;
    return jt.k_ra8_ok;
}

fn internalRunAudit(
    atlas: *const [k_test_atlas_size]u8,
    records: *[k_test_tile_count]jt.jof_audit_record_t,
    record_cap: u32,
    tile: *[k_test_tile_bytes]u8,
    tile_cap: u32,
    result: *jt.jof_audit_result_t,
) jt.ra8_err_t {
    var store = TestStore{ .bytes = atlas, .len = k_test_atlas_size };
    var ws = jt.jof_audit_workspace_t{
        .records = records,
        .record_cap = record_cap,
        .tile = tile,
        .tile_cap = tile_cap,
        .scratch = null,
        .scratch_cap = 0,
    };
    return ja.jof_audit(internalTestPread, &store, store.len, &ws, result);
}

fn internalExpectAuditStatus(
    store: *TestStore,
    ws: *jt.jof_audit_workspace_t,
    result: *jt.jof_audit_result_t,
    expected: jt.ra8_err_t,
) !void {
    try testing.expectEqual(expected, ja.jof_audit(internalTestPread, store, store.len, ws, result));
    try testing.expectEqual(k_test_record_poison, result.decoded_tiles);
}

fn internalExpectRawRequirements(store: *TestStore) !void {
    var need = std.mem.zeroes(jt.jof_audit_requirements_t);
    try testing.expectEqual(jt.k_ra8_ok, ja.jof_audit_requirements(internalTestPread, store, store.len, &need));
    try testing.expectEqual(@as(u32, 2), need.record_count);
    try testing.expectEqual(@as(u32, 2), need.tile_bytes);
    try testing.expectEqual(@as(u32, 0), need.scratch_bytes);
}

fn internalExpectDuplicateCandidates(
    atlas: *[k_test_atlas_size]u8,
    records: *[k_test_tile_count]jt.jof_audit_record_t,
    tile: *[k_test_tile_bytes]u8,
    result: *jt.jof_audit_result_t,
    top: *const [k_test_tile_bytes]u8,
    bottom: *const [k_test_tile_bytes]u8,
    expected_candidates: u32,
) !void {
    internalMakeAtlas(atlas, top, bottom);
    try testing.expectEqual(jt.k_ra8_ok, internalRunAudit(atlas, records, 2, tile, k_test_tile_bytes, result));
    try testing.expectEqual(expected_candidates, result.duplicate_candidates);
}

fn internalMakeGeometryAtlas(atlas: *[k_test_geo_size]u8, tile_w: u16, tile_h: u16, codec: u8) void {
    @memset(atlas, 0);
    @memcpy(atlas[jt.k_jof_ofs_magic..][0..k_test_magic_bytes], "JOF1");
    internalWriteU16(atlas[jt.k_jof_ofs_width..][0..2], k_test_geo_dim);
    internalWriteU16(atlas[jt.k_jof_ofs_height..][0..2], k_test_geo_dim);
    internalWriteU16(atlas[jt.k_jof_ofs_tile_w..][0..2], tile_w);
    internalWriteU16(atlas[jt.k_jof_ofs_tile_h..][0..2], tile_h);
    atlas[jt.k_jof_ofs_bpp] = k_test_bpp_rgba;
    atlas[jt.k_jof_ofs_codec] = codec;
    internalWriteU32(atlas[jt.k_jof_ofs_tile_count..][0..4], k_test_geo_tiles);
    internalWriteU32(atlas[k_test_geo_footer_off + jt.k_jof_ftr_index_off ..][0..4], k_test_geo_index_off);
    internalWriteU32(atlas[k_test_geo_footer_off + jt.k_jof_ftr_tile_count ..][0..4], k_test_geo_tiles);
    internalWriteU32(atlas[k_test_geo_footer_off + jt.k_jof_ftr_total_size ..][0..4], k_test_geo_size);
    @memcpy(atlas[k_test_geo_footer_off + jt.k_jof_ftr_magic ..][0..k_test_magic_bytes], "JOFE");
}

fn internalExpectOverlap(store: *TestStore, ws: *jt.jof_audit_workspace_t, out: *jt.jof_audit_result_t) !void {
    out.* = std.mem.zeroes(jt.jof_audit_result_t);
    out.decoded_tiles = k_test_record_poison;
    try testing.expectEqual(jt.k_ra8_err_invalid_arg, ja.jof_audit(internalTestPread, store, store.len, ws, out));
    try testing.expectEqual(k_test_record_poison, out.decoded_tiles);
}

test "jof_audit: exact raw-atlas requirements and decoded evidence" {
    const distinct_top = [_]u8{ 1, 2 };
    const distinct_bottom = [_]u8{ 3, 4 };
    var atlas: [k_test_atlas_size]u8 = undefined;
    internalMakeAtlas(&atlas, &distinct_top, &distinct_bottom);
    var store = TestStore{ .bytes = &atlas, .len = atlas.len };
    try internalExpectRawRequirements(&store);

    var records: [k_test_tile_count]jt.jof_audit_record_t = std.mem.zeroes([k_test_tile_count]jt.jof_audit_record_t);
    var tile: [k_test_tile_bytes]u8 = @splat(0);
    var result = std.mem.zeroes(jt.jof_audit_result_t);
    try testing.expectEqual(jt.k_ra8_ok, internalRunAudit(&atlas, &records, 2, &tile, tile.len, &result));
    try testing.expectEqual(@as(u32, 2), result.decoded_tiles);
    try testing.expect(result.coverage_errors == 0 and result.geometry_errors == 0);
    try testing.expectEqual(@as(u32, 0), result.duplicate_candidates);
}

test "jof_audit: exact compressed-atlas scratch and decoded evidence" {
    const distinct_top = [_]u8{ 1, 2 };
    const distinct_bottom = [_]u8{ 3, 4 };
    var atlas: [k_test_deflate_atlas_size]u8 = @splat(0);
    internalMakeDeflateAtlas(&atlas, &distinct_top, &distinct_bottom);
    var store = TestStore{ .bytes = &atlas, .len = atlas.len };

    var need = std.mem.zeroes(jt.jof_audit_requirements_t);
    try testing.expectEqual(jt.k_ra8_ok, ja.jof_audit_requirements(internalTestPread, &store, store.len, &need));
    try testing.expect(
        need.record_count == k_test_tile_count and
            need.tile_bytes == k_test_tile_bytes and
            need.scratch_bytes == k_test_deflate_scratch,
    );

    var records: [k_test_tile_count]jt.jof_audit_record_t = std.mem.zeroes([k_test_tile_count]jt.jof_audit_record_t);
    var tile: [k_test_tile_bytes]u8 = @splat(0);
    var scratch: [k_test_deflate_scratch]u8 = @splat(0);
    var result = std.mem.zeroes(jt.jof_audit_result_t);
    var workspace = jt.jof_audit_workspace_t{
        .records = &records,
        .record_cap = k_test_tile_count,
        .tile = &tile,
        .tile_cap = tile.len,
        .scratch = &scratch,
        .scratch_cap = scratch.len,
    };
    try testing.expectEqual(jt.k_ra8_ok, ja.jof_audit(internalTestPread, &store, store.len, &workspace, &result));
    try testing.expect(
        result.decoded_tiles == k_test_tile_count and
            result.coverage_errors == 0 and
            result.geometry_errors == 0,
    );
    try testing.expect(records[0].payload == 2 and !records[0].uniform);
}

test "jof_audit: workspace capacity and overlap guards" {
    const top = [_]u8{ 1, 2 };
    const bottom = [_]u8{ 3, 4 };
    var atlas: [k_test_atlas_size]u8 = undefined;
    internalMakeAtlas(&atlas, &top, &bottom);
    var store = TestStore{ .bytes = &atlas, .len = atlas.len };
    var records: [k_test_tile_count]jt.jof_audit_record_t = undefined;
    var tile: [k_test_tile_bytes]u8 = undefined;
    var result = std.mem.zeroes(jt.jof_audit_result_t);
    @memset(std.mem.sliceAsBytes(&records), k_test_record_poison_byte);
    @memset(&tile, k_test_tile_poison_byte);

    try testing.expectEqual(jt.k_ra8_err_invalid_size, internalRunAudit(&atlas, &records, 1, &tile, k_test_tile_bytes, &result));
    try testing.expectEqual(k_test_record_poison, records[0].offset);
    try testing.expectEqual(jt.k_ra8_err_invalid_size, internalRunAudit(&atlas, &records, 2, &tile, 1, &result));

    var alias = jt.jof_audit_workspace_t{
        .records = &records,
        .record_cap = k_test_tile_count,
        .tile = @ptrCast(&records),
        .tile_cap = k_test_tile_bytes,
        .scratch = null,
        .scratch_cap = 0,
    };
    result = std.mem.zeroes(jt.jof_audit_result_t);
    result.decoded_tiles = k_test_record_poison;
    try internalExpectAuditStatus(&store, &alias, &result, jt.k_ra8_err_invalid_arg);

    var result_alias = TestAliasStorage{};
    const alias_records: [*]jt.jof_audit_record_t = @ptrCast(@alignCast(&result_alias.bytes));
    const alias_result: *jt.jof_audit_result_t = @ptrCast(@alignCast(&result_alias.bytes));
    alias = .{
        .records = alias_records,
        .record_cap = k_test_tile_count,
        .tile = &tile,
        .tile_cap = tile.len,
        .scratch = null,
        .scratch_cap = 0,
    };
    try testing.expectEqual(jt.k_ra8_err_invalid_arg, ja.jof_audit(internalTestPread, &store, store.len, &alias, alias_result));
}

test "jof_audit: duplicate candidates, uniform tiles, and reversed coverage" {
    var atlas: [k_test_atlas_size]u8 = undefined;
    var records: [k_test_tile_count]jt.jof_audit_record_t = std.mem.zeroes([k_test_tile_count]jt.jof_audit_record_t);
    var tile: [k_test_tile_bytes]u8 = @splat(0);
    var result = std.mem.zeroes(jt.jof_audit_result_t);

    const duplicate = [_]u8{ 9, 10 };
    try internalExpectDuplicateCandidates(&atlas, &records, &tile, &result, &duplicate, &duplicate, 1);

    const uniform = [_]u8{ 7, 7 };
    try internalExpectDuplicateCandidates(&atlas, &records, &tile, &result, &uniform, &uniform, 0);

    const top = [_]u8{ 1, 2 };
    const bottom = [_]u8{ 3, 4 };
    internalMakeAtlas(&atlas, &top, &bottom);
    internalWriteU32(atlas[k_test_index_off..][0..4], k_test_second_payload_off);
    internalWriteU32(atlas[k_test_index_off + jt.k_jof_index_entry ..][0..4], k_test_first_payload_off);
    try testing.expectEqual(jt.k_ra8_err_validation_failed, internalRunAudit(&atlas, &records, 2, &tile, tile.len, &result));
    try testing.expect(result.coverage_errors >= 1);
}

test "jof_audit: positioned read failures preserve outputs" {
    const top = [_]u8{ 1, 2 };
    const bottom = [_]u8{ 3, 4 };
    var atlas: [k_test_atlas_size]u8 = undefined;
    internalMakeAtlas(&atlas, &top, &bottom);
    var store = TestStore{ .bytes = &atlas, .len = atlas.len };
    var records: [k_test_tile_count]jt.jof_audit_record_t = std.mem.zeroes([k_test_tile_count]jt.jof_audit_record_t);
    var tile: [k_test_tile_bytes]u8 = @splat(0);
    var result = std.mem.zeroes(jt.jof_audit_result_t);
    result.decoded_tiles = k_test_record_poison;
    var workspace = jt.jof_audit_workspace_t{
        .records = &records,
        .record_cap = k_test_tile_count,
        .tile = &tile,
        .tile_cap = tile.len,
        .scratch = null,
        .scratch_cap = 0,
    };
    store.fail_at_offset = true;
    store.fail_offset = k_test_second_payload_off;
    try testing.expectEqual(jt.k_ra8_fail, ja.jof_audit(internalTestPread, &store, store.len, &workspace, &result));
    try testing.expectEqual(k_test_record_poison, result.decoded_tiles);

    store.fail = true;
    var need = jt.jof_audit_requirements_t{
        .record_count = k_test_record_poison,
        .tile_bytes = k_test_record_poison,
        .scratch_bytes = k_test_record_poison,
    };
    try testing.expectEqual(jt.k_ra8_fail, ja.jof_audit_requirements(internalTestPread, &store, store.len, &need));
    try testing.expect(
        need.record_count == k_test_record_poison and
            need.tile_bytes == k_test_record_poison and
            need.scratch_bytes == k_test_record_poison,
    );
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_audit_requirements(null, &store, store.len, &need));
}

test "jof_audit: public argument null guards" {
    const top = [_]u8{ 1, 2 };
    const bottom = [_]u8{ 3, 4 };
    var atlas: [k_test_atlas_size]u8 = undefined;
    internalMakeAtlas(&atlas, &top, &bottom);
    var store = TestStore{ .bytes = &atlas, .len = atlas.len };
    var records: [k_test_tile_count]jt.jof_audit_record_t = std.mem.zeroes([k_test_tile_count]jt.jof_audit_record_t);
    var tile: [k_test_tile_bytes]u8 = @splat(0);
    var result = std.mem.zeroes(jt.jof_audit_result_t);
    result.decoded_tiles = k_test_record_poison;
    var workspace = jt.jof_audit_workspace_t{
        .records = &records,
        .record_cap = k_test_tile_count,
        .tile = &tile,
        .tile_cap = tile.len,
        .scratch = null,
        .scratch_cap = 0,
    };

    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_audit_requirements(internalTestPread, &store, store.len, null));
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_audit(null, &store, store.len, &workspace, &result));
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_audit(internalTestPread, &store, store.len, &workspace, null));
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_audit(internalTestPread, &store, store.len, null, &result));

    workspace.records = null;
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_audit(internalTestPread, &store, store.len, &workspace, &result));
    workspace.records = &records;
    workspace.tile = null;
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_audit(internalTestPread, &store, store.len, &workspace, &result));
    workspace.tile = &tile;
    store.fail = true;
    try internalExpectAuditStatus(&store, &workspace, &result, jt.k_ra8_fail);
}

test "jof_audit: compressed scratch capacity guards" {
    const top = [_]u8{ 1, 2 };
    const bottom = [_]u8{ 3, 4 };
    var atlas: [k_test_deflate_atlas_size]u8 = @splat(0);
    internalMakeDeflateAtlas(&atlas, &top, &bottom);
    var store = TestStore{ .bytes = &atlas, .len = atlas.len };
    var records: [k_test_tile_count]jt.jof_audit_record_t = undefined;
    var tile: [k_test_tile_bytes]u8 = @splat(0);
    var scratch: [k_test_deflate_scratch]u8 = @splat(0);
    var result = std.mem.zeroes(jt.jof_audit_result_t);
    result.decoded_tiles = k_test_record_poison;
    @memset(std.mem.sliceAsBytes(&records), k_test_record_poison_byte);

    var workspace = jt.jof_audit_workspace_t{
        .records = &records,
        .record_cap = k_test_tile_count,
        .tile = &tile,
        .tile_cap = tile.len,
        .scratch = null,
        .scratch_cap = scratch.len,
    };
    try testing.expectEqual(jt.k_ra8_err_null_ptr, ja.jof_audit(internalTestPread, &store, store.len, &workspace, &result));

    workspace.scratch = &scratch;
    workspace.scratch_cap = k_test_tiny_scratch;
    try testing.expectEqual(jt.k_ra8_err_invalid_size, ja.jof_audit(internalTestPread, &store, store.len, &workspace, &result));
    try testing.expectEqual(k_test_record_poison, result.decoded_tiles);
    try testing.expectEqual(k_test_record_poison, records[0].offset);
}

test "jof_audit: descriptor overlap and unrepresentable span guards" {
    const top = [_]u8{ 1, 2 };
    const bottom = [_]u8{ 3, 4 };
    var atlas: [k_test_atlas_size]u8 = undefined;
    internalMakeAtlas(&atlas, &top, &bottom);
    var store = TestStore{ .bytes = &atlas, .len = atlas.len };
    var records: [k_test_tile_count]jt.jof_audit_record_t = std.mem.zeroes([k_test_tile_count]jt.jof_audit_record_t);
    var tile: [k_test_tile_bytes]u8 = @splat(0);
    var result = std.mem.zeroes(jt.jof_audit_result_t);
    var workspace = jt.jof_audit_workspace_t{
        .records = &records,
        .record_cap = k_test_tile_count,
        .tile = &tile,
        .tile_cap = tile.len,
        .scratch = null,
        .scratch_cap = 0,
    };

    workspace.records = @ptrCast(&workspace);
    try internalExpectOverlap(&store, &workspace, &result);
    workspace.records = &records;

    workspace.tile = @ptrCast(&workspace);
    try internalExpectOverlap(&store, &workspace, &result);

    workspace.tile = @ptrFromInt(std.math.maxInt(usize) - k_test_ceiling_gap);
    result = std.mem.zeroes(jt.jof_audit_result_t);
    result.decoded_tiles = k_test_record_poison;
    try testing.expectEqual(jt.k_ra8_err_invalid_size, ja.jof_audit(internalTestPread, &store, store.len, &workspace, &result));
    try testing.expectEqual(k_test_record_poison, result.decoded_tiles);
}

test "jof_audit: result alias guards" {
    const top = [_]u8{ 1, 2 };
    const bottom = [_]u8{ 3, 4 };
    var atlas: [k_test_atlas_size]u8 = undefined;
    internalMakeAtlas(&atlas, &top, &bottom);
    var store = TestStore{ .bytes = &atlas, .len = atlas.len };
    var records: [k_test_tile_count]jt.jof_audit_record_t = std.mem.zeroes([k_test_tile_count]jt.jof_audit_record_t);
    var tile: [k_test_tile_bytes]u8 = @splat(0);

    var tile_alias = TestTileAliasStorage{};
    const tile_result: *jt.jof_audit_result_t = @ptrCast(@alignCast(&tile_alias.bytes));
    tile_result.decoded_tiles = k_test_record_poison;
    var workspace = jt.jof_audit_workspace_t{
        .records = &records,
        .record_cap = k_test_tile_count,
        .tile = @ptrCast(&tile_alias.bytes),
        .tile_cap = k_test_tile_bytes,
        .scratch = null,
        .scratch_cap = 0,
    };
    try testing.expectEqual(jt.k_ra8_err_invalid_arg, ja.jof_audit(internalTestPread, &store, store.len, &workspace, tile_result));
    try testing.expectEqual(k_test_record_poison, tile_result.decoded_tiles);

    var ws_alias = TestWsAliasStorage{};
    const alias_workspace: *jt.jof_audit_workspace_t = @ptrCast(@alignCast(&ws_alias.bytes));
    const ws_result: *jt.jof_audit_result_t = @ptrCast(@alignCast(&ws_alias.bytes));
    alias_workspace.* = .{
        .records = &records,
        .record_cap = k_test_tile_count,
        .tile = &tile,
        .tile_cap = tile.len,
        .scratch = null,
        .scratch_cap = 0,
    };
    const before = alias_workspace.records;
    try testing.expectEqual(jt.k_ra8_err_invalid_arg, ja.jof_audit(internalTestPread, &store, store.len, alias_workspace, ws_result));
    try testing.expectEqual(before, alias_workspace.records);
}

test "jof_audit: compressed scratch overlap guards" {
    const top = [_]u8{ 1, 2 };
    const bottom = [_]u8{ 3, 4 };
    var atlas: [k_test_deflate_atlas_size]u8 = @splat(0);
    internalMakeDeflateAtlas(&atlas, &top, &bottom);
    var store = TestStore{ .bytes = &atlas, .len = atlas.len };
    var result = std.mem.zeroes(jt.jof_audit_result_t);
    var workspace = jt.jof_audit_workspace_t{
        .records = &s_deflate_bufs.records,
        .record_cap = k_test_tile_count,
        .tile = &s_deflate_bufs.tile,
        .tile_cap = s_deflate_bufs.tile.len,
        .scratch = &s_deflate_bufs.scratch,
        .scratch_cap = s_deflate_bufs.scratch.len,
    };

    workspace.scratch = @ptrCast(&workspace);
    try internalExpectOverlap(&store, &workspace, &result);

    workspace.scratch = @ptrCast(&s_deflate_bufs.records);
    try internalExpectOverlap(&store, &workspace, &result);

    workspace.scratch = &s_deflate_bufs.tile;
    try internalExpectOverlap(&store, &workspace, &result);
}

test "jof_audit: tile fault paths preserve outputs" {
    const top = [_]u8{ 1, 2 };
    const bottom = [_]u8{ 3, 4 };
    var atlas: [k_test_atlas_size]u8 = undefined;
    internalMakeAtlas(&atlas, &top, &bottom);
    var records: [k_test_tile_count]jt.jof_audit_record_t = std.mem.zeroes([k_test_tile_count]jt.jof_audit_record_t);
    var tile: [k_test_tile_bytes]u8 = @splat(0);
    var result = std.mem.zeroes(jt.jof_audit_result_t);
    result.decoded_tiles = k_test_record_poison;
    var workspace = jt.jof_audit_workspace_t{
        .records = &records,
        .record_cap = k_test_tile_count,
        .tile = &tile,
        .tile_cap = tile.len,
        .scratch = null,
        .scratch_cap = 0,
    };

    var store = TestStore{
        .bytes = &atlas,
        .len = atlas.len,
        .fail_at_offset = true,
        .fail_offset = k_test_index_off,
    };
    try internalExpectAuditStatus(&store, &workspace, &result, jt.k_ra8_fail);

    store = .{ .bytes = &atlas, .len = atlas.len, .fail_after = k_test_reads_per_parse };
    try internalExpectAuditStatus(&store, &workspace, &result, jt.k_ra8_fail);

    internalWriteU32(atlas[k_test_index_off..][0..4], k_test_offset_ceiling);
    store = .{ .bytes = &atlas, .len = atlas.len };
    try internalExpectAuditStatus(&store, &workspace, &result, jt.k_ra8_err_validation_failed);
}

test "jof_audit: geometry limits" {
    var atlas: [k_test_geo_size]u8 = @splat(0);
    internalMakeGeometryAtlas(&atlas, k_test_geo_huge_tile, k_test_geo_huge_tile, jt.k_jof_codec_raw);
    var store = TestStore{ .bytes = &atlas, .len = atlas.len };
    var need = jt.jof_audit_requirements_t{
        .record_count = k_test_record_poison,
        .tile_bytes = k_test_record_poison,
        .scratch_bytes = k_test_record_poison,
    };
    try testing.expectEqual(jt.k_ra8_err_invalid_size, ja.jof_audit_requirements(internalTestPread, &store, store.len, &need));
    try testing.expectEqual(k_test_record_poison, need.tile_bytes);

    internalMakeGeometryAtlas(&atlas, k_test_geo_bound_tile_w, k_test_geo_bound_tile_h, jt.k_jof_codec_deflate);
    store = .{ .bytes = &atlas, .len = atlas.len };
    try testing.expectEqual(jt.k_ra8_err_invalid_size, ja.jof_audit_requirements(internalTestPread, &store, store.len, &need));
    try testing.expectEqual(k_test_record_poison, need.scratch_bytes);
}
