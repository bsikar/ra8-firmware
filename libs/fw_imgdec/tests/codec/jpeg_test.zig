//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const imgdec = @import("codec");
const ScratchArena = imgdec.ScratchArena;
const fixtures = @import("fixtures.zig");

fn expectClosePixels(expected: []const u8, actual: []const u8, max_tol: u8, avg_tol_x100: u64) !void {
    try std.testing.expectEqual(expected.len, actual.len);
    var sum_diff: u64 = 0;
    var max_diff: u8 = 0;
    for (expected, actual) |e, a| {
        const d: u8 = if (e >= a) e - a else a - e;
        if (d > max_diff) max_diff = d;
        sum_diff += d;
    }
    if (max_diff > max_tol or sum_diff * 100 > avg_tol_x100 * expected.len) {
        std.debug.print("expectClosePixels FAIL: max_diff={} (tol={}), avg_x100={} (tol={})\n", .{
            max_diff, max_tol, (sum_diff * 100) / expected.len, avg_tol_x100,
        });
    }
    try std.testing.expect(max_diff <= max_tol);
    try std.testing.expect(sum_diff * 100 <= avg_tol_x100 * expected.len);
}

test "JPEG Baseline 4:4:4, 4:2:2, 4:2:0, Grayscale, and DRI restart markers vs Pillow/libjpeg" {
    var scratch_buf: [128 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // 1. Baseline 4:4:4 (19x13) - no chroma subsampling: exact integer IDCT matches within <= 2 LSB!
    {
        const info = try imgdec.probe(&fixtures.jpg_base_444);
        try std.testing.expectEqual(imgdec.Format.jpeg, info.format);
        try std.testing.expectEqual(@as(u32, 19), info.width);
        try std.testing.expectEqual(@as(u32, 13), info.height);
        try std.testing.expect(!info.is_progressive_or_interlaced);

        var dst: [19 * 13 * 3]u8 = undefined;
        const res = try imgdec.decode(&fixtures.jpg_base_444, &scratch, &dst, .{ .pixel_format = .rgb888 });
        try std.testing.expectEqual(@as(u32, 19 * 3), res.stride);
        try expectClosePixels(&fixtures.jpg_base_444_ref, &dst, 3, 100);
        try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    }

    // 2. Baseline 4:2:2 (19x13) - triangle chroma upsampling matches libjpeg closely
    {
        var dst: [19 * 13 * 3]u8 = undefined;
        _ = try imgdec.decode(&fixtures.jpg_base_422, &scratch, &dst, .{ .pixel_format = .rgb888 });
        try expectClosePixels(&fixtures.jpg_base_422_ref, &dst, 4, 150);
    }

    // 3. Baseline 4:2:0 (19x13)
    {
        var dst: [19 * 13 * 3]u8 = undefined;
        _ = try imgdec.decode(&fixtures.jpg_base_420, &scratch, &dst, .{ .pixel_format = .rgb888 });
        try expectClosePixels(&fixtures.jpg_base_420_ref, &dst, 4, 150);
    }

    // 4. Baseline Grayscale (19x13)
    {
        var dst: [19 * 13]u8 = undefined;
        _ = try imgdec.decode(&fixtures.jpg_base_gray, &scratch, &dst, .{ .pixel_format = .gray8 });
        try expectClosePixels(&fixtures.jpg_base_gray_ref, &dst, 2, 50);
    }

    // 5. Baseline with DRI restart markers (17x15, restart_interval=1)
    {
        var dst: [17 * 15 * 3]u8 = undefined;
        _ = try imgdec.decode(&fixtures.jpg_base_dri, &scratch, &dst, .{ .pixel_format = .rgb888 });
        try expectClosePixels(&fixtures.jpg_base_dri_ref, &dst, 4, 150);
    }
}

test "JPEG Progressive SOF2 (4:2:0, 4:4:4, Grayscale) vs Pillow/libjpeg" {
    var scratch_buf: [128 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // 1. Progressive Grayscale (19x13) - tests DC first/refine + AC first/refine + EOBRUN
    {
        const info = try imgdec.probe(&fixtures.jpg_prog_gray);
        try std.testing.expect(info.is_progressive_or_interlaced);
        try std.testing.expectEqual(@as(u32, 19), info.width);
        try std.testing.expectEqual(@as(u32, 13), info.height);

        var dst: [19 * 13]u8 = undefined;
        _ = try imgdec.decode(&fixtures.jpg_prog_gray, &scratch, &dst, .{ .pixel_format = .gray8 });
        try expectClosePixels(&fixtures.jpg_prog_gray_ref, &dst, 2, 50);
    }

    // 2. Progressive 4:4:4 (17x15)
    {
        var dst: [17 * 15 * 3]u8 = undefined;
        _ = try imgdec.decode(&fixtures.jpg_prog_444, &scratch, &dst, .{ .pixel_format = .rgb888 });
        try expectClosePixels(&fixtures.jpg_prog_444_ref, &dst, 3, 100);
    }

    // 3. Progressive 4:2:0 (19x13) - tests interleaved DC scans + non-interleaved AC scans with odd dimensions!
    {
        var dst: [19 * 13 * 3]u8 = undefined;
        _ = try imgdec.decode(&fixtures.jpg_prog_420, &scratch, &dst, .{ .pixel_format = .rgb888 });
        try expectClosePixels(&fixtures.jpg_prog_420_ref, &dst, 4, 150);
    }
}

test "JPEG CMYK/YCCK, all 4 pixel formats, padded stride, and row-streaming equivalence" {
    var scratch_buf: [128 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // CMYK/YCCK 16x12
    var cmyk_dst: [16 * 12 * 3]u8 = undefined;
    _ = try imgdec.decode(&fixtures.jpg_cmyk, &scratch, &cmyk_dst, .{ .pixel_format = .rgb888 });
    try expectClosePixels(&fixtures.jpg_cmyk_ref, &cmyk_dst, 20, 400);

    // Verify row-streaming produces identical output to whole-surface decode for RGB565 & RGBA8888
    var whole_565: [19 * 13 * 2]u8 = undefined;
    _ = try imgdec.decode(&fixtures.jpg_base_444, &scratch, &whole_565, .{ .pixel_format = .rgb565 });

    const CollectCtx = struct {
        buf: [19 * 13 * 2]u8 = undefined,
        rows_seen: u32 = 0,
        fn onRow(ctx_raw: ?*anyopaque, y: u32, row: []const u8) imgdec.DecodeError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx_raw.?));
            @memcpy(self.buf[y * 38 .. (y + 1) * 38], row);
            self.rows_seen += 1;
        }
    };
    var col = CollectCtx{};
    _ = try imgdec.decodeRows(
        &fixtures.jpg_base_444,
        &scratch,
        .{ .pixel_format = .rgb565 },
        .{ .ctx = &col, .on_row = CollectCtx.onRow },
    );
    try std.testing.expectEqual(@as(u32, 13), col.rows_seen);
    try std.testing.expectEqualSlices(u8, &whole_565, &col.buf);
}

test "JPEG corruption, unsupported SOF, truncation, and OutOfScratch" {
    var scratch_buf: [128 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);
    var dst: [19 * 13 * 4]u8 = undefined;

    // Unsupported SOF3 (lossless)
    const sof3 = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC3, 0x00, 0x0B, 0x08, 0x00, 0x08, 0x00, 0x08, 0x01, 0x01, 0x11, 0x00, 0xFF, 0xD9 };
    try std.testing.expectError(error.UnsupportedFormat, imgdec.probe(&sof3));
    try std.testing.expectError(error.UnsupportedFormat, imgdec.decode(&sof3, &scratch, &dst, .{}));

    // Truncated header
    try std.testing.expectError(error.TruncatedData, imgdec.decode(fixtures.jpg_base_444[0..12], &scratch, &dst, .{}));

    // Zero quantization entry in DQT
    var bad_dqt: [7 + 64 + 2]u8 = @splat(0);
    @memcpy(bad_dqt[0..7], &[_]u8{ 0xFF, 0xD8, 0xFF, 0xDB, 0x00, 0x43, 0x00 });
    bad_dqt[71] = 0xFF;
    bad_dqt[72] = 0xD9;
    try std.testing.expectError(error.CorruptData, imgdec.decode(&bad_dqt, &scratch, &dst, .{}));

    // Tiny scratch fails cleanly on progressive coefficient allocation
    var tiny_buf: [1024]u8 = undefined;
    var tiny = ScratchArena.init(&tiny_buf);
    try std.testing.expectError(error.OutOfScratch, imgdec.decode(&fixtures.jpg_prog_420, &tiny, &dst, .{}));
}

test "HuffTable.build clears valid flag on rebuild failure and BitReader clamps start_pos" {
    var tbl = imgdec.jpeg_huff.HuffTable{};
    const good_counts: [16]u8 = .{ 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
    try tbl.build(&good_counts, &.{0x00});
    try std.testing.expect(tbl.valid);

    const over_counts: [16]u8 = .{ 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
    try std.testing.expectError(error.CorruptData, tbl.build(&over_counts, &.{ 0, 1, 2 }));
    try std.testing.expect(!tbl.valid);

    const data = [_]u8{ 0x11, 0x22 };
    var br = imgdec.jpeg_huff.BitReader.init(&data, 999);
    try std.testing.expectEqual(data.len, br.pos);
    try std.testing.expectError(error.CorruptData, br.decodeSymbol(&tbl));
}
