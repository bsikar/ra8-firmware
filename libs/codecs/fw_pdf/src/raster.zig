//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap PDF vector path, text glyph, and XObject image rasterizer
//! targeting bounded-RAM grayscale `BandCanvas` strips (RA8FW-1767).

const std = @import("std");
const types = @import("types.zig");
const lexer = @import("lexer.zig");
const xref = @import("xref.zig");
const pages = @import("pages.zig");
const content = @import("content.zig");
const font_mod = @import("font.zig");
const filters = @import("filters.zig");

const PdfError = types.PdfError;
const Matrix = types.Matrix;
const Point = types.Point;
const Rect = types.Rect;
const BandCanvas = types.BandCanvas;

const Edge = struct {
    x0: f32,
    y0: f32,
    x1: f32,
    y1: f32,
    dir: i8,
};

const max_edges = 512;

/// Computes the initial PDF user-space -> device-pixel transform for a page.
pub fn pageToDeviceMatrix(crop_box: Rect, rotate: i32, out_w: u32, out_h: u32) Matrix {
    const cb = crop_box.normalize();
    const pw = @max(1.0, cb.width());
    const ph = @max(1.0, cb.height());
    const dw: f32 = @floatFromInt(out_w);
    const dh: f32 = @floatFromInt(out_h);

    const shift = Matrix.translate(-cb.x0, -cb.y0);
    const rot = @mod(rotate, 360);
    return switch (rot) {
        90 => shift.multiply(.{ .a = 0, .b = dw / ph, .c = dh / pw, .d = 0, .e = 0, .f = 0 }),
        180 => shift.multiply(.{ .a = -dw / pw, .b = 0, .c = 0, .d = dh / ph, .e = dw, .f = 0 }),
        270 => shift.multiply(.{ .a = 0, .b = -dw / ph, .c = -dh / pw, .d = 0, .e = dw, .f = dh }),
        else => shift.multiply(.{ .a = dw / pw, .b = 0, .c = 0, .d = -dh / ph, .e = 0, .f = dh }),
    };
}

const PageRenderCtx = struct {
    doc: *const xref.Document,
    page: pages.PageInfo,
    canvas: *BandCanvas,
    scratch: []u8,
    resources_dict: ?[]const u8 = null,
    depth: u8 = 0,
    cached_font_name: types.FixedBuf(32) = .{},
    cached_font: font_mod.PdfFont = .{},
    has_cached_font: bool = false,

    fn sink(self: *PageRenderCtx) content.RenderSink {
        return .{
            .ctx = self,
            .onFillPath = onFillPath,
            .onStrokePath = onStrokePath,
            .onTextRun = onTextRun,
            .onXObject = onXObject,
            .onInlineImage = onInlineImage,
        };
    }

    fn resolveFont(self: *PageRenderCtx, name: []const u8) *const font_mod.PdfFont {
        if (self.has_cached_font and std.mem.eql(u8, self.cached_font_name.slice(), name)) {
            return &self.cached_font;
        }
        self.cached_font = .{};
        self.cached_font_name.clear();
        self.cached_font_name.appendSlice(name[0..@min(name.len, 32)]) catch {};
        self.has_cached_font = true;

        const res_d = self.resources_dict orelse return &self.cached_font;
        const font_entry = (lexer.dictLookup(res_d, "Font") catch null) orelse return &self.cached_font;
        const font_tbl_val = self.doc.resolve(font_entry, self.scratch) catch return &self.cached_font;
        const font_tbl = font_tbl_val.asDict() orelse return &self.cached_font;
        const fval = (lexer.dictLookup(font_tbl, name) catch null) orelse return &self.cached_font;
        const fobj = self.doc.resolve(fval, self.scratch) catch return &self.cached_font;
        const fdict = fobj.asDict() orelse return &self.cached_font;
        self.cached_font = font_mod.PdfFont.parse(self.doc, fdict, self.scratch) catch .{};
        return &self.cached_font;
    }

    fn onFillPath(ptr: *anyopaque, st: *const content.GraphicsState, path: *const content.Path, even_odd: bool) void {
        const self: *PageRenderCtx = @ptrCast(@alignCast(ptr));
        fillPath(self.canvas, path, st.ctm, st.clip_rect, st.fill_color.toGray(), even_odd);
    }

    fn onStrokePath(ptr: *anyopaque, st: *const content.GraphicsState, path: *const content.Path) void {
        const self: *PageRenderCtx = @ptrCast(@alignCast(ptr));
        const scale = @sqrt(@abs(st.ctm.determinant()));
        const dev_w = @max(1.0, st.line_width * scale);
        strokePath(self.canvas, path, st.ctm, st.clip_rect, st.stroke_color.toGray(), dev_w);
    }

    fn onTextRun(ptr: *anyopaque, st: *const content.GraphicsState, tm: Matrix, raw: []const u8) f32 {
        const self: *PageRenderCtx = @ptrCast(@alignCast(ptr));
        const pdf_font = self.resolveFont(st.font_name.slice());
        var utf8_buf: [512]u8 = undefined;
        const text = pdf_font.decodeText(raw, &utf8_buf) catch raw;

        const gray = st.fill_color.toGray();
        const combined = tm.multiply(st.ctm);
        const hscale = st.horiz_scale / 100.0;
        var adv_user: f32 = 0.0;

        var i: usize = 0;
        while (i < text.len) {
            const seq_len = std.unicode.utf8ByteSequenceLength(text[i]) catch 1;
            const end = @min(i + seq_len, text.len);
            const cp: u21 = std.unicode.utf8Decode(text[i..end]) catch '?';
            i = end;

            const gw = pdf_font.glyphWidth(@intCast(@min(cp, 0xFFFF))) / 1000.0;
            const glyph_w = gw * st.font_size * hscale;
            const glyph_h = @abs(st.font_size);

            if (st.render_mode != 3 and cp > 0x20) {
                const origin = combined.transformPoint(.{ .x = adv_user, .y = st.rise });
                const top_pt = combined.transformPoint(.{ .x = adv_user + glyph_w, .y = st.rise + glyph_h });
                drawBitmapGlyph(self.canvas, cp, origin, top_pt, st.clip_rect, gray);
            }
            adv_user += glyph_w + st.char_space * hscale;
            if (cp == ' ') adv_user += st.word_space * hscale;
        }
        return adv_user;
    }

    fn onXObject(ptr: *anyopaque, st: *const content.GraphicsState, name: []const u8) void {
        const self: *PageRenderCtx = @ptrCast(@alignCast(ptr));
        if (self.depth >= 8) return;
        const res_d = self.resources_dict orelse return;
        const xobj_entry = (lexer.dictLookup(res_d, "XObject") catch null) orelse return;
        const xobj_tbl_val = self.doc.resolve(xobj_entry, self.scratch) catch return;
        const xobj_tbl = xobj_tbl_val.asDict() orelse return;
        const ref_val = (lexer.dictLookup(xobj_tbl, name) catch null) orelse return;
        const ref = ref_val.asRef() orelse return;
        const obj = self.doc.resolveObjNoDecrypt(ref, self.scratch) catch return;
        const stm = switch (obj) {
            .stream => |s| s,
            else => return,
        };
        const sub_val = (lexer.dictLookup(stm.dict_bytes, "Subtype") catch null) orelse return;
        const sub = sub_val.asName() orelse return;

        if (lexer.nameEql(sub, "Image")) {
            self.renderImageXObject(st, stm, ref);
        } else if (lexer.nameEql(sub, "Form")) {
            self.renderFormXObject(st, stm, ref);
        }
    }

    fn renderImageXObject(
        self: *PageRenderCtx,
        st: *const content.GraphicsState,
        stm: lexer.StreamVal,
        ref: lexer.ObjRef,
    ) void {
        const w_val = (lexer.dictLookup(stm.dict_bytes, "Width") catch return) orelse return;
        const h_val = (lexer.dictLookup(stm.dict_bytes, "Height") catch return) orelse return;
        const w = w_val.asU32() orelse return;
        const h = h_val.asU32() orelse return;
        const bpc: u32 = if (lexer.dictLookup(stm.dict_bytes, "BitsPerComponent") catch null) |v|
            v.asU32() orelse 8
        else
            8;
        const comps = detectImageComponents(stm.dict_bytes);
        if (self.scratch.len < 256) return;
        const half = self.scratch.len / 2;
        const decoded = self.doc.decodeStreamBytes(stm, ref.num, ref.gen, self.scratch[0..half], self.scratch[half..]) catch return;
        blitImage(self.canvas, decoded, w, h, bpc, comps, st.ctm, st.clip_rect);
    }

    fn renderFormXObject(
        self: *PageRenderCtx,
        st: *const content.GraphicsState,
        stm: lexer.StreamVal,
        ref: lexer.ObjRef,
    ) void {
        var form_m = Matrix.identity;
        if (lexer.dictLookup(stm.dict_bytes, "Matrix") catch null) |mv| {
            if (mv.asArray()) |arr| {
                var it = lexer.ArrayIter.init(arr);
                var vals: [6]f32 = .{ 1, 0, 0, 1, 0, 0 };
                for (0..6) |i| {
                    if (it.next() catch null) |v| vals[i] = v.asF32() orelse vals[i];
                }
                form_m = .{ .a = vals[0], .b = vals[1], .c = vals[2], .d = vals[3], .e = vals[4], .f = vals[5] };
            }
        }
        var form_buf: [8192]u8 = undefined;
        const content_bytes = self.doc.decodeStreamBytes(stm, ref.num, ref.gen, &form_buf, self.scratch) catch return;
        var child_ctx = PageRenderCtx{
            .doc = self.doc,
            .page = self.page,
            .canvas = self.canvas,
            .scratch = self.scratch,
            .resources_dict = self.resources_dict,
            .depth = self.depth + 1,
        };
        if (lexer.dictLookup(stm.dict_bytes, "Resources") catch null) |rv| {
            if (self.doc.resolve(rv, self.scratch)) |resolved| {
                if (resolved.asDict()) |d| child_ctx.resources_dict = d;
            } else |_| {}
        }
        var interp = content.Interpreter.init(form_m.multiply(st.ctm));
        interp.gstack[0].clip_rect = st.clip_rect;
        interp.execute(content_bytes, child_ctx.sink()) catch {};
    }

    fn onInlineImage(ptr: *anyopaque, st: *const content.GraphicsState, dict: []const u8, data: []const u8) void {
        const self: *PageRenderCtx = @ptrCast(@alignCast(ptr));
        const w_opt = (lexer.dictLookup(dict, "W") catch null) orelse (lexer.dictLookup(dict, "Width") catch null);
        const h_opt = (lexer.dictLookup(dict, "H") catch null) orelse (lexer.dictLookup(dict, "Height") catch null);
        const w = (w_opt orelse return).asU32() orelse return;
        const h = (h_opt orelse return).asU32() orelse return;
        const bpc_opt = (lexer.dictLookup(dict, "BPC") catch null) orelse (lexer.dictLookup(dict, "BitsPerComponent") catch null);
        const bpc: u32 = if (bpc_opt) |v| v.asU32() orelse 8 else 8;
        const comps = detectImageComponents(dict);
        if (lexer.dictLookup(dict, "F") catch null) |fv| {
            if (fv.asName()) |fname| {
                if (self.scratch.len >= 256) {
                    const half = self.scratch.len / 2;
                    if (filters.decodeSingleFilter(fname, data, null, self.scratch[0..half], self.scratch[half..])) |dec| {
                        blitImage(self.canvas, dec, w, h, bpc, comps, st.ctm, st.clip_rect);
                        return;
                    } else |_| {}
                }
            }
        }
        blitImage(self.canvas, data, w, h, bpc, comps, st.ctm, st.clip_rect);
    }
};

fn detectImageComponents(dict: []const u8) u8 {
    const cs_v = (lexer.dictLookup(dict, "ColorSpace") catch null) orelse
        (lexer.dictLookup(dict, "CS") catch null) orelse return 1;
    if (cs_v.asName()) |n| {
        if (lexer.nameEql(n, "DeviceRGB") or lexer.nameEql(n, "RGB")) return 3;
        if (lexer.nameEql(n, "DeviceCMYK") or lexer.nameEql(n, "CMYK")) return 4;
    }
    return 1;
}

/// Renders a PDF page into a single grayscale `BandCanvas` strip.
/// Call repeatedly with increasing `canvas.band_y` to render an entire page in bounded RAM.
pub fn renderPageBand(
    doc: *const xref.Document,
    page: pages.PageInfo,
    canvas: *BandCanvas,
    content_buf: []u8,
    scratch: []u8,
) PdfError!void {
    canvas.clear(255);
    const stream_bytes = try pages.loadPageContents(doc, page, content_buf, scratch);
    var res_dict: ?[]const u8 = null;
    if (page.resources_val) |rv| {
        const resolved = try doc.resolve(rv, scratch);
        res_dict = resolved.asDict();
    }

    var ctx = PageRenderCtx{
        .doc = doc,
        .page = page,
        .canvas = canvas,
        .scratch = scratch,
        .resources_dict = res_dict,
    };
    const dev_ctm = pageToDeviceMatrix(page.crop_box, page.rotate, canvas.width, canvas.page_height);
    var interp = content.Interpreter.init(dev_ctm);
    interp.gstack[0].clip_rect = .{
        .x0 = 0,
        .y0 = @floatFromInt(canvas.band_y),
        .x1 = @floatFromInt(canvas.width),
        .y1 = @floatFromInt(@min(canvas.page_height, canvas.band_y +| canvas.band_height)),
    };
    try interp.execute(stream_bytes, ctx.sink());
}

fn appendEdge(edges: *[max_edges]Edge, len: *usize, a: Point, b: Point) void {
    if (!std.math.isFinite(a.x) or !std.math.isFinite(a.y) or
        !std.math.isFinite(b.x) or !std.math.isFinite(b.y)) return;
    if (len.* >= max_edges or @abs(a.y - b.y) < 1e-4) return;
    if (a.y < b.y) {
        edges[len.*] = .{ .x0 = a.x, .y0 = a.y, .x1 = b.x, .y1 = b.y, .dir = 1 };
    } else {
        edges[len.*] = .{ .x0 = b.x, .y0 = b.y, .x1 = a.x, .y1 = a.y, .dir = -1 };
    }
    len.* += 1;
}

fn flattenCubic(
    edges: *[max_edges]Edge,
    len: *usize,
    p0: Point,
    p1: Point,
    p2: Point,
    p3: Point,
    depth: u8,
) void {
    const flat1 = @abs((p1.x - p0.x) * (p3.y - p0.y) - (p1.y - p0.y) * (p3.x - p0.x));
    const flat2 = @abs((p2.x - p0.x) * (p3.y - p0.y) - (p2.y - p0.y) * (p3.x - p0.x));
    const dx = p3.x - p0.x;
    const dy = p3.y - p0.y;
    const d2 = dx * dx + dy * dy;
    if (!std.math.isFinite(flat1) or !std.math.isFinite(flat2) or !std.math.isFinite(d2)) return;
    if (depth >= 5 or (flat1 + flat2) * (flat1 + flat2) <= 0.25 * d2 + 0.01) {
        appendEdge(edges, len, p0, p3);
        return;
    }
    const m01 = Point{ .x = (p0.x + p1.x) * 0.5, .y = (p0.y + p1.y) * 0.5 };
    const m12 = Point{ .x = (p1.x + p2.x) * 0.5, .y = (p1.y + p2.y) * 0.5 };
    const m23 = Point{ .x = (p2.x + p3.x) * 0.5, .y = (p2.y + p3.y) * 0.5 };
    const m012 = Point{ .x = (m01.x + m12.x) * 0.5, .y = (m01.y + m12.y) * 0.5 };
    const m123 = Point{ .x = (m12.x + m23.x) * 0.5, .y = (m12.y + m23.y) * 0.5 };
    const mid = Point{ .x = (m012.x + m123.x) * 0.5, .y = (m012.y + m123.y) * 0.5 };
    flattenCubic(edges, len, p0, m01, m012, mid, depth + 1);
    flattenCubic(edges, len, mid, m123, m23, p3, depth + 1);
}

pub fn fillPath(
    canvas: *BandCanvas,
    path: *const content.Path,
    ctm: Matrix,
    clip: Rect,
    gray: u8,
    even_odd: bool,
) void {
    var edges: [max_edges]Edge = undefined;
    var edge_len: usize = 0;
    var cur = Point{};
    var start = Point{};
    var active = false;

    for (path.ops[0..path.len]) |op| {
        switch (op.kind) {
            .move_to => {
                if (active) appendEdge(&edges, &edge_len, cur, start);
                cur = ctm.transformPoint(op.p0);
                start = cur;
                active = true;
            },
            .line_to => {
                const next = ctm.transformPoint(op.p0);
                appendEdge(&edges, &edge_len, cur, next);
                cur = next;
            },
            .curve_to => {
                const c1 = ctm.transformPoint(op.p0);
                const c2 = ctm.transformPoint(op.p1);
                const c3 = ctm.transformPoint(op.p2);
                flattenCubic(&edges, &edge_len, cur, c1, c2, c3, 0);
                cur = c3;
            },
            .close => {
                if (active) appendEdge(&edges, &edge_len, cur, start);
                cur = start;
                active = false;
            },
        }
    }
    if (active) appendEdge(&edges, &edge_len, cur, start);
    if (edge_len == 0) return;

    const band_top: i32 = @intCast(canvas.band_y);
    const band_bot: i32 = @intCast(@min(canvas.page_height, canvas.band_y +| canvas.band_height));
    const y_lo = @max(band_top, clampI32(@floor(clip.y0)));
    const y_hi = @min(band_bot - 1, clampI32(@ceil(clip.y1)));
    const x_min = @max(@as(i32, 0), clampI32(@floor(clip.x0)));
    const x_max = @min(@as(i32, @intCast(canvas.width)) - 1, clampI32(@ceil(clip.x1)));

    const Cross = struct { x: f32, dir: i8 };
    var crosses: [128]Cross = undefined;

    var y = y_lo;
    while (y <= y_hi) : (y += 1) {
        const fy = @as(f32, @floatFromInt(y)) + 0.5;
        var c_len: usize = 0;
        for (edges[0..edge_len]) |e| {
            if (fy >= e.y0 and fy < e.y1 and c_len < crosses.len) {
                const t = (fy - e.y0) / (e.y1 - e.y0);
                crosses[c_len] = .{ .x = e.x0 + t * (e.x1 - e.x0), .dir = e.dir };
                c_len += 1;
            }
        }
        if (c_len < 2) continue;

        // Insertion sort intersections by x.
        for (1..c_len) |i| {
            const key = crosses[i];
            var j = i;
            while (j > 0 and crosses[j - 1].x > key.x) : (j -= 1) {
                crosses[j] = crosses[j - 1];
            }
            crosses[j] = key;
        }

        var winding: i32 = 0;
        for (0..c_len - 1) |i| {
            winding += crosses[i].dir;
            const inside = if (even_odd) (@mod(winding, 2) != 0) else (winding != 0);
            if (inside) {
                const sx0 = @max(x_min, clampI32(@floor(crosses[i].x)));
                const sx1 = @min(x_max, clampI32(@ceil(crosses[i + 1].x)) -| 1);
                if (sx0 <= sx1) canvas.drawHLine(sx0, sx1, y, gray, 255);
            }
        }
    }
}

pub fn strokePath(
    canvas: *BandCanvas,
    path: *const content.Path,
    ctm: Matrix,
    clip: Rect,
    gray: u8,
    width: f32,
) void {
    var cur = Point{};
    var start = Point{};
    const max_rad: i32 = @intCast(@min(@max(canvas.width, canvas.band_height), 4096));
    const rad: i32 = @min(@max(0, clampI32(@floor(width * 0.5))), max_rad);
    for (path.ops[0..path.len]) |op| {
        switch (op.kind) {
            .move_to => {
                cur = ctm.transformPoint(op.p0);
                start = cur;
            },
            .line_to => {
                const next = ctm.transformPoint(op.p0);
                drawThickSegment(canvas, cur, next, rad, clip, gray);
                cur = next;
            },
            .curve_to => {
                const c1 = ctm.transformPoint(op.p0);
                const c2 = ctm.transformPoint(op.p1);
                const c3 = ctm.transformPoint(op.p2);
                var prev = cur;
                var s: usize = 1;
                while (s <= 8) : (s += 1) {
                    const t = @as(f32, @floatFromInt(s)) / 8.0;
                    const u = 1.0 - t;
                    const pt = Point{
                        .x = u * u * u * cur.x + 3 * u * u * t * c1.x + 3 * u * t * t * c2.x + t * t * t * c3.x,
                        .y = u * u * u * cur.y + 3 * u * u * t * c1.y + 3 * u * t * t * c2.y + t * t * t * c3.y,
                    };
                    drawThickSegment(canvas, prev, pt, rad, clip, gray);
                    prev = pt;
                }
                cur = c3;
            },
            .close => {
                drawThickSegment(canvas, cur, start, rad, clip, gray);
                cur = start;
            },
        }
    }
}

fn drawThickSegment(canvas: *BandCanvas, a: Point, b: Point, rad: i32, clip: Rect, gray: u8) void {
    const dx = b.x - a.x;
    const dy = b.y - a.y;
    const steps: i32 = @max(1, clampI32(@ceil(@max(@abs(dx), @abs(dy)))));
    const capped = @min(steps, 4096);
    var i: i32 = 0;
    while (i <= capped) : (i += 1) {
        const t = @as(f32, @floatFromInt(i)) / @as(f32, @floatFromInt(capped));
        const px = a.x + dx * t;
        const py = a.y + dy * t;
        if (!std.math.isFinite(px) or !std.math.isFinite(py)) continue;
        if (px < clip.x0 or px > clip.x1 or py < clip.y0 or py > clip.y1) continue;
        const ix: i32 = clampI32(@round(px));
        const iy: i32 = clampI32(@round(py));
        if (rad == 0) {
            canvas.setPixel(ix, iy, gray);
        } else {
            const span = rad *| 2 +| 1;
            canvas.fillRect(ix -| rad, iy -| rad, span, span, gray);
        }
    }
}

pub fn blitImage(
    canvas: *BandCanvas,
    pixels: []const u8,
    img_w: u32,
    img_h: u32,
    bpc: u32,
    comps: u8,
    ctm: Matrix,
    clip: Rect,
) void {
    if (img_w == 0 or img_h == 0 or comps == 0) return;
    const inv = ctm.invert() orelse return;
    const dst_box = (Rect{ .x0 = 0, .y0 = 0, .x1 = 1, .y1 = 1 }).transform(ctm).intersect(clip);
    if (dst_box.isEmpty()) return;

    if (bpc != 1 and bpc != 8) return;
    const band_top: i32 = @intCast(canvas.band_y);
    const band_bot: i32 = @intCast(@min(canvas.page_height, canvas.band_y +| canvas.band_height));
    const y0 = @max(band_top, clampI32(@floor(dst_box.y0)));
    const y1 = @min(band_bot - 1, clampI32(@ceil(dst_box.y1)));
    const x0 = @max(@as(i32, 0), clampI32(@floor(dst_box.x0)));
    const x1 = @min(@as(i32, @intCast(canvas.width)) - 1, clampI32(@ceil(dst_box.x1)));

    const comp_bits = std.math.mul(usize, comps, bpc) catch return;
    const row_bits = std.math.mul(usize, @as(usize, img_w), comp_bits) catch return;
    const row_bytes = (std.math.add(usize, row_bits, 7) catch return) / 8;

    var y = y0;
    while (y <= y1) : (y += 1) {
        var x = x0;
        while (x <= x1) : (x += 1) {
            const uv = inv.transformPoint(.{
                .x = @as(f32, @floatFromInt(x)) + 0.5,
                .y = @as(f32, @floatFromInt(y)) + 0.5,
            });
            if (!std.math.isFinite(uv.x) or !std.math.isFinite(uv.y)) continue;
            if (uv.x < 0 or uv.x >= 1 or uv.y < 0 or uv.y >= 1) continue;
            const fsx = uv.x * @as(f32, @floatFromInt(img_w));
            const fsy = (1.0 - uv.y) * @as(f32, @floatFromInt(img_h));
            if (!std.math.isFinite(fsx) or !std.math.isFinite(fsy) or fsx < 0 or fsy < 0) continue;
            const sx: u32 = if (fsx >= @as(f32, @floatFromInt(img_w - 1))) img_w - 1 else @intFromFloat(fsx);
            // Image row 0 is at top of unit square (v = 1) in PDF image space.
            const sy: u32 = if (fsy >= @as(f32, @floatFromInt(img_h - 1))) img_h - 1 else @intFromFloat(fsy);
            const g = sampleImageGray(pixels, row_bytes, sx, sy, bpc, comps);
            canvas.setPixel(x, y, g);
        }
    }
}

fn clampI32(v: f32) i32 {
    if (!std.math.isFinite(v)) return 0;
    if (v <= @as(f32, @floatFromInt(std.math.minInt(i32)))) return std.math.minInt(i32);
    if (v >= 2147483520.0) return 2147483520;
    return @intFromFloat(v);
}

fn sampleImageGray(pixels: []const u8, row_bytes: usize, x: u32, y: u32, bpc: u32, comps: u8) u8 {
    const row_off = std.math.mul(usize, @as(usize, y), row_bytes) catch return 255;
    if (bpc == 1 and comps == 1) {
        const byte_idx = std.math.add(usize, row_off, @as(usize, x >> 3)) catch return 255;
        if (byte_idx >= pixels.len) return 255;
        const bit = (pixels[byte_idx] >> @intCast(7 - (x & 7))) & 1;
        return if (bit != 0) 255 else 0;
    }
    if (bpc == 8) {
        const x_off = std.math.mul(usize, @as(usize, x), comps) catch return 255;
        const base = std.math.add(usize, row_off, x_off) catch return 255;
        if (base > pixels.len or comps > pixels.len - base) return 255;
        if (comps == 1) return pixels[base];
        if (comps == 3) {
            return (types.Color{ .r = pixels[base], .g = pixels[base + 1], .b = pixels[base + 2] }).toGray();
        }
        if (comps == 4) {
            const c = @as(f32, @floatFromInt(pixels[base])) / 255.0;
            const m = @as(f32, @floatFromInt(pixels[base + 1])) / 255.0;
            const yy = @as(f32, @floatFromInt(pixels[base + 2])) / 255.0;
            const k = @as(f32, @floatFromInt(pixels[base + 3])) / 255.0;
            return types.Color.fromCmyk(c, m, yy, k).toGray();
        }
    }
    return 128;
}

/// Renders a crisp minimal glyph box/stroke into the band canvas for readable text.
fn drawBitmapGlyph(canvas: *BandCanvas, cp: u21, origin: Point, top_pt: Point, clip: Rect, gray: u8) void {
    const bx0 = @min(origin.x, top_pt.x);
    const bx1 = @max(origin.x, top_pt.x);
    const by0 = @min(origin.y, top_pt.y);
    const by1 = @max(origin.y, top_pt.y);
    const bw = @max(2.0, bx1 - bx0);
    const bh = @max(3.0, by1 - by0);
    const bits = glyph5x7(cp);

    for (0..7) |row| {
        const rbits = bits[row];
        if (rbits == 0) continue;
        const py0 = by0 + (@as(f32, @floatFromInt(row)) / 7.0) * bh;
        const py1 = by0 + (@as(f32, @floatFromInt(row + 1)) / 7.0) * bh;
        for (0..5) |col| {
            if (((rbits >> @intCast(4 - col)) & 1) == 0) continue;
            const px0 = bx0 + (@as(f32, @floatFromInt(col)) / 5.0) * bw;
            const px1 = bx0 + (@as(f32, @floatFromInt(col + 1)) / 5.0) * bw;
            if (!std.math.isFinite(px0) or !std.math.isFinite(px1) or !std.math.isFinite(py0) or !std.math.isFinite(py1)) continue;
            if (px1 < clip.x0 or px0 > clip.x1 or py1 < clip.y0 or py0 > clip.y1) continue;
            const ix0: i32 = clampI32(@floor(px0));
            const iy0: i32 = clampI32(@floor(py0));
            const iw: i32 = @max(1, clampI32(@ceil(px1)) -| ix0);
            const ih: i32 = @max(1, clampI32(@ceil(py1)) -| iy0);
            canvas.fillRect(ix0, iy0, iw, ih, gray);
        }
    }
}

fn glyph5x7(cp: u21) [7]u8 {
    return switch (cp) {
        'A', 'a' => .{ 0b01110, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001 },
        'B', 'b' => .{ 0b11110, 0b10001, 0b10001, 0b11110, 0b10001, 0b10001, 0b11110 },
        'C', 'c' => .{ 0b01110, 0b10001, 0b10000, 0b10000, 0b10000, 0b10001, 0b01110 },
        'D', 'd' => .{ 0b11100, 0b10010, 0b10001, 0b10001, 0b10001, 0b10010, 0b11100 },
        'E', 'e' => .{ 0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b11111 },
        'F', 'f' => .{ 0b11111, 0b10000, 0b10000, 0b11110, 0b10000, 0b10000, 0b10000 },
        'H', 'h' => .{ 0b10001, 0b10001, 0b10001, 0b11111, 0b10001, 0b10001, 0b10001 },
        'I', 'i' => .{ 0b01110, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b01110 },
        'L', 'l' => .{ 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b10000, 0b11111 },
        'M', 'm' => .{ 0b10001, 0b11011, 0b10101, 0b10001, 0b10001, 0b10001, 0b10001 },
        'N', 'n' => .{ 0b10001, 0b11001, 0b10101, 0b10011, 0b10001, 0b10001, 0b10001 },
        'O', 'o', '0' => .{ 0b01110, 0b10001, 0b10001, 0b10001, 0b10001, 0b10001, 0b01110 },
        'P', 'p' => .{ 0b11110, 0b10001, 0b10001, 0b11110, 0b10000, 0b10000, 0b10000 },
        'R', 'r' => .{ 0b11110, 0b10001, 0b10001, 0b11110, 0b10100, 0b10010, 0b10001 },
        'S', 's' => .{ 0b01111, 0b10000, 0b10000, 0b01110, 0b00001, 0b00001, 0b11110 },
        'T', 't' => .{ 0b11111, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100, 0b00100 },
        'W', 'w' => .{ 0b10001, 0b10001, 0b10001, 0b10001, 0b10101, 0b11011, 0b10001 },
        '.' => .{ 0b00000, 0b00000, 0b00000, 0b00000, 0b00000, 0b01100, 0b01100 },
        else => .{ 0b11111, 0b10001, 0b10001, 0b10101, 0b10001, 0b10001, 0b11111 },
    };
}
