//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const l = @import("npu_loader");

const Ops = struct {
    pub fn err(_: Ops, _: [*:0]const u8) void {}
};

fn writeWord(buf: []u8, word_idx: u32, val: u32) void {
    std.mem.writeInt(u32, buf[word_idx * 4 ..][0..4], val, .little);
}

fn fnv1a(bytes: []const u8) u32 {
    var d = l.fnv_offset;
    for (bytes) |b| d = (d ^ b) *% l.fnv_prime;
    return d;
}

fn buildBlob(buf: []u8) u32 {
    @memset(buf, 0);
    const total: u32 = 88;
    writeWord(buf, l.word_magic, l.blob_magic);
    writeWord(buf, l.word_version, l.blob_version);
    writeWord(buf, l.word_total_bytes, total);
    writeWord(buf, l.word_region_count, 2);
    writeWord(buf, l.word_cmd_offset, 80);
    writeWord(buf, l.word_cmd_bytes, 8);
    writeWord(buf[32..], l.rdesc_flags, l.rflag_baked);
    writeWord(buf[32..], l.rdesc_size, 16);
    writeWord(buf[32..], l.rdesc_data_offset, 64);
    writeWord(buf[48..], l.rdesc_flags, 0);
    writeWord(buf[48..], l.rdesc_size, 20);
    writeWord(buf, l.word_checksum, fnv1a(buf[32..total]));
    return total;
}

test "npu_loader validates blob, plans arena, and resolves flash/table" {
    var blob: [128]u8 = undefined;
    const total = buildBlob(&blob);
    var need: u32 = 0;
    try std.testing.expectEqual(l.ok, l.arenaBytes(Ops{}, &blob, total, &need));
    try std.testing.expectEqual(@as(u32, 20), need);

    var arena_buf: [32]u8 align(16) = undefined;
    var job = l.NpuJob{};
    const small = l.NpuArena{ .base = &arena_buf, .bytes = 19 };
    try std.testing.expectEqual(l.no_mem, l.load(Ops{}, &blob, total, &small, &job));

    const exact = l.NpuArena{ .base = &arena_buf, .bytes = 20 };
    try std.testing.expectEqual(l.ok, l.load(Ops{}, &blob, total, &exact, &job));
    try std.testing.expectEqual(@as(u32, 8), job.cmd_stream_bytes);
    try std.testing.expectEqual(@as(u8, 2), job.region_count);

    const win = l.NpuFlashWindow{ .mapped_base = &blob, .xip_base = l.xip_ospi_cs0_min, .window_bytes = 256 };
    var entry = l.NpuModelEntry{};
    try std.testing.expectEqual(l.ok, l.modelFromFlash(Ops{}, &win, 0, total, &entry));
    const entries = [_]l.NpuModelEntry{entry};
    const tbl = l.NpuModelTable{ .models = &entries, .count = 1 };
    var shared_need: u32 = 0;
    try std.testing.expectEqual(l.ok, l.sharedArenaBytes(Ops{}, &tbl, &shared_need));
    try std.testing.expectEqual(@as(u32, 20), shared_need);
    try std.testing.expectEqual(l.ok, l.tableLoad(Ops{}, &tbl, 0, &exact, &job));
}
