//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1795: Unified multi-format document facade dispatching across EPUB,
//! PDF, DjVu, CBZ/CB7, and `.rabook` via zero-heap freestanding provider traits.
//! Tag: [Ring 2 / App Lib] {World: NS}

const std = @import("std");
const fmt = @import("format.zig");

pub const DocumentFormat = fmt.DocumentFormat;
pub const FormatCapabilities = fmt.FormatCapabilities;
pub const ReadingDirection = fmt.ReadingDirection;
pub const PixelFormat = fmt.PixelFormat;

/// Unified error set returned across all reader facade and adapter operations.
pub const ReaderError = error{
    UnsupportedFormat,
    FormatRegistryFull,
    InvalidDocument,
    PageOutOfRange,
    TocOutOfRange,
    InvalidTileRegion,
    BufferTooSmall,
    NoTextLayer,
    NoWordAtPoint,
    BackendIoError,
    NoActiveDocument,
};

/// Bounded UTF-8 string helper stored inline without heap allocation.
pub fn BoundedStr(comptime capacity: usize) type {
    return struct {
        const Self = @This();

        buf: [capacity]u8 = @splat(0),
        len: u16 = 0,

        pub fn set(self: *Self, text: []const u8) void {
            const n = @min(text.len, capacity);
            @memcpy(self.buf[0..n], text[0..n]);
            self.len = @intCast(n);
        }

        pub fn slice(self: *const Self) []const u8 {
            return self.buf[0..self.len];
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.len == 0;
        }
    };
}

/// Unified metadata common to EPUB, PDF, DjVu, CBZ/CB7, and `.rabook`.
pub const DocumentMetadata = struct {
    format: DocumentFormat = .unknown,
    reading_direction: ReadingDirection = .ltr,
    page_count: u32 = 0,
    chapter_count: u32 = 0,
    title: BoundedStr(128) = .{},
    author: BoundedStr(96) = .{},
    language: BoundedStr(16) = .{},
    identifier: BoundedStr(64) = .{},
};

/// Geometry and layout attributes of a single document page.
pub const PageMetrics = struct {
    page_index: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    dpi: u16 = 227,
    rotation_deg: u16 = 0,
    crop_left: u16 = 0,
    crop_top: u16 = 0,
    crop_right: u16 = 0,
    crop_bottom: u16 = 0,
    has_text: bool = false,
    is_spread: bool = false,
};

/// Hierarchical table-of-contents entry.
pub const TocEntry = struct {
    level: u8 = 0,
    target_page: u32 = 0,
    title: BoundedStr(96) = .{},
};

/// Request describing a rectangular pixel tile to render from a document page.
pub const TileRequest = struct {
    page_index: u32,
    tile_x: u16,
    tile_y: u16,
    tile_w: u16,
    tile_h: u16,
    zoom_q8_8: u16 = 256,
    pixel_format: PixelFormat = .gray8,
    margin_auto_crop: bool = false,

    /// Required output buffer size in bytes.
    pub fn requiredBytes(self: TileRequest) usize {
        return self.pixel_format.byteSize(self.tile_w, self.tile_h);
    }

    /// Validate tile dimensions are non-zero.
    pub fn validate(self: TileRequest) ReaderError!void {
        if (self.tile_w == 0 or self.tile_h == 0 or self.zoom_q8_8 == 0) {
            return error.InvalidTileRegion;
        }
    }
};

/// Metadata returned after rendering a tile into a caller-owned pixel buffer.
pub const TileRenderResult = struct {
    bytes_written: usize = 0,
    crc32: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixel_format: PixelFormat = .gray8,
};

/// Zero-heap runtime-polymorphic document provider trait (vtable interface).
pub const DocumentProvider = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        format: *const fn (ctx: *anyopaque) DocumentFormat,
        capabilities: *const fn (ctx: *anyopaque) FormatCapabilities,
        metadata: *const fn (ctx: *anyopaque, out: *DocumentMetadata) ReaderError!void,
        pageCount: *const fn (ctx: *anyopaque) u32,
        pageMetrics: *const fn (ctx: *anyopaque, page_index: u32, out: *PageMetrics) ReaderError!void,
        tocCount: *const fn (ctx: *anyopaque) u32,
        tocEntry: *const fn (ctx: *anyopaque, index: u32, out: *TocEntry) ReaderError!void,
        renderTile: *const fn (ctx: *anyopaque, req: TileRequest, out_pixels: []u8) ReaderError!TileRenderResult,
        extractText: *const fn (ctx: *anyopaque, page_index: u32, out_utf8: []u8) ReaderError!usize,
        hitTestWord: *const fn (ctx: *anyopaque, page_index: u32, x_px: u16, y_px: u16, out_word: []u8) ReaderError!usize,
        close: *const fn (ctx: *anyopaque) void,
    };

    pub fn format(self: DocumentProvider) DocumentFormat {
        return self.vtable.format(self.ctx);
    }

    pub fn capabilities(self: DocumentProvider) FormatCapabilities {
        return self.vtable.capabilities(self.ctx);
    }

    pub fn metadata(self: DocumentProvider, out: *DocumentMetadata) ReaderError!void {
        return self.vtable.metadata(self.ctx, out);
    }

    pub fn pageCount(self: DocumentProvider) u32 {
        return self.vtable.pageCount(self.ctx);
    }

    pub fn pageMetrics(self: DocumentProvider, page_index: u32, out: *PageMetrics) ReaderError!void {
        return self.vtable.pageMetrics(self.ctx, page_index, out);
    }

    pub fn tocCount(self: DocumentProvider) u32 {
        return self.vtable.tocCount(self.ctx);
    }

    pub fn tocEntry(self: DocumentProvider, index: u32, out: *TocEntry) ReaderError!void {
        return self.vtable.tocEntry(self.ctx, index, out);
    }

    pub fn renderTile(self: DocumentProvider, req: TileRequest, out_pixels: []u8) ReaderError!TileRenderResult {
        try req.validate();
        if (out_pixels.len < req.requiredBytes()) return error.BufferTooSmall;
        return self.vtable.renderTile(self.ctx, req, out_pixels);
    }

    pub fn extractText(self: DocumentProvider, page_index: u32, out_utf8: []u8) ReaderError!usize {
        return self.vtable.extractText(self.ctx, page_index, out_utf8);
    }

    pub fn hitTestWord(
        self: DocumentProvider,
        page_index: u32,
        x_px: u16,
        y_px: u16,
        out_word: []u8,
    ) ReaderError!usize {
        return self.vtable.hitTestWord(self.ctx, page_index, x_px, y_px, out_word);
    }

    pub fn close(self: DocumentProvider) void {
        self.vtable.close(self.ctx);
    }
};

/// Build a `DocumentProvider` vtable automatically from any concrete adapter `T`.
pub fn makeProvider(comptime T: type, instance: *T) DocumentProvider {
    const gen = struct {
        fn cast(ctx: *anyopaque) *T {
            return @ptrCast(@alignCast(ctx));
        }
        fn formatFn(ctx: *anyopaque) DocumentFormat {
            return cast(ctx).format();
        }
        fn capsFn(ctx: *anyopaque) FormatCapabilities {
            return cast(ctx).capabilities();
        }
        fn metaFn(ctx: *anyopaque, out: *DocumentMetadata) ReaderError!void {
            return cast(ctx).metadata(out);
        }
        fn pageCountFn(ctx: *anyopaque) u32 {
            return cast(ctx).pageCount();
        }
        fn pageMetricsFn(ctx: *anyopaque, page_index: u32, out: *PageMetrics) ReaderError!void {
            return cast(ctx).pageMetrics(page_index, out);
        }
        fn tocCountFn(ctx: *anyopaque) u32 {
            return cast(ctx).tocCount();
        }
        fn tocEntryFn(ctx: *anyopaque, index: u32, out: *TocEntry) ReaderError!void {
            return cast(ctx).tocEntry(index, out);
        }
        fn renderTileFn(ctx: *anyopaque, req: TileRequest, out_pixels: []u8) ReaderError!TileRenderResult {
            return cast(ctx).renderTile(req, out_pixels);
        }
        fn extractTextFn(ctx: *anyopaque, page_index: u32, out_utf8: []u8) ReaderError!usize {
            return cast(ctx).extractText(page_index, out_utf8);
        }
        fn hitTestWordFn(ctx: *anyopaque, page_index: u32, x_px: u16, y_px: u16, out_word: []u8) ReaderError!usize {
            return cast(ctx).hitTestWord(page_index, x_px, y_px, out_word);
        }
        fn closeFn(ctx: *anyopaque) void {
            cast(ctx).close();
        }

        const vtable: DocumentProvider.VTable = .{
            .format = formatFn,
            .capabilities = capsFn,
            .metadata = metaFn,
            .pageCount = pageCountFn,
            .pageMetrics = pageMetricsFn,
            .tocCount = tocCountFn,
            .tocEntry = tocEntryFn,
            .renderTile = renderTileFn,
            .extractText = extractTextFn,
            .hitTestWord = hitTestWordFn,
            .close = closeFn,
        };
    };
    return .{
        .ctx = @ptrCast(instance),
        .vtable = &gen.vtable,
    };
}

/// Pluggable opener entry allowing `FormatRegistry` to dispatch by detected format.
pub const FormatOpener = struct {
    format: DocumentFormat,
    ctx: *anyopaque,
    open_fn: *const fn (ctx: *anyopaque, data: []const u8, filename: []const u8) ReaderError!DocumentProvider,
};

/// Fixed-capacity registry mapping `DocumentFormat` -> opener callback.
pub const FormatRegistry = struct {
    pub const max_openers: usize = 8;

    entries: [max_openers]?FormatOpener = @splat(null),
    count: usize = 0,

    pub fn register(self: *FormatRegistry, opener: FormatOpener) ReaderError!void {
        for (&self.entries) |*slot| {
            if (slot.*) |existing| {
                if (existing.format == opener.format) {
                    slot.* = opener;
                    return;
                }
            }
        }
        if (self.count >= max_openers) return error.FormatRegistryFull;
        self.entries[self.count] = opener;
        self.count += 1;
    }

    pub fn openDetected(
        self: *const FormatRegistry,
        data: []const u8,
        filename_hint: []const u8,
    ) ReaderError!DocumentProvider {
        const detected = fmt.detectFormat(data, filename_hint);
        if (detected == .unknown) return error.UnsupportedFormat;
        return self.openAs(detected, data, filename_hint);
    }

    pub fn openAs(
        self: *const FormatRegistry,
        target: DocumentFormat,
        data: []const u8,
        filename_hint: []const u8,
    ) ReaderError!DocumentProvider {
        for (self.entries[0..self.count]) |maybe_entry| {
            const entry = maybe_entry orelse continue;
            if (entry.format == target) {
                return entry.open_fn(entry.ctx, data, filename_hint);
            }
        }
        return error.UnsupportedFormat;
    }
};

/// High-level unified reader session managing navigation, viewport state, and dispatch.
pub const DocumentSession = struct {
    doc_id: u32 = 0,
    provider: ?DocumentProvider = null,
    meta: DocumentMetadata = .{},
    current_page: u32 = 0,
    zoom_q8_8: u16 = 256,
    margin_auto_crop: bool = false,
    pixel_format: PixelFormat = .gray8,

    /// Attach an already-opened provider and load its metadata.
    pub fn attach(self: *DocumentSession, doc_id: u32, provider: DocumentProvider) ReaderError!void {
        if (self.provider) |prev| prev.close();
        var meta: DocumentMetadata = .{};
        try provider.metadata(&meta);
        self.doc_id = doc_id;
        self.provider = provider;
        self.meta = meta;
        self.current_page = 0;
        self.zoom_q8_8 = 256;
    }

    /// Auto-detect format via `registry`, open provider, and attach to session.
    pub fn openFromRegistry(
        self: *DocumentSession,
        doc_id: u32,
        registry: *const FormatRegistry,
        data: []const u8,
        filename_hint: []const u8,
    ) ReaderError!void {
        const provider = try registry.openDetected(data, filename_hint);
        try self.attach(doc_id, provider);
    }

    pub fn detach(self: *DocumentSession) void {
        if (self.provider) |prev| prev.close();
        self.provider = null;
        self.meta = .{};
        self.current_page = 0;
    }

    pub fn activeProvider(self: *const DocumentSession) ReaderError!DocumentProvider {
        return self.provider orelse error.NoActiveDocument;
    }

    pub fn goToPage(self: *DocumentSession, page_index: u32) ReaderError!void {
        const p = try self.activeProvider();
        const total = p.pageCount();
        if (total == 0 or page_index >= total) return error.PageOutOfRange;
        self.current_page = page_index;
    }

    pub fn nextPage(self: *DocumentSession) ReaderError!bool {
        const p = try self.activeProvider();
        const total = p.pageCount();
        if (self.current_page + 1 >= total) return false;
        self.current_page += 1;
        return true;
    }

    pub fn prevPage(self: *DocumentSession) ReaderError!bool {
        _ = try self.activeProvider();
        if (self.current_page == 0) return false;
        self.current_page -= 1;
        return true;
    }

    /// Progress in basis points (`0..10000`, where `10000 == 100.00%`).
    pub fn progressBps(self: *const DocumentSession) u16 {
        const total = self.meta.page_count;
        if (total == 0) return 0;
        if (total == 1) return 10_000;
        const clamped = @min(self.current_page, total - 1);
        const scaled: u64 = (@as(u64, clamped) * 10_000) / @as(u64, total - 1);
        return @intCast(scaled);
    }

    /// Render a viewport tile for the current page using session settings.
    pub fn renderCurrentTile(
        self: *const DocumentSession,
        tile_x: u16,
        tile_y: u16,
        tile_w: u16,
        tile_h: u16,
        out_pixels: []u8,
    ) ReaderError!TileRenderResult {
        const p = try self.activeProvider();
        return p.renderTile(.{
            .page_index = self.current_page,
            .tile_x = tile_x,
            .tile_y = tile_y,
            .tile_w = tile_w,
            .tile_h = tile_h,
            .zoom_q8_8 = self.zoom_q8_8,
            .pixel_format = self.pixel_format,
            .margin_auto_crop = self.margin_auto_crop,
        }, out_pixels);
    }

    /// Resolve a tap coordinate on the current page to a UTF-8 word for dictionary lookup.
    pub fn wordAtTap(self: *const DocumentSession, x_px: u16, y_px: u16, out_word: []u8) ReaderError!usize {
        const p = try self.activeProvider();
        return p.hitTestWord(self.current_page, x_px, y_px, out_word);
    }
};

// --- tests ---

const DummyAdapter = struct {
    pages: u32 = 3,
    closed: bool = false,

    fn format(_: *DummyAdapter) DocumentFormat {
        return .epub;
    }
    fn capabilities(_: *DummyAdapter) FormatCapabilities {
        return DocumentFormat.epub.defaultCapabilities();
    }
    fn metadata(self: *DummyAdapter, out: *DocumentMetadata) ReaderError!void {
        out.format = .epub;
        out.page_count = self.pages;
        out.title.set("Dummy Book");
    }
    fn pageCount(self: *DummyAdapter) u32 {
        return self.pages;
    }
    fn pageMetrics(self: *DummyAdapter, page_index: u32, out: *PageMetrics) ReaderError!void {
        if (page_index >= self.pages) return error.PageOutOfRange;
        out.* = .{ .page_index = page_index, .width_px = 600, .height_px = 800, .has_text = true };
    }
    fn tocCount(_: *DummyAdapter) u32 {
        return 1;
    }
    fn tocEntry(_: *DummyAdapter, index: u32, out: *TocEntry) ReaderError!void {
        if (index != 0) return error.TocOutOfRange;
        out.level = 0;
        out.target_page = 0;
        out.title.set("Chapter 1");
    }
    fn renderTile(self: *DummyAdapter, req: TileRequest, out_pixels: []u8) ReaderError!TileRenderResult {
        if (req.page_index >= self.pages) return error.PageOutOfRange;
        const n = req.requiredBytes();
        @memset(out_pixels[0..n], 0xEE);
        return .{
            .bytes_written = n,
            .crc32 = fmt.crc32(out_pixels[0..n]),
            .width_px = req.tile_w,
            .height_px = req.tile_h,
            .pixel_format = req.pixel_format,
        };
    }
    fn extractText(self: *DummyAdapter, page_index: u32, out_utf8: []u8) ReaderError!usize {
        if (page_index >= self.pages) return error.PageOutOfRange;
        const text = "hello world";
        if (out_utf8.len < text.len) return error.BufferTooSmall;
        @memcpy(out_utf8[0..text.len], text);
        return text.len;
    }
    fn hitTestWord(_: *DummyAdapter, _: u32, _: u16, _: u16, out_word: []u8) ReaderError!usize {
        const word = "hello";
        if (out_word.len < word.len) return error.BufferTooSmall;
        @memcpy(out_word[0..word.len], word);
        return word.len;
    }
    fn close(self: *DummyAdapter) void {
        self.closed = true;
    }
};

test "DocumentSession navigation, progress, render, and detach" {
    var adapter: DummyAdapter = .{};
    var session: DocumentSession = .{};
    try session.attach(7, makeProvider(DummyAdapter, &adapter));

    try std.testing.expectEqualStrings("Dummy Book", session.meta.title.slice());
    try std.testing.expectEqual(@as(u16, 0), session.progressBps());
    try std.testing.expect(try session.nextPage());
    try std.testing.expectEqual(@as(u16, 5000), session.progressBps());
    try std.testing.expect(try session.nextPage());
    try std.testing.expectEqual(@as(u16, 10000), session.progressBps());
    try std.testing.expect(!(try session.nextPage()));

    var tile: [64]u8 = @splat(0);
    const res = try session.renderCurrentTile(0, 0, 8, 8, &tile);
    try std.testing.expectEqual(@as(usize, 64), res.bytes_written);
    try std.testing.expectEqual(@as(u8, 0xEE), tile[0]);

    var word: [16]u8 = undefined;
    const wlen = try session.wordAtTap(10, 10, &word);
    try std.testing.expectEqualStrings("hello", word[0..wlen]);

    session.detach();
    try std.testing.expect(adapter.closed);
}
