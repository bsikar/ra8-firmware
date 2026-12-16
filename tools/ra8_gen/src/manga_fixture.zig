//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Baked demo manga page fixture for `ereader_manga` (`RA8FW-1579`).
//! Port of `scripts/gen/gen_manga_page_fixture.py`.

const std = @import("std");
const fs_util = @import("fs_util.zig");
const png_zip = @import("png_zip.zig");

const page_w: usize = 1536;
const page_h: usize = 2048;
const tile: usize = 256;
const cols: usize = page_w / tile;
const rows: usize = page_h / tile;
const frame_px: usize = 4;
const label_scale: usize = 8;
const default_out = "examples/ek_ra8d2/hw_pending/ereader_manga/fixtures/mg_page.png";

fn glyphBitmap(ch: u8) ?[7][]const u8 {
    return switch (ch) {
        '0' => .{ "01110", "10001", "10011", "10101", "11001", "10001", "01110" },
        '1' => .{ "00100", "01100", "00100", "00100", "00100", "00100", "01110" },
        '2' => .{ "01110", "10001", "00001", "00010", "00100", "01000", "11111" },
        '3' => .{ "11111", "00010", "00100", "00010", "00001", "10001", "01110" },
        '4' => .{ "00010", "00110", "01010", "10010", "11111", "00010", "00010" },
        '5' => .{ "11111", "10000", "11110", "00001", "00001", "10001", "01110" },
        '6' => .{ "00110", "01000", "10000", "11110", "10001", "10001", "01110" },
        '7' => .{ "11111", "00001", "00010", "00100", "01000", "01000", "01000" },
        '8' => .{ "01110", "10001", "10001", "01110", "10001", "10001", "01110" },
        '9' => .{ "01110", "10001", "10001", "01111", "00001", "00010", "01100" },
        'C' => .{ "01110", "10001", "10000", "10000", "10000", "10001", "01110" },
        'R' => .{ "11110", "10001", "10001", "11110", "10100", "10010", "10001" },
        else => null,
    };
}

fn drawGlyph(px: []u8, x0: usize, y0: usize, ch: u8) void {
    const bm = glyphBitmap(ch) orelse return;
    for (0..7) |gy| {
        for (0..5) |gx| {
            if (bm[gy][gx] != '1') continue;
            for (0..label_scale) |sy| {
                for (0..label_scale) |sx| {
                    const x = x0 + gx * label_scale + sx;
                    const y = y0 + gy * label_scale + sy;
                    if (x < page_w and y < page_h) px[y * page_w + x] = 0;
                }
            }
        }
    }
}

pub fn generatePng(alloc: std.mem.Allocator) ![]u8 {
    const px = try alloc.alloc(u8, page_w * page_h);
    defer alloc.free(px);
    @memset(px, 0);

    for (0..rows) |row| {
        for (0..cols) |col| {
            const tx = col * tile;
            const ty = row * tile;
            const g: u8 = @intCast(60 + ((col * 3 + row * 5) % 12) * 16);
            for (ty..ty + tile) |y| {
                const base = y * page_w + tx;
                @memset(px[base .. base + tile], g);
            }
            for (0..frame_px) |t| {
                @memset(px[(ty + t) * page_w + tx .. (ty + t) * page_w + tx + tile], 0);
                @memset(px[(ty + tile - 1 - t) * page_w + tx .. (ty + tile - 1 - t) * page_w + tx + tile], 0);
                for (ty..ty + tile) |y| {
                    px[y * page_w + tx + t] = 0;
                    px[y * page_w + tx + tile - 1 - t] = 0;
                }
            }
            var lbl_buf: [16]u8 = undefined;
            const label = try std.fmt.bufPrint(&lbl_buf, "C{d}R{d}", .{ col, row });
            const text_w = label.len * 6 * label_scale;
            const x0 = tx + (tile - text_w) / 2;
            const y0 = ty + (tile - 7 * label_scale) / 2;
            for (label, 0..) |ch, i| drawGlyph(px, x0 + i * 6 * label_scale, y0, ch);
        }
    }
    return png_zip.encodeGrayPng(alloc, page_w, page_h, px);
}

pub fn run(alloc: std.mem.Allocator, io: std.Io, args: []const []const u8, out: *std.Io.Writer, err_out: *std.Io.Writer) !u8 {
    var arena = std.heap.ArenaAllocator.init(alloc);
    defer arena.deinit();
    const a = arena.allocator();
    const root = try fs_util.findRepoRoot(a, io);
    const target = if (args.len > 0) args[0] else try fs_util.joinRel(a, root, default_out);
    if (args.len > 1) {
        try err_out.print("usage: ra8_gen manga-fixture [OUT_PNG]\n", .{});
        return 2;
    }
    const png = try generatePng(a);
    try fs_util.writeFile(io, target, png);
    try out.print("manga-fixture: wrote {s} ({d} PNG bytes)\n", .{ target, png.len });
    return 0;
}
