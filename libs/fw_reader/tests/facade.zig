//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1795 integration tests: unified multi-format facade dispatch, format
//! sniffing, capability negotiation, backend hook traits, and navigation.

const std = @import("std");
const fw_reader = @import("fw_reader");

const fmt = fw_reader.format;
const facade = fw_reader.facade;
const adapters = fw_reader.adapters;

test "facade auto-dispatches EPUB, PDF, DjVu, CBZ, CB7, and rabook" {
    var pool: adapters.UnifiedAdapterPool = .{};
    var registry: facade.FormatRegistry = .{};
    try pool.registerAll(&registry);

    var session: facade.DocumentSession = .{};
    var tile_buf: [256]u8 = @splat(0);

    const Case = struct {
        header: []const u8,
        filename: []const u8,
        expected: fmt.DocumentFormat,
        has_text: bool,
    };

    const cases = [_]Case{
        .{ .header = "PK\x03\x04\x14\x00\x00\x00mimetypeapplication/epub+zip" ++ "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef", .filename = "book.epub", .expected = .epub, .has_text = true },
        .{ .header = "%PDF-1.7\n" ++ "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef", .filename = "manual.pdf", .expected = .pdf, .has_text = true },
        .{ .header = "AT&TFORM\x00\x00\x02\x00DJVU" ++ "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef", .filename = "archive.djvu", .expected = .djvu, .has_text = true },
        .{ .header = "PK\x03\x04\x14\x00\x00\x00001.webp" ++ "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef", .filename = "manga.cbz", .expected = .cbz, .has_text = false },
        .{ .header = "\x37\x7A\xBC\xAF\x27\x1C" ++ "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef", .filename = "comic.cb7", .expected = .cb7, .has_text = false },
        .{ .header = "RBKC\x01\x00\x00\x00" ++ "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef", .filename = "kokoro.rabook", .expected = .rabook, .has_text = true },
    };

    for (cases, 1..) |tc, idx| {
        try session.openFromRegistry(@intCast(idx), &registry, tc.header, tc.filename);
        try std.testing.expectEqual(tc.expected, session.meta.format);
        const provider = try session.activeProvider();
        try std.testing.expectEqual(tc.has_text, provider.capabilities().has_text_layer);

        const res = try session.renderCurrentTile(0, 0, 16, 16, &tile_buf);
        try std.testing.expectEqual(@as(usize, 256), res.bytes_written);
        try std.testing.expectEqual(fmt.crc32(tile_buf[0..256]), res.crc32);

        var metrics: facade.PageMetrics = .{};
        try provider.pageMetrics(0, &metrics);
        try std.testing.expect(metrics.width_px > 0 and metrics.height_px > 0);
    }

    session.detach();
    try std.testing.expectError(error.NoActiveDocument, session.activeProvider());
}

test "BackendHooks trait intercepts tile render and text extraction without cross-lib edits" {
    const HookState = struct {
        render_calls: u32 = 0,
        text_calls: u32 = 0,

        fn renderTile(ctx: ?*anyopaque, req: facade.TileRequest, out: []u8) facade.ReaderError!facade.TileRenderResult {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.render_calls += 1;
            const n = req.requiredBytes();
            @memset(out[0..n], 0x5A);
            return .{
                .bytes_written = n,
                .crc32 = fmt.crc32(out[0..n]),
                .width_px = req.tile_w,
                .height_px = req.tile_h,
                .pixel_format = req.pixel_format,
            };
        }

        fn extractText(ctx: ?*anyopaque, _: u32, out: []u8) facade.ReaderError!usize {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.text_calls += 1;
            const msg = "custom fw_pdf hook text";
            if (out.len < msg.len) return error.BufferTooSmall;
            @memcpy(out[0..msg.len], msg);
            return msg.len;
        }
    };

    var state: HookState = .{};
    var pdf = adapters.PdfAdapter.init(.{
        .title = "Hooked PDF",
        .page_count = 12,
        .chapter_count = 3,
        .hooks = .{
            .ctx = @ptrCast(&state),
            .render_tile = HookState.renderTile,
            .extract_text = HookState.extractText,
        },
    });

    var session: facade.DocumentSession = .{};
    try session.attach(99, pdf.provider());
    try session.goToPage(5);

    var tile: [128]u8 = @splat(0);
    session.pixel_format = .gray4;
    const res = try session.renderCurrentTile(0, 0, 16, 16, &tile);
    try std.testing.expectEqual(@as(usize, 128), res.bytes_written);
    try std.testing.expectEqual(@as(u8, 0x5A), tile[0]);
    try std.testing.expectEqual(@as(u32, 1), state.render_calls);

    var text: [64]u8 = undefined;
    const provider = try session.activeProvider();
    const tlen = try provider.extractText(5, &text);
    try std.testing.expectEqualStrings("custom fw_pdf hook text", text[0..tlen]);
    try std.testing.expectEqual(@as(u32, 1), state.text_calls);

    var toc: facade.TocEntry = .{};
    try provider.tocEntry(1, &toc);
    try std.testing.expectEqualStrings("Section 2", toc.title.slice());
    try std.testing.expectError(error.TocOutOfRange, provider.tocEntry(9, &toc));
}

test "ComicAdapter spread detection and pixel format packing" {
    var cbz = adapters.ComicAdapter.init(.cbz, .{
        .page_count = 32,
        .reading_direction = .rtl,
    });
    const provider = cbz.provider();

    var m0: facade.PageMetrics = .{};
    var m16: facade.PageMetrics = .{};
    try provider.pageMetrics(0, &m0);
    try provider.pageMetrics(16, &m16);
    try std.testing.expect(!m0.is_spread);
    try std.testing.expect(m16.is_spread);
    try std.testing.expectEqual(m0.width_px * 2, m16.width_px);

    var mono_buf: [32]u8 = @splat(0);
    const mono_res = try provider.renderTile(.{
        .page_index = 1,
        .tile_x = 0,
        .tile_y = 0,
        .tile_w = 16,
        .tile_h = 16,
        .pixel_format = .mono1,
    }, &mono_buf);
    try std.testing.expectEqual(@as(usize, 32), mono_res.bytes_written);
}
