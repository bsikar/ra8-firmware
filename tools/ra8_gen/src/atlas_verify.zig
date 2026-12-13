//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig verifier for committed R8LA v2 font atlases (`literata_atlas.bin`
//! and `display_atlases/*.bin`), checking headers and RLE2 stream bounds (`RA8FW-1579`).

const std = @import("std");
const fs_util = @import("fs_util.zig");

pub fn verifyR8la(data: []const u8) !usize {
    if (data.len < 10) return error.TruncatedAtlas;
    if (!std.mem.eql(u8, data[0..4], "R8LA")) return error.BadAtlasMagic;
    const version = data[4];
    const flags = data[5];
    if (version != 2 or (flags & 1) == 0) return error.UnsupportedAtlasVersion;
    const count = std.mem.readInt(u16, data[6..8], .little);
    const rec_bytes = 16;
    const cov_start = 10 + @as(usize, count) * rec_bytes;
    if (data.len < cov_start) return error.TruncatedAtlasTable;

    for (0..count) |idx| {
        const off = 10 + idx * rec_bytes;
        const w = data[off + 10];
        const h = data[off + 11];
        const cov_off = std.mem.readInt(u32, data[off + 12 ..][0..4], .little);
        const expected_pixels = @as(usize, w) * @as(usize, h);
        var decoded: usize = 0;
        var cursor = cov_start + cov_off;
        while (decoded < expected_pixels) {
            if (cursor >= data.len) return error.TruncatedAtlasPayload;
            const run_len = (data[cursor] & 0x3F) + 1;
            cursor += 1;
            decoded += run_len;
        }
        if (decoded != expected_pixels) return error.RleCrossesGlyphBounds;
    }
    return count;
}

pub fn run(alloc: std.mem.Allocator, io: std.Io, args: []const []const u8, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    if (args.len > 0) {
        try err_out.print("usage: ra8_gen atlas-verify\n", .{});
        return 2;
    }

    const root = try fs_util.findRepoRoot(a, io);
    const lit_path = try fs_util.joinRel(a, root, "libs/ra8_gfx/src/internal/literata_atlas.bin");
    const lit = try fs_util.readFileAlloc(a, io, lit_path, 4 * 1024 * 1024);
    const lit_cnt = try verifyR8la(lit);
    var verified: usize = 1;

    const disp_dir = try fs_util.joinRel(a, root, "libs/ra8_gfx/src/internal/display_atlases");
    var dir = try std.Io.Dir.cwd().openDir(io, disp_dir, .{ .iterate = true });
    defer dir.close(io);
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".bin")) continue;
        const full = try fs_util.joinRel(a, disp_dir, entry.name);
        const bytes = try fs_util.readFileAlloc(a, io, full, 4 * 1024 * 1024);
        _ = try verifyR8la(bytes);
        verified += 1;
    }

    try out.print("atlas-verify: {d} R8LA v2 atlases verified (literata {d} glyphs).\n", .{ verified, lit_cnt });
    return 0;
}
