//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap smart reading modes for e-ink displays (RA8FW-1768):
//! - Smart margin auto-crop across banded grayscale renders
//! - 2-column article gutter detector & reading-order zoom viewports
//! - Content-stream text extraction & reflow mode

const std = @import("std");
const types = @import("types.zig");
const lexer = @import("lexer.zig");
const xref = @import("xref.zig");
const pages = @import("pages.zig");
const content = @import("content.zig");
const font_mod = @import("font.zig");

const PdfError = types.PdfError;
const Rect = types.Rect;
const Matrix = types.Matrix;
const BandCanvas = types.BandCanvas;

pub const CropResult = struct {
    has_ink: bool = false,
    x0: u32 = 0,
    y0: u32 = 0,
    x1: u32 = 0,
    y1: u32 = 0,

    pub fn toNormalizedRect(self: CropResult, page_w: u32, page_h: u32) Rect {
        if (!self.has_ink or page_w == 0 or page_h == 0) {
            return .{ .x0 = 0, .y0 = 0, .x1 = 1, .y1 = 1 };
        }
        return .{
            .x0 = @as(f32, @floatFromInt(self.x0)) / @as(f32, @floatFromInt(page_w)),
            .y0 = @as(f32, @floatFromInt(self.y0)) / @as(f32, @floatFromInt(page_h)),
            .x1 = @as(f32, @floatFromInt(self.x1)) / @as(f32, @floatFromInt(page_w)),
            .y1 = @as(f32, @floatFromInt(self.y1)) / @as(f32, @floatFromInt(page_h)),
        };
    }

    pub fn applyToPdfBox(self: CropResult, pdf_box: Rect, page_w: u32, page_h: u32) Rect {
        const n = self.toNormalizedRect(page_w, page_h);
        const bw = pdf_box.width();
        const bh = pdf_box.height();
        // Device Y is top-down while PDF Y is bottom-up.
        return .{
            .x0 = pdf_box.x0 + n.x0 * bw,
            .y0 = pdf_box.y0 + (1.0 - n.y1) * bh,
            .x1 = pdf_box.x0 + n.x1 * bw,
            .y1 = pdf_box.y0 + (1.0 - n.y0) * bh,
        };
    }
};

/// Incremental zero-heap margin auto-cropper + vertical column ink profiler.
pub const PageLayoutScanner = struct {
    width: u32,
    page_height: u32,
    white_threshold: u8 = 240,
    has_ink: bool = false,
    min_x: u32 = std.math.maxInt(u32),
    min_y: u32 = std.math.maxInt(u32),
    max_x: u32 = 0,
    max_y: u32 = 0,
    bins: u32 = 0,
    col_ink: [256]u32 = @splat(0),
    total_ink: u64 = 0,

    pub fn init(width: u32, page_height: u32, white_threshold: u8) PageLayoutScanner {
        return .{
            .width = width,
            .page_height = page_height,
            .white_threshold = white_threshold,
            .bins = @min(width, 256),
        };
    }

    /// Scans one grayscale band strip and updates ink bounds and column profile.
    pub fn scanBand(self: *PageLayoutScanner, canvas: BandCanvas) void {
        const bins = @min(self.bins, @as(u32, @intCast(self.col_ink.len)));
        if (self.width == 0 or bins == 0 or canvas.width == 0) return;
        const rows = @min(canvas.band_height, canvas.page_height -| canvas.band_y);
        const scan_w = @min(canvas.width, self.width);
        for (0..rows) |ly| {
            const row_start = std.math.mul(usize, ly, canvas.width) catch break;
            const row_end = std.math.add(usize, row_start, canvas.width) catch break;
            if (row_end > canvas.pixels.len) break;
            const gy: u32 = canvas.band_y +| @as(u32, @intCast(ly));
            const row = canvas.pixels[row_start..row_end];
            for (0..scan_w) |x| {
                if (row[x] < self.white_threshold) {
                    const ux: u32 = @intCast(x);
                    if (!self.has_ink) {
                        self.has_ink = true;
                        self.min_x = ux;
                        self.max_x = ux;
                        self.min_y = gy;
                        self.max_y = gy;
                    } else {
                        if (ux < self.min_x) self.min_x = ux;
                        if (ux > self.max_x) self.max_x = ux;
                        if (gy < self.min_y) self.min_y = gy;
                        if (gy > self.max_y) self.max_y = gy;
                    }
                    const bin: usize = @intCast((@as(u64, ux) * @as(u64, bins)) / @as(u64, self.width));
                    self.col_ink[bin] +|= 1;
                    self.total_ink +|= 1;
                }
            }
        }
    }

    pub fn computeCrop(self: *const PageLayoutScanner, padding_px: u32) CropResult {
        if (!self.has_ink) return .{ .has_ink = false, .x1 = self.width, .y1 = self.page_height };
        return .{
            .has_ink = true,
            .x0 = self.min_x -| padding_px,
            .y0 = self.min_y -| padding_px,
            .x1 = @min(self.width, (self.max_x +| 1) +| padding_px),
            .y1 = @min(self.page_height, (self.max_y +| 1) +| padding_px),
        };
    }

    /// Detects a 2-column article layout by locating a low-ink central gutter
    /// valley inside the cropped ink region.
    pub fn detectArticleColumns(self: *const PageLayoutScanner, padding_px: u32) ArticleLayout {
        const crop = self.computeCrop(padding_px);
        var layout = ArticleLayout{
            .is_two_column = false,
            .gutter_x = self.width / 2,
            .left_col = .{
                .x0 = @floatFromInt(crop.x0),
                .y0 = @floatFromInt(crop.y0),
                .x1 = @floatFromInt(crop.x1),
                .y1 = @floatFromInt(crop.y1),
            },
            .right_col = .{},
        };
        const bins = @min(self.bins, @as(u32, @intCast(self.col_ink.len)));
        if (!crop.has_ink or bins < 16 or self.total_ink < 32) return layout;

        const w64: u64 = @max(@as(u64, 1), self.width);
        const lo_bin: u32 = @intCast(@min(@as(u64, bins), (@as(u64, crop.x0) * bins) / w64));
        const hi_bin: u32 = @intCast(@min(@as(u64, bins), (@as(u64, crop.x1) * bins + w64 - 1) / w64));
        if (hi_bin <= lo_bin or hi_bin - lo_bin <= 10) return layout;

        const span = hi_bin - lo_bin;
        const search_lo = lo_bin + (span * 35) / 100;
        const search_hi = lo_bin + (span * 65) / 100;
        const avg_ink = self.total_ink / @max(1, span);
        const valley_thresh = @max(@as(u64, 1), avg_ink / 12);

        // Find widest contiguous low-ink run in the central band.
        var best_start: usize = 0;
        var best_len: usize = 0;
        var cur_start: usize = 0;
        var cur_len: usize = 0;

        var b: usize = search_lo;
        while (b < search_hi) : (b += 1) {
            if (self.col_ink[b] <= valley_thresh) {
                if (cur_len == 0) cur_start = b;
                cur_len += 1;
                if (cur_len > best_len) {
                    best_len = cur_len;
                    best_start = cur_start;
                }
            } else {
                cur_len = 0;
            }
        }

        const min_gutter_bins = @max(@as(usize, 2), span / 40);
        if (best_len < min_gutter_bins) return layout;

        // Verify significant ink on both sides of the gutter.
        var left_ink: u64 = 0;
        var right_ink: u64 = 0;
        for (lo_bin..best_start) |i| left_ink += self.col_ink[i];
        for (best_start + best_len..hi_bin) |i| right_ink += self.col_ink[i];
        if (left_ink *| 10 < self.total_ink or right_ink *| 10 < self.total_ink) return layout;

        const gutter_bin = best_start + best_len / 2;
        const gutter_px: u32 = @intCast((@as(u64, gutter_bin) * @as(u64, self.width)) / @as(u64, bins));
        layout.is_two_column = true;
        layout.gutter_x = gutter_px;
        layout.left_col = .{
            .x0 = @floatFromInt(crop.x0),
            .y0 = @floatFromInt(crop.y0),
            .x1 = @floatFromInt(@min(crop.x1, gutter_px +| padding_px)),
            .y1 = @floatFromInt(crop.y1),
        };
        layout.right_col = .{
            .x0 = @floatFromInt(gutter_px -| padding_px),
            .y0 = @floatFromInt(crop.y0),
            .x1 = @floatFromInt(crop.x1),
            .y1 = @floatFromInt(crop.y1),
        };
        return layout;
    }
};

pub const ArticleLayout = struct {
    is_two_column: bool = false,
    gutter_x: u32 = 0,
    left_col: Rect = .{},
    right_col: Rect = .{},

    /// Returns zoomed reading viewports (1 or 2 columns split into `vertical_panes`
    /// top-to-bottom panes) in natural reading order.
    pub fn readingViewports(self: ArticleLayout, vertical_panes: u8, out: []Rect) []Rect {
        const panes: usize = @max(1, vertical_panes);
        var w: usize = 0;
        const cols: [2]Rect = .{ self.left_col, self.right_col };
        const col_cnt: usize = if (self.is_two_column) 2 else 1;
        for (0..col_cnt) |c| {
            const col = cols[c];
            const h = col.height();
            const step = h / @as(f32, @floatFromInt(panes));
            for (0..panes) |p| {
                if (w >= out.len) break;
                out[w] = .{
                    .x0 = col.x0,
                    .y0 = col.y0 + step * @as(f32, @floatFromInt(p)),
                    .x1 = col.x1,
                    .y1 = if (p + 1 == panes) col.y1 else col.y0 + step * @as(f32, @floatFromInt(p + 1)),
                };
                w += 1;
            }
        }
        return out[0..w];
    }
};

const TextSpan = struct {
    x: f32,
    y: f32,
    end_x: f32,
    font_size: f32,
    off: u16,
    len: u16,
};

const ReflowCollector = struct {
    doc: *const xref.Document,
    resources_dict: ?[]const u8,
    scratch: []u8,
    cached_font_name: types.FixedBuf(32) = .{},
    cached_font: font_mod.PdfFont = .{},
    has_cached: bool = false,
    spans: [256]TextSpan = undefined,
    span_len: usize = 0,
    text_pool: [8192]u8 = undefined,
    pool_len: usize = 0,

    fn resolveFont(self: *ReflowCollector, name: []const u8) *const font_mod.PdfFont {
        if (self.has_cached and std.mem.eql(u8, self.cached_font_name.slice(), name)) {
            return &self.cached_font;
        }
        self.cached_font = .{};
        self.cached_font_name.clear();
        self.cached_font_name.appendSlice(name[0..@min(name.len, 32)]) catch {};
        self.has_cached = true;

        const res_d = self.resources_dict orelse return &self.cached_font;
        const f_entry = (lexer.dictLookup(res_d, "Font") catch null) orelse return &self.cached_font;
        const f_tbl_v = self.doc.resolve(f_entry, self.scratch) catch return &self.cached_font;
        const f_tbl = f_tbl_v.asDict() orelse return &self.cached_font;
        const fv = (lexer.dictLookup(f_tbl, name) catch null) orelse return &self.cached_font;
        const fobj = self.doc.resolve(fv, self.scratch) catch return &self.cached_font;
        const fdict = fobj.asDict() orelse return &self.cached_font;
        self.cached_font = font_mod.PdfFont.parse(self.doc, fdict, self.scratch) catch .{};
        return &self.cached_font;
    }

    fn onTextRun(ptr: *anyopaque, st: *const content.GraphicsState, tm: Matrix, raw: []const u8) f32 {
        const self: *ReflowCollector = @ptrCast(@alignCast(ptr));
        const pf = self.resolveFont(st.font_name.slice());
        var tmp: [512]u8 = undefined;
        const utf8 = pf.decodeText(raw, &tmp) catch raw;

        const hscale = st.horiz_scale / 100.0;
        var adv: f32 = 0.0;
        var i: usize = 0;
        while (i < utf8.len) {
            const seq = std.unicode.utf8ByteSequenceLength(utf8[i]) catch 1;
            const end = @min(i + seq, utf8.len);
            const cp: u21 = std.unicode.utf8Decode(utf8[i..end]) catch '?';
            i = end;
            adv += (pf.glyphWidth(@intCast(@min(cp, 0xFFFF))) / 1000.0) * st.font_size * hscale;
            adv += st.char_space * hscale;
            if (cp == ' ') adv += st.word_space * hscale;
        }

        if (utf8.len > 0 and self.span_len < self.spans.len and utf8.len <= self.text_pool.len - self.pool_len) {
            const combined = tm.multiply(st.ctm);
            const start_pt = combined.transformPoint(.{ .x = 0, .y = st.rise });
            const end_pt = combined.transformPoint(.{ .x = adv, .y = st.rise });
            const off: u16 = @intCast(self.pool_len);
            @memcpy(self.text_pool[self.pool_len .. self.pool_len + utf8.len], utf8);
            self.pool_len += utf8.len;
            const raw_fs = @abs(st.font_size * @sqrt(@abs(combined.determinant())));
            const safe_fs = if (std.math.isFinite(raw_fs)) @max(1.0, raw_fs) else 1.0;
            self.spans[self.span_len] = .{
                .x = start_pt.x,
                .y = start_pt.y,
                .end_x = end_pt.x,
                .font_size = safe_fs,
                .off = off,
                .len = @intCast(utf8.len),
            };
            self.span_len += 1;
        }
        return adv;
    }
};

/// Extracts text from a PDF page in visual reading order (top-down, left-right)
/// with automatic word spacing, line joining, and paragraph-break detection.
pub fn extractReflowText(
    doc: *const xref.Document,
    page: pages.PageInfo,
    out_utf8: []u8,
    content_buf: []u8,
    scratch: []u8,
) PdfError![]u8 {
    const stream_bytes = try pages.loadPageContents(doc, page, content_buf, scratch);
    var res_dict: ?[]const u8 = null;
    if (page.resources_val) |rv| {
        const resolved = try doc.resolve(rv, scratch);
        res_dict = resolved.asDict();
    }

    var collector = ReflowCollector{
        .doc = doc,
        .resources_dict = res_dict,
        .scratch = scratch,
    };
    var interp = content.Interpreter.init(Matrix.identity);
    try interp.execute(stream_bytes, .{
        .ctx = &collector,
        .onTextRun = ReflowCollector.onTextRun,
    });

    if (collector.span_len == 0) return out_utf8[0..0];

    // Sort spans top-to-bottom (higher PDF Y first), then left-to-right (smaller X first).
    const spans = collector.spans[0..collector.span_len];
    for (1..spans.len) |i| {
        const key = spans[i];
        var j = i;
        while (j > 0 and spanBefore(key, spans[j - 1])) : (j -= 1) {
            spans[j] = spans[j - 1];
        }
        spans[j] = key;
    }

    var w: usize = 0;
    for (spans, 0..) |sp, idx| {
        const text = collector.text_pool[sp.off .. sp.off + sp.len];
        if (idx > 0) {
            const prev = spans[idx - 1];
            const dy = prev.y - sp.y;
            const line_tol = @max(prev.font_size, sp.font_size) * 0.45;
            if (dy > line_tol) {
                const para_gap = @max(prev.font_size, sp.font_size) * 1.55;
                if (dy > para_gap) {
                    if (out_utf8.len - w >= 2) {
                        out_utf8[w] = '\n';
                        out_utf8[w + 1] = '\n';
                        w += 2;
                    }
                } else {
                    if (w < out_utf8.len) {
                        out_utf8[w] = '\n';
                        w += 1;
                    }
                }
            } else {
                const gap_x = sp.x - prev.end_x;
                const need_space = gap_x > sp.font_size * 0.18 and
                    (w == 0 or out_utf8[w - 1] != ' ') and text.len > 0 and text[0] != ' ';
                if (need_space and w < out_utf8.len) {
                    out_utf8[w] = ' ';
                    w += 1;
                }
            }
        }
        const take = @min(text.len, out_utf8.len - w);
        @memcpy(out_utf8[w .. w + take], text[0..take]);
        w += take;
    }
    return out_utf8[0..w];
}

fn spanBefore(a: TextSpan, b: TextSpan) bool {
    const tol = @max(a.font_size, b.font_size) * 0.45;
    if (@abs(a.y - b.y) <= tol) {
        return a.x < b.x;
    }
    return a.y > b.y;
}

test "PageLayoutScanner guards truncated band buffers and saturates large padding" {
    var scanner = PageLayoutScanner.init(64, 64, 240);
    var short_pixels: [64]u8 = @splat(0);
    // Claims 4 rows of 64 bytes (256B), but only 64B provided: must stop safely after row 0.
    scanner.scanBand(.{
        .pixels = &short_pixels,
        .width = 64,
        .band_height = 4,
        .band_y = 0,
        .page_height = 64,
    });
    try std.testing.expect(scanner.has_ink);
    try std.testing.expectEqual(@as(u32, 0), scanner.max_y);
    const crop = scanner.computeCrop(std.math.maxInt(u32));
    try std.testing.expectEqual(@as(u32, 64), crop.x1);
    const norm = (CropResult{ .has_ink = true, .x0 = 1, .y0 = 1, .x1 = 2, .y1 = 2 }).toNormalizedRect(0, 0);
    try std.testing.expectEqual(@as(f32, 1.0), norm.x1);
}
