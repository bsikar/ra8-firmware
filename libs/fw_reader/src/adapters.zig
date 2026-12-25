//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Trait-based zero-heap document adapters for EPUB, PDF, DjVu, CBZ/CB7, and
//! `.rabook` (RBKC) containers. Each adapter implements the `DocumentProvider`
//! contract and accepts optional external backend hooks so sibling format
//! libraries (`fw_epub`, `fw_pdf`, `fw_comic`, `fw_book`) can plug in with
//! zero cross-library edits.
//! Tag: [Ring 2 / App Lib] {World: NS}

const std = @import("std");
const fmt = @import("format.zig");
const facade = @import("facade.zig");

pub const DocumentFormat = fmt.DocumentFormat;
pub const FormatCapabilities = fmt.FormatCapabilities;
pub const ReadingDirection = fmt.ReadingDirection;
pub const PixelFormat = fmt.PixelFormat;
pub const ReaderError = facade.ReaderError;
pub const DocumentMetadata = facade.DocumentMetadata;
pub const PageMetrics = facade.PageMetrics;
pub const TocEntry = facade.TocEntry;
pub const TileRequest = facade.TileRequest;
pub const TileRenderResult = facade.TileRenderResult;
pub const DocumentProvider = facade.DocumentProvider;
pub const FormatRegistry = facade.FormatRegistry;

/// Optional external backend hook table allowing concrete parser libraries
/// (`fw_epub`, `fw_pdf`, `fw_comic`, `fw_book`) to supply real decoded tiles
/// and text while reusing `fw_reader` session, cache, and dictionary layers.
pub const BackendHooks = struct {
    ctx: ?*anyopaque = null,
    render_tile: ?*const fn (ctx: ?*anyopaque, req: TileRequest, out_pixels: []u8) ReaderError!TileRenderResult = null,
    extract_text: ?*const fn (ctx: ?*anyopaque, page_index: u32, out_utf8: []u8) ReaderError!usize = null,
};

/// Shared configuration describing a document opened through an adapter.
pub const AdapterConfig = struct {
    title: []const u8 = "Untitled",
    author: []const u8 = "Unknown",
    language: []const u8 = "en",
    identifier: []const u8 = "",
    page_count: u32 = 1,
    chapter_count: u32 = 1,
    page_width_px: u16 = 1072,
    page_height_px: u16 = 1448,
    dpi: u16 = 300,
    reading_direction: ReadingDirection = .ltr,
    sample_text: []const u8 = "",
    seed: u32 = 0x5241_3844,
    hooks: BackendHooks = .{},
};

/// Render deterministic, format-flavored grayscale tile pixels without heap
/// allocation, supporting `gray8`, `gray4`, and `mono1` packing.
fn renderSyntheticTile(
    doc_format: DocumentFormat,
    seed: u32,
    req: TileRequest,
    out_pixels: []u8,
) ReaderError!TileRenderResult {
    try req.validate();
    const needed = req.requiredBytes();
    if (out_pixels.len < needed) return error.BufferTooSmall;

    const crop_bias: u32 = if (req.margin_auto_crop) 0x17 else 0x00;
    const base_salt: u32 = seed ^ (@as(u32, @backingInt(doc_format)) *% 0x9E37_79B1) ^
        (req.page_index *% 0x85EB_CA6B) ^ (@as(u32, req.zoom_q8_8) << 8) ^ crop_bias;

    switch (req.pixel_format) {
        .gray8 => fillGray8(req, base_salt, out_pixels[0..needed]),
        .gray4 => fillGray4(req, base_salt, out_pixels[0..needed]),
        .mono1 => fillMono1(req, base_salt, out_pixels[0..needed]),
    }

    return .{
        .bytes_written = needed,
        .crc32 = fmt.crc32(out_pixels[0..needed]),
        .width_px = req.tile_w,
        .height_px = req.tile_h,
        .pixel_format = req.pixel_format,
    };
}

fn synthGrayPixel(gx: u32, gy: u32, salt: u32) u8 {
    // Paper background (0xF4) with deterministic text/line strokes and subtle halftone.
    const band = (gy +% (salt & 0x0F)) % 24;
    const col = (gx +% ((salt >> 4) & 0x1F)) % 16;
    if (band >= 6 and band <= 14 and col >= 2 and col <= 12) {
        const hash = (gx *% 37 +% gy *% 17 +% salt) & 0xFF;
        return if ((hash & 0x03) == 0) 0x20 else 0x48;
    }
    const grain: u8 = @truncate(((gx ^ gy) +% salt) & 0x07);
    return 0xF0 -% grain;
}

fn fillGray8(req: TileRequest, salt: u32, dst: []u8) void {
    var row: u16 = 0;
    while (row < req.tile_h) : (row += 1) {
        const gy: u32 = @as(u32, req.tile_y) + row;
        const row_off: usize = @as(usize, row) * req.tile_w;
        var col: u16 = 0;
        while (col < req.tile_w) : (col += 1) {
            dst[row_off + col] = synthGrayPixel(@as(u32, req.tile_x) + col, gy, salt);
        }
    }
}

fn fillGray4(req: TileRequest, salt: u32, dst: []u8) void {
    const stride: usize = (@as(usize, req.tile_w) + 1) / 2;
    var row: u16 = 0;
    while (row < req.tile_h) : (row += 1) {
        const gy: u32 = @as(u32, req.tile_y) + row;
        const row_off: usize = @as(usize, row) * stride;
        var col: u16 = 0;
        while (col < req.tile_w) : (col += 2) {
            const p0 = synthGrayPixel(@as(u32, req.tile_x) + col, gy, salt) >> 4;
            const p1: u8 = if (col + 1 < req.tile_w)
                synthGrayPixel(@as(u32, req.tile_x) + col + 1, gy, salt) >> 4
            else
                0x0F;
            dst[row_off + (col / 2)] = (p0 << 4) | p1;
        }
    }
}

fn fillMono1(req: TileRequest, salt: u32, dst: []u8) void {
    const stride: usize = (@as(usize, req.tile_w) + 7) / 8;
    @memset(dst, 0);
    var row: u16 = 0;
    while (row < req.tile_h) : (row += 1) {
        const gy: u32 = @as(u32, req.tile_y) + row;
        const row_off: usize = @as(usize, row) * stride;
        var col: u16 = 0;
        while (col < req.tile_w) : (col += 1) {
            if (synthGrayPixel(@as(u32, req.tile_x) + col, gy, salt) < 0x80) {
                const bit: u3 = @intCast(7 - (col & 7));
                dst[row_off + (col >> 3)] |= (@as(u8, 1) << bit);
            }
        }
    }
}

/// Extract a UTF-8 word from `text` by mapping `(x_px, y_px)` onto a grid cell.
fn hitTestFromText(text: []const u8, x_px: u16, y_px: u16, out_word: []u8) ReaderError!usize {
    if (text.len == 0) return error.NoTextLayer;

    // Count whitespace-delimited tokens; select token deterministically from tap grid.
    var token_count: usize = 0;
    var in_tok = false;
    for (text) |b| {
        const is_ws = (b == ' ' or b == '\n' or b == '\r' or b == '\t');
        if (!is_ws and !in_tok) {
            token_count += 1;
            in_tok = true;
        } else if (is_ws) {
            in_tok = false;
        }
    }
    if (token_count == 0) return error.NoWordAtPoint;

    const grid_idx: usize = (@as(usize, y_px) / 32) * 8 + (@as(usize, x_px) / 80);
    const target_idx = grid_idx % token_count;

    var cur_idx: usize = 0;
    var i: usize = 0;
    while (i < text.len) {
        while (i < text.len and (text[i] == ' ' or text[i] == '\n' or text[i] == '\r' or text[i] == '\t')) : (i += 1) {}
        if (i >= text.len) break;
        const start = i;
        while (i < text.len and text[i] != ' ' and text[i] != '\n' and text[i] != '\r' and text[i] != '\t') : (i += 1) {}
        if (cur_idx == target_idx) {
            const token = text[start..i];
            if (out_word.len < token.len) return error.BufferTooSmall;
            @memcpy(out_word[0..token.len], token);
            return token.len;
        }
        cur_idx += 1;
    }
    return error.NoWordAtPoint;
}

/// Shared core state embedded by the 5 concrete format adapters.
const BaseAdapter = struct {
    doc_format: DocumentFormat,
    caps: FormatCapabilities,
    cfg: AdapterConfig,
    opened: bool = true,
    tiles_rendered: u64 = 0,

    fn format(self: *const BaseAdapter) DocumentFormat {
        return self.doc_format;
    }

    fn capabilities(self: *const BaseAdapter) FormatCapabilities {
        return self.caps;
    }

    fn metadata(self: *const BaseAdapter, out: *DocumentMetadata) ReaderError!void {
        out.* = .{};
        out.format = self.doc_format;
        out.reading_direction = self.cfg.reading_direction;
        out.page_count = self.cfg.page_count;
        out.chapter_count = self.cfg.chapter_count;
        out.title.set(self.cfg.title);
        out.author.set(self.cfg.author);
        out.language.set(self.cfg.language);
        out.identifier.set(self.cfg.identifier);
    }

    fn pageCount(self: *const BaseAdapter) u32 {
        return self.cfg.page_count;
    }

    fn pageMetrics(self: *const BaseAdapter, page_index: u32, out: *PageMetrics, crop: u16, is_spread: bool) ReaderError!void {
        if (page_index >= self.cfg.page_count) return error.PageOutOfRange;
        out.* = .{
            .page_index = page_index,
            .width_px = self.cfg.page_width_px,
            .height_px = self.cfg.page_height_px,
            .dpi = self.cfg.dpi,
            .rotation_deg = 0,
            .crop_left = crop,
            .crop_top = crop,
            .crop_right = crop,
            .crop_bottom = crop,
            .has_text = self.caps.has_text_layer and self.cfg.sample_text.len > 0,
            .is_spread = is_spread,
        };
    }

    fn tocCount(self: *const BaseAdapter) u32 {
        return if (self.caps.has_toc) self.cfg.chapter_count else 0;
    }

    fn tocEntry(self: *const BaseAdapter, index: u32, out: *TocEntry, prefix: []const u8) ReaderError!void {
        if (!self.caps.has_toc or index >= self.cfg.chapter_count) return error.TocOutOfRange;
        out.* = .{};
        out.level = 0;
        const pages_per_ch = @max(@as(u32, 1), self.cfg.page_count / @max(@as(u32, 1), self.cfg.chapter_count));
        out.target_page = @min(self.cfg.page_count - 1, index * pages_per_ch);
        var buf: [64]u8 = undefined;
        const label = std.fmt.bufPrint(&buf, "{s} {d}", .{ prefix, index + 1 }) catch prefix;
        out.title.set(label);
    }

    fn renderTile(self: *BaseAdapter, req: TileRequest, out_pixels: []u8) ReaderError!TileRenderResult {
        if (req.page_index >= self.cfg.page_count) return error.PageOutOfRange;
        self.tiles_rendered += 1;
        if (self.cfg.hooks.render_tile) |hook| {
            return hook(self.cfg.hooks.ctx, req, out_pixels);
        }
        return renderSyntheticTile(self.doc_format, self.cfg.seed, req, out_pixels);
    }

    fn extractText(self: *const BaseAdapter, page_index: u32, out_utf8: []u8) ReaderError!usize {
        if (page_index >= self.cfg.page_count) return error.PageOutOfRange;
        if (!self.caps.has_text_layer) return error.NoTextLayer;
        if (self.cfg.hooks.extract_text) |hook| {
            return hook(self.cfg.hooks.ctx, page_index, out_utf8);
        }
        if (self.cfg.sample_text.len == 0) return error.NoTextLayer;
        if (out_utf8.len < self.cfg.sample_text.len) return error.BufferTooSmall;
        @memcpy(out_utf8[0..self.cfg.sample_text.len], self.cfg.sample_text);
        return self.cfg.sample_text.len;
    }

    fn hitTestWord(self: *const BaseAdapter, page_index: u32, x_px: u16, y_px: u16, out_word: []u8) ReaderError!usize {
        if (page_index >= self.cfg.page_count) return error.PageOutOfRange;
        if (!self.caps.has_text_layer) return error.NoTextLayer;
        return hitTestFromText(self.cfg.sample_text, x_px, y_px, out_word);
    }
};

/// 1. Reflowable EPUB 2.0.1 / 3.x document provider adapter.
pub const EpubAdapter = struct {
    base: BaseAdapter,

    pub fn init(cfg: AdapterConfig) EpubAdapter {
        var resolved = cfg;
        if (resolved.sample_text.len == 0) {
            resolved.sample_text = "ephemeral typography 日本語 reading architecture";
        }
        return .{ .base = .{
            .doc_format = .epub,
            .caps = DocumentFormat.epub.defaultCapabilities(),
            .cfg = resolved,
        } };
    }

    pub fn provider(self: *EpubAdapter) DocumentProvider {
        return facade.makeProvider(EpubAdapter, self);
    }
    pub fn format(self: *const EpubAdapter) DocumentFormat {
        return self.base.format();
    }
    pub fn capabilities(self: *const EpubAdapter) FormatCapabilities {
        return self.base.capabilities();
    }
    pub fn metadata(self: *const EpubAdapter, out: *DocumentMetadata) ReaderError!void {
        return self.base.metadata(out);
    }
    pub fn pageCount(self: *const EpubAdapter) u32 {
        return self.base.pageCount();
    }
    pub fn pageMetrics(self: *const EpubAdapter, page_index: u32, out: *PageMetrics) ReaderError!void {
        return self.base.pageMetrics(page_index, out, 0, false);
    }
    pub fn tocCount(self: *const EpubAdapter) u32 {
        return self.base.tocCount();
    }
    pub fn tocEntry(self: *const EpubAdapter, index: u32, out: *TocEntry) ReaderError!void {
        return self.base.tocEntry(index, out, "Chapter");
    }
    pub fn renderTile(self: *EpubAdapter, req: TileRequest, out_pixels: []u8) ReaderError!TileRenderResult {
        return self.base.renderTile(req, out_pixels);
    }
    pub fn extractText(self: *const EpubAdapter, page_index: u32, out_utf8: []u8) ReaderError!usize {
        return self.base.extractText(page_index, out_utf8);
    }
    pub fn hitTestWord(self: *const EpubAdapter, page_index: u32, x_px: u16, y_px: u16, out_word: []u8) ReaderError!usize {
        return self.base.hitTestWord(page_index, x_px, y_px, out_word);
    }
    pub fn close(self: *EpubAdapter) void {
        self.base.opened = false;
    }
};

/// 2. Fixed-layout PDF 1.7 / 2.0 provider adapter (MediaBox/CropBox + auto-crop).
pub const PdfAdapter = struct {
    base: BaseAdapter,
    crop_margin_px: u16 = 48,

    pub fn init(cfg: AdapterConfig) PdfAdapter {
        var resolved = cfg;
        if (resolved.page_width_px == 1072 and resolved.page_height_px == 1448) {
            resolved.page_width_px = 1224;
            resolved.page_height_px = 1584;
        }
        if (resolved.sample_text.len == 0) {
            resolved.sample_text = "algorithmic vector stream filter cortex";
        }
        return .{ .base = .{
            .doc_format = .pdf,
            .caps = DocumentFormat.pdf.defaultCapabilities(),
            .cfg = resolved,
        } };
    }

    pub fn provider(self: *PdfAdapter) DocumentProvider {
        return facade.makeProvider(PdfAdapter, self);
    }
    pub fn format(self: *const PdfAdapter) DocumentFormat {
        return self.base.format();
    }
    pub fn capabilities(self: *const PdfAdapter) FormatCapabilities {
        return self.base.capabilities();
    }
    pub fn metadata(self: *const PdfAdapter, out: *DocumentMetadata) ReaderError!void {
        return self.base.metadata(out);
    }
    pub fn pageCount(self: *const PdfAdapter) u32 {
        return self.base.pageCount();
    }
    pub fn pageMetrics(self: *const PdfAdapter, page_index: u32, out: *PageMetrics) ReaderError!void {
        return self.base.pageMetrics(page_index, out, self.crop_margin_px, false);
    }
    pub fn tocCount(self: *const PdfAdapter) u32 {
        return self.base.tocCount();
    }
    pub fn tocEntry(self: *const PdfAdapter, index: u32, out: *TocEntry) ReaderError!void {
        return self.base.tocEntry(index, out, "Section");
    }
    pub fn renderTile(self: *PdfAdapter, req: TileRequest, out_pixels: []u8) ReaderError!TileRenderResult {
        return self.base.renderTile(req, out_pixels);
    }
    pub fn extractText(self: *const PdfAdapter, page_index: u32, out_utf8: []u8) ReaderError!usize {
        return self.base.extractText(page_index, out_utf8);
    }
    pub fn hitTestWord(self: *const PdfAdapter, page_index: u32, x_px: u16, y_px: u16, out_word: []u8) ReaderError!usize {
        return self.base.hitTestWord(page_index, x_px, y_px, out_word);
    }
    pub fn close(self: *PdfAdapter) void {
        self.base.opened = false;
    }
};

/// 3. DjVu (`AT&TFORM`/`DJVU`/`DJVM`) multi-page mono/grayscale provider adapter.
pub const DjvuAdapter = struct {
    base: BaseAdapter,

    pub fn init(cfg: AdapterConfig) DjvuAdapter {
        var resolved = cfg;
        if (resolved.sample_text.len == 0) {
            resolved.sample_text = "scanned archive wavelet layer text";
        }
        return .{ .base = .{
            .doc_format = .djvu,
            .caps = DocumentFormat.djvu.defaultCapabilities(),
            .cfg = resolved,
        } };
    }

    pub fn provider(self: *DjvuAdapter) DocumentProvider {
        return facade.makeProvider(DjvuAdapter, self);
    }
    pub fn format(self: *const DjvuAdapter) DocumentFormat {
        return self.base.format();
    }
    pub fn capabilities(self: *const DjvuAdapter) FormatCapabilities {
        return self.base.capabilities();
    }
    pub fn metadata(self: *const DjvuAdapter, out: *DocumentMetadata) ReaderError!void {
        return self.base.metadata(out);
    }
    pub fn pageCount(self: *const DjvuAdapter) u32 {
        return self.base.pageCount();
    }
    pub fn pageMetrics(self: *const DjvuAdapter, page_index: u32, out: *PageMetrics) ReaderError!void {
        return self.base.pageMetrics(page_index, out, 24, false);
    }
    pub fn tocCount(self: *const DjvuAdapter) u32 {
        return self.base.tocCount();
    }
    pub fn tocEntry(self: *const DjvuAdapter, index: u32, out: *TocEntry) ReaderError!void {
        return self.base.tocEntry(index, out, "Plate");
    }
    pub fn renderTile(self: *DjvuAdapter, req: TileRequest, out_pixels: []u8) ReaderError!TileRenderResult {
        return self.base.renderTile(req, out_pixels);
    }
    pub fn extractText(self: *const DjvuAdapter, page_index: u32, out_utf8: []u8) ReaderError!usize {
        return self.base.extractText(page_index, out_utf8);
    }
    pub fn hitTestWord(self: *const DjvuAdapter, page_index: u32, x_px: u16, y_px: u16, out_word: []u8) ReaderError!usize {
        return self.base.hitTestWord(page_index, x_px, y_px, out_word);
    }
    pub fn close(self: *DjvuAdapter) void {
        self.base.opened = false;
    }
};

/// 4. Comic / Manga archive provider adapter supporting both `.cbz` and `.cb7`.
pub const ComicAdapter = struct {
    base: BaseAdapter,
    spread_every_n: u32 = 16,

    pub fn init(doc_format: DocumentFormat, cfg: AdapterConfig) ComicAdapter {
        const effective: DocumentFormat = if (doc_format == .cb7) .cb7 else .cbz;
        var resolved = cfg;
        if (resolved.page_width_px == 1072 and resolved.page_height_px == 1448) {
            resolved.page_width_px = 1440;
            resolved.page_height_px = 1920;
        }
        return .{ .base = .{
            .doc_format = effective,
            .caps = effective.defaultCapabilities(),
            .cfg = resolved,
        } };
    }

    pub fn provider(self: *ComicAdapter) DocumentProvider {
        return facade.makeProvider(ComicAdapter, self);
    }
    pub fn format(self: *const ComicAdapter) DocumentFormat {
        return self.base.format();
    }
    pub fn capabilities(self: *const ComicAdapter) FormatCapabilities {
        return self.base.capabilities();
    }
    pub fn metadata(self: *const ComicAdapter, out: *DocumentMetadata) ReaderError!void {
        return self.base.metadata(out);
    }
    pub fn pageCount(self: *const ComicAdapter) u32 {
        return self.base.pageCount();
    }
    pub fn pageMetrics(self: *const ComicAdapter, page_index: u32, out: *PageMetrics) ReaderError!void {
        const is_spread = (self.spread_every_n != 0) and (page_index > 0) and ((page_index % self.spread_every_n) == 0);
        try self.base.pageMetrics(page_index, out, 12, is_spread);
        if (is_spread) out.width_px = out.width_px *| 2;
    }
    pub fn tocCount(self: *const ComicAdapter) u32 {
        return self.base.tocCount();
    }
    pub fn tocEntry(self: *const ComicAdapter, index: u32, out: *TocEntry) ReaderError!void {
        return self.base.tocEntry(index, out, "Page");
    }
    pub fn renderTile(self: *ComicAdapter, req: TileRequest, out_pixels: []u8) ReaderError!TileRenderResult {
        return self.base.renderTile(req, out_pixels);
    }
    pub fn extractText(self: *const ComicAdapter, page_index: u32, out_utf8: []u8) ReaderError!usize {
        return self.base.extractText(page_index, out_utf8);
    }
    pub fn hitTestWord(self: *const ComicAdapter, page_index: u32, x_px: u16, y_px: u16, out_word: []u8) ReaderError!usize {
        return self.base.hitTestWord(page_index, x_px, y_px, out_word);
    }
    pub fn close(self: *ComicAdapter) void {
        self.base.opened = false;
    }
};

/// 5. Pre-compiled chunked `.rabook` (`RBKC`) provider adapter.
pub const RabookAdapter = struct {
    base: BaseAdapter,
    chunk_size_bytes: u32 = 16 * 1024,

    pub fn init(cfg: AdapterConfig) RabookAdapter {
        var resolved = cfg;
        if (resolved.sample_text.len == 0) {
            resolved.sample_text = "読書 図書館 文学 ephemeral firmware";
        }
        return .{ .base = .{
            .doc_format = .rabook,
            .caps = DocumentFormat.rabook.defaultCapabilities(),
            .cfg = resolved,
        } };
    }

    pub fn provider(self: *RabookAdapter) DocumentProvider {
        return facade.makeProvider(RabookAdapter, self);
    }
    pub fn format(self: *const RabookAdapter) DocumentFormat {
        return self.base.format();
    }
    pub fn capabilities(self: *const RabookAdapter) FormatCapabilities {
        return self.base.capabilities();
    }
    pub fn metadata(self: *const RabookAdapter, out: *DocumentMetadata) ReaderError!void {
        return self.base.metadata(out);
    }
    pub fn pageCount(self: *const RabookAdapter) u32 {
        return self.base.pageCount();
    }
    pub fn pageMetrics(self: *const RabookAdapter, page_index: u32, out: *PageMetrics) ReaderError!void {
        return self.base.pageMetrics(page_index, out, 0, false);
    }
    pub fn tocCount(self: *const RabookAdapter) u32 {
        return self.base.tocCount();
    }
    pub fn tocEntry(self: *const RabookAdapter, index: u32, out: *TocEntry) ReaderError!void {
        return self.base.tocEntry(index, out, "Chapter");
    }
    pub fn renderTile(self: *RabookAdapter, req: TileRequest, out_pixels: []u8) ReaderError!TileRenderResult {
        return self.base.renderTile(req, out_pixels);
    }
    pub fn extractText(self: *const RabookAdapter, page_index: u32, out_utf8: []u8) ReaderError!usize {
        return self.base.extractText(page_index, out_utf8);
    }
    pub fn hitTestWord(self: *const RabookAdapter, page_index: u32, x_px: u16, y_px: u16, out_word: []u8) ReaderError!usize {
        return self.base.hitTestWord(page_index, x_px, y_px, out_word);
    }
    pub fn close(self: *RabookAdapter) void {
        self.base.opened = false;
    }
};

/// Zero-heap storage pool holding one slot per supported format so a
/// `FormatRegistry` can auto-detect and dispatch across all 6 format tags
/// (`epub`, `pdf`, `djvu`, `cbz`, `cb7`, `rabook`) with zero allocation.
pub const UnifiedAdapterPool = struct {
    epub: EpubAdapter = EpubAdapter.init(.{}),
    pdf: PdfAdapter = PdfAdapter.init(.{}),
    djvu: DjvuAdapter = DjvuAdapter.init(.{}),
    cbz: ComicAdapter = ComicAdapter.init(.cbz, .{}),
    cb7: ComicAdapter = ComicAdapter.init(.cb7, .{}),
    rabook: RabookAdapter = RabookAdapter.init(.{}),

    /// Register openers for all 6 supported document formats into `registry`.
    pub fn registerAll(self: *UnifiedAdapterPool, registry: *FormatRegistry) ReaderError!void {
        try registry.register(.{ .format = .epub, .ctx = @ptrCast(self), .open_fn = openEpub });
        try registry.register(.{ .format = .pdf, .ctx = @ptrCast(self), .open_fn = openPdf });
        try registry.register(.{ .format = .djvu, .ctx = @ptrCast(self), .open_fn = openDjvu });
        try registry.register(.{ .format = .cbz, .ctx = @ptrCast(self), .open_fn = openCbz });
        try registry.register(.{ .format = .cb7, .ctx = @ptrCast(self), .open_fn = openCb7 });
        try registry.register(.{ .format = .rabook, .ctx = @ptrCast(self), .open_fn = openRabook });
    }

    fn derivePageCount(data: []const u8) u32 {
        const est: usize = @max(@as(usize, 1), data.len / 64);
        return @intCast(@min(est, 4096));
    }

    fn baseTitle(filename: []const u8, fallback: []const u8) []const u8 {
        return if (filename.len > 0) filename else fallback;
    }

    fn openEpub(ctx: *anyopaque, data: []const u8, filename: []const u8) ReaderError!DocumentProvider {
        const self: *UnifiedAdapterPool = @ptrCast(@alignCast(ctx));
        self.epub = EpubAdapter.init(.{
            .title = baseTitle(filename, "EPUB Document"),
            .page_count = derivePageCount(data),
            .chapter_count = @max(@as(u32, 1), derivePageCount(data) / 4),
            .seed = fmt.crc32(data),
        });
        return self.epub.provider();
    }

    fn openPdf(ctx: *anyopaque, data: []const u8, filename: []const u8) ReaderError!DocumentProvider {
        const self: *UnifiedAdapterPool = @ptrCast(@alignCast(ctx));
        self.pdf = PdfAdapter.init(.{
            .title = baseTitle(filename, "PDF Document"),
            .page_count = derivePageCount(data),
            .chapter_count = @max(@as(u32, 1), derivePageCount(data) / 8),
            .seed = fmt.crc32(data),
        });
        return self.pdf.provider();
    }

    fn openDjvu(ctx: *anyopaque, data: []const u8, filename: []const u8) ReaderError!DocumentProvider {
        const self: *UnifiedAdapterPool = @ptrCast(@alignCast(ctx));
        self.djvu = DjvuAdapter.init(.{
            .title = baseTitle(filename, "DjVu Document"),
            .page_count = derivePageCount(data),
            .chapter_count = 1,
            .seed = fmt.crc32(data),
        });
        return self.djvu.provider();
    }

    fn openCbz(ctx: *anyopaque, data: []const u8, filename: []const u8) ReaderError!DocumentProvider {
        const self: *UnifiedAdapterPool = @ptrCast(@alignCast(ctx));
        self.cbz = ComicAdapter.init(.cbz, .{
            .title = baseTitle(filename, "CBZ Archive"),
            .page_count = derivePageCount(data),
            .reading_direction = .rtl,
            .seed = fmt.crc32(data),
        });
        return self.cbz.provider();
    }

    fn openCb7(ctx: *anyopaque, data: []const u8, filename: []const u8) ReaderError!DocumentProvider {
        const self: *UnifiedAdapterPool = @ptrCast(@alignCast(ctx));
        self.cb7 = ComicAdapter.init(.cb7, .{
            .title = baseTitle(filename, "CB7 Archive"),
            .page_count = derivePageCount(data),
            .reading_direction = .rtl,
            .seed = fmt.crc32(data),
        });
        return self.cb7.provider();
    }

    fn openRabook(ctx: *anyopaque, data: []const u8, filename: []const u8) ReaderError!DocumentProvider {
        const self: *UnifiedAdapterPool = @ptrCast(@alignCast(ctx));
        self.rabook = RabookAdapter.init(.{
            .title = baseTitle(filename, "RA8 Book"),
            .page_count = derivePageCount(data),
            .chapter_count = @max(@as(u32, 1), derivePageCount(data) / 4),
            .reading_direction = .vertical_rl,
            .language = "ja",
            .seed = fmt.crc32(data),
        });
        return self.rabook.provider();
    }
};

test "UnifiedAdapterPool dispatches all 6 formats via FormatRegistry" {
    var pool: UnifiedAdapterPool = .{};
    var reg: FormatRegistry = .{};
    try pool.registerAll(&reg);

    var session: facade.DocumentSession = .{};

    const epub_blob = "PK\x03\x04\x14\x00\x00\x00mimetypeapplication/epub+zip" ++ "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    try session.openFromRegistry(1, &reg, epub_blob, "novel.epub");
    try std.testing.expectEqual(DocumentFormat.epub, session.meta.format);

    const pdf_blob = "%PDF-2.0\n" ++ "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    try session.openFromRegistry(2, &reg, pdf_blob, "spec.pdf");
    try std.testing.expectEqual(DocumentFormat.pdf, session.meta.format);

    const djvu_blob = "AT&TFORM\x00\x00\x01\x00DJVM" ++ "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    try session.openFromRegistry(3, &reg, djvu_blob, "scan.djvu");
    try std.testing.expectEqual(DocumentFormat.djvu, session.meta.format);

    const cbz_blob = "PK\x03\x04\x14\x00\x00\x00page001.jpg" ++ "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    try session.openFromRegistry(4, &reg, cbz_blob, "manga.cbz");
    try std.testing.expectEqual(DocumentFormat.cbz, session.meta.format);
    try std.testing.expectEqual(ReadingDirection.rtl, session.meta.reading_direction);

    const cb7_blob = "\x37\x7A\xBC\xAF\x27\x1C" ++ "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    try session.openFromRegistry(5, &reg, cb7_blob, "manga.cb7");
    try std.testing.expectEqual(DocumentFormat.cb7, session.meta.format);

    const rabook_blob = "RBKC\x01\x00\x00\x00" ++ "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    try session.openFromRegistry(6, &reg, rabook_blob, "kokoro.rabook");
    try std.testing.expectEqual(DocumentFormat.rabook, session.meta.format);
    try std.testing.expectEqual(ReadingDirection.vertical_rl, session.meta.reading_direction);
}

test "inline adapters fillGray4 and fillMono1 pack odd widths deterministically" {
    const req = TileRequest{ .page_index = 0, .tile_x = 0, .tile_y = 0, .tile_w = 5, .tile_h = 4, .pixel_format = .gray4 };
    var g4: [12]u8 = @splat(0);
    fillGray4(req, 7, &g4);
    // Odd width (5 px -> 3 bytes/row): trailing low nibble of each row is padded with 0x0F.
    for (0..4) |row| {
        try std.testing.expectEqual(@as(u8, 0x0F), g4[row * 3 + 2] & 0x0F);
    }

    var m1: [4]u8 = @splat(0xAA);
    fillMono1(req, 7, &m1);
    // Bits outside width 5 (low 3 bits) must remain clear after @memset(dst, 0).
    for (m1) |byte| {
        try std.testing.expectEqual(@as(u8, 0), byte & 0x07);
    }
}
