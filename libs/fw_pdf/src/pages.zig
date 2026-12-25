//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap PDF page-tree walker (cycle-safe, inherited MediaBox/CropBox/
//! Rotate/Resources), outline bookmark tree walker, and Info/XMP metadata
//! extractor (RA8FW-1764).

const std = @import("std");
const types = @import("types.zig");
const lexer = @import("lexer.zig");
const xref = @import("xref.zig");

const PdfError = types.PdfError;
const Rect = types.Rect;
const FixedBuf = types.FixedBuf;

pub const default_media_box = Rect{ .x0 = 0, .y0 = 0, .x1 = 612, .y1 = 792 };

pub const PageInfo = struct {
    ref: lexer.ObjRef,
    page_index: u32,
    media_box: Rect = default_media_box,
    crop_box: Rect = default_media_box,
    rotate: i32 = 0,
    resources_val: ?lexer.Value = null,
    contents_val: ?lexer.Value = null,
};

pub const OutlineItem = struct {
    ref: lexer.ObjRef,
    title: FixedBuf(128) = .{},
    depth: u8 = 0,
    page_index: ?u32 = null,
    dest_ref: ?lexer.ObjRef = null,
};

pub const Metadata = struct {
    title: FixedBuf(128) = .{},
    author: FixedBuf(128) = .{},
    subject: FixedBuf(128) = .{},
    keywords: FixedBuf(128) = .{},
    creator: FixedBuf(128) = .{},
    producer: FixedBuf(128) = .{},
    creation_date: FixedBuf(64) = .{},
    mod_date: FixedBuf(64) = .{},
};

const Inherited = struct {
    media_box: ?Rect = null,
    crop_box: ?Rect = null,
    rotate: ?i32 = null,
    resources: ?lexer.Value = null,
};

pub fn parseRectArray(arr_bytes: []const u8) PdfError!Rect {
    var it = lexer.ArrayIter.init(arr_bytes);
    var coords: [4]f32 = undefined;
    for (0..4) |i| {
        const v = (try it.next()) orelse return PdfError.InvalidSyntax;
        coords[i] = v.asF32() orelse return PdfError.InvalidSyntax;
    }
    return (Rect{
        .x0 = coords[0],
        .y0 = coords[1],
        .x1 = coords[2],
        .y1 = coords[3],
    }).normalize();
}

fn normalizeRotate(deg: i64) i32 {
    const m = @mod(deg, 360);
    return switch (m) {
        90 => 90,
        180 => 180,
        270 => 270,
        else => 0,
    };
}

const WalkCtx = struct {
    doc: *const xref.Document,
    scratch: []u8,
    visited: [256]lexer.ObjRef = undefined,
    visited_len: usize = 0,
    count: u32 = 0,
    target_index: ?u32 = null,
    found_page: ?PageInfo = null,
    out_pages: ?[]PageInfo = null,

    fn markVisited(self: *WalkCtx, ref: lexer.ObjRef) PdfError!void {
        for (self.visited[0..self.visited_len]) |v| {
            if (v.eql(ref)) return PdfError.CycleDetected;
        }
        if (self.visited_len >= self.visited.len) return PdfError.LimitExceeded;
        self.visited[self.visited_len] = ref;
        self.visited_len += 1;
    }

    fn walk(self: *WalkCtx, ref: lexer.ObjRef, inh: Inherited, depth: u8) PdfError!void {
        if (depth >= 32) return PdfError.DepthExceeded;
        try self.markVisited(ref);

        const node_val = try self.doc.resolveObjNoDecrypt(ref, self.scratch);
        const dict = node_val.asDict() orelse return PdfError.InvalidPageTree;

        var cur = inh;
        if (try lexer.dictLookup(dict, "MediaBox")) |mv| {
            const resolved = try self.doc.resolve(mv, self.scratch);
            if (resolved.asArray()) |a| cur.media_box = try parseRectArray(a);
        }
        if (try lexer.dictLookup(dict, "CropBox")) |cv| {
            const resolved = try self.doc.resolve(cv, self.scratch);
            if (resolved.asArray()) |a| cur.crop_box = try parseRectArray(a);
        }
        if (try lexer.dictLookup(dict, "Rotate")) |rv| {
            if (rv.asInt()) |deg| cur.rotate = normalizeRotate(deg);
        }
        if (try lexer.dictLookup(dict, "Resources")) |resv| {
            cur.resources = resv;
        }

        const type_val = (try lexer.dictLookup(dict, "Type")) orelse return PdfError.InvalidPageTree;
        const type_name = type_val.asName() orelse return PdfError.InvalidPageTree;

        if (lexer.nameEql(type_name, "Pages")) {
            const kids_val = (try lexer.dictLookup(dict, "Kids")) orelse return PdfError.InvalidPageTree;
            const kids_resolved = try self.doc.resolve(kids_val, self.scratch);
            const kids_arr = kids_resolved.asArray() orelse return PdfError.InvalidPageTree;
            var it = lexer.ArrayIter.init(kids_arr);
            while (try it.next()) |kid| {
                const kid_ref = kid.asRef() orelse return PdfError.InvalidPageTree;
                try self.walk(kid_ref, cur, depth + 1);
                if (self.target_index != null and self.found_page != null) return;
            }
        } else if (lexer.nameEql(type_name, "Page")) {
            const mb = cur.media_box orelse default_media_box;
            const cb = if (cur.crop_box) |c| mb.intersect(c) else mb;
            const info = PageInfo{
                .ref = ref,
                .page_index = self.count,
                .media_box = mb,
                .crop_box = if (cb.isEmpty()) mb else cb,
                .rotate = cur.rotate orelse 0,
                .resources_val = cur.resources,
                .contents_val = try lexer.dictLookup(dict, "Contents"),
            };
            if (self.target_index) |ti| {
                if (ti == self.count) self.found_page = info;
            }
            if (self.out_pages) |slice| {
                if (self.count < slice.len) slice[self.count] = info;
            }
            self.count += 1;
        } else {
            return PdfError.InvalidPageTree;
        }
    }
};

fn getPagesRootRef(doc: *const xref.Document, scratch: []u8) PdfError!lexer.ObjRef {
    const root_ref = doc.root_ref orelse return PdfError.InvalidPageTree;
    const catalog = try doc.resolveObjNoDecrypt(root_ref, scratch);
    const cat_dict = catalog.asDict() orelse return PdfError.InvalidPageTree;
    const pages_val = (try lexer.dictLookup(cat_dict, "Pages")) orelse return PdfError.InvalidPageTree;
    return pages_val.asRef() orelse return PdfError.InvalidPageTree;
}

pub fn countPages(doc: *const xref.Document, scratch: []u8) PdfError!u32 {
    const pages_ref = try getPagesRootRef(doc, scratch);
    var ctx = WalkCtx{ .doc = doc, .scratch = scratch };
    try ctx.walk(pages_ref, .{}, 0);
    return ctx.count;
}

pub fn getPage(doc: *const xref.Document, page_index: u32, scratch: []u8) PdfError!PageInfo {
    const pages_ref = try getPagesRootRef(doc, scratch);
    var ctx = WalkCtx{ .doc = doc, .scratch = scratch, .target_index = page_index };
    try ctx.walk(pages_ref, .{}, 0);
    return ctx.found_page orelse PdfError.PageOutOfRange;
}

pub fn collectPages(doc: *const xref.Document, out_pages: []PageInfo, scratch: []u8) PdfError![]PageInfo {
    const pages_ref = try getPagesRootRef(doc, scratch);
    var ctx = WalkCtx{ .doc = doc, .scratch = scratch, .out_pages = out_pages };
    try ctx.walk(pages_ref, .{}, 0);
    const n = @min(@as(usize, ctx.count), out_pages.len);
    return out_pages[0..n];
}

/// Concatenates one or more content streams belonging to `page` into `out`.
pub fn loadPageContents(
    doc: *const xref.Document,
    page: PageInfo,
    out: []u8,
    scratch: []u8,
) PdfError![]u8 {
    const cval = page.contents_val orelse return out[0..0];
    switch (cval) {
        .ref => |r| {
            const obj = try doc.resolveObjNoDecrypt(r, scratch);
            switch (obj) {
                .stream => |s| return doc.decodeStreamBytes(s, r.num, r.gen, out, scratch),
                .array => |arr| return loadContentArray(doc, arr, out, scratch),
                else => return PdfError.InvalidContentStream,
            }
        },
        .array => |arr| return loadContentArray(doc, arr, out, scratch),
        .stream => |s| return doc.decodeStreamBytes(s, page.ref.num, page.ref.gen, out, scratch),
        else => return PdfError.InvalidContentStream,
    }
}

fn loadContentArray(
    doc: *const xref.Document,
    arr_bytes: []const u8,
    out: []u8,
    scratch: []u8,
) PdfError![]u8 {
    var it = lexer.ArrayIter.init(arr_bytes);
    var w: usize = 0;
    while (try it.next()) |elem| {
        const ref = elem.asRef() orelse continue;
        const obj = try doc.resolveObjNoDecrypt(ref, scratch);
        const stm = switch (obj) {
            .stream => |s| s,
            else => return PdfError.InvalidContentStream,
        };
        if (w > 0) {
            if (w >= out.len) return PdfError.BufferTooSmall;
            out[w] = '\n';
            w += 1;
        }
        const piece = try doc.decodeStreamBytes(stm, ref.num, ref.gen, out[w..], scratch);
        w += piece.len;
    }
    return out[0..w];
}

/// Extracts outline bookmarks from `/Catalog -> /Outlines` with cycle detection.
pub fn extractOutlines(
    doc: *const xref.Document,
    pages: []const PageInfo,
    out_items: []OutlineItem,
    scratch: []u8,
) PdfError![]OutlineItem {
    const root_ref = doc.root_ref orelse return out_items[0..0];
    const catalog = try doc.resolveObjNoDecrypt(root_ref, scratch);
    const cat_dict = catalog.asDict() orelse return out_items[0..0];
    const out_val = (try lexer.dictLookup(cat_dict, "Outlines")) orelse return out_items[0..0];
    const out_obj = try doc.resolve(out_val, scratch);
    const out_dict = out_obj.asDict() orelse return out_items[0..0];
    const first_val = (try lexer.dictLookup(out_dict, "First")) orelse return out_items[0..0];
    const first_ref = first_val.asRef() orelse return out_items[0..0];

    var visited: [256]lexer.ObjRef = undefined;
    var vis_len: usize = 0;
    var count: usize = 0;
    try walkOutlineSiblings(doc, pages, first_ref, 0, out_items, &count, &visited, &vis_len, scratch);
    return out_items[0..count];
}

fn walkOutlineSiblings(
    doc: *const xref.Document,
    pages: []const PageInfo,
    start_ref: lexer.ObjRef,
    depth: u8,
    out_items: []OutlineItem,
    count: *usize,
    visited: *[256]lexer.ObjRef,
    vis_len: *usize,
    scratch: []u8,
) PdfError!void {
    if (depth >= 16) return PdfError.DepthExceeded;
    var cur_opt: ?lexer.ObjRef = start_ref;
    while (cur_opt) |ref| {
        for (visited[0..vis_len.*]) |v| {
            if (v.eql(ref)) return PdfError.CycleDetected;
        }
        if (vis_len.* >= visited.len) return PdfError.LimitExceeded;
        visited[vis_len.*] = ref;
        vis_len.* += 1;

        const val = try doc.resolveObjNoDecrypt(ref, scratch);
        const dict = val.asDict() orelse break;

        if (count.* < out_items.len) {
            var item = OutlineItem{ .ref = ref, .depth = depth };
            if (try lexer.dictLookup(dict, "Title")) |tv| {
                if (tv.asString()) |sv| {
                    var raw_buf: [256]u8 = undefined;
                    const raw = doc.decodeStringBytes(sv, ref.num, ref.gen, &raw_buf) catch &.{};
                    const utf8 = decodePdfTextString(raw, &item.title.data) catch item.title.data[0..0];
                    item.title.len = utf8.len;
                }
            }
            if (try resolveOutlineDest(doc, dict, scratch)) |dest_ref| {
                item.dest_ref = dest_ref;
                for (pages) |pg| {
                    if (pg.ref.eql(dest_ref)) {
                        item.page_index = pg.page_index;
                        break;
                    }
                }
            }
            out_items[count.*] = item;
            count.* += 1;
        }

        if (try lexer.dictLookup(dict, "First")) |fv| {
            if (fv.asRef()) |child_ref| {
                try walkOutlineSiblings(doc, pages, child_ref, depth + 1, out_items, count, visited, vis_len, scratch);
            }
        }
        cur_opt = if (try lexer.dictLookup(dict, "Next")) |nv| nv.asRef() else null;
    }
}

fn resolveOutlineDest(doc: *const xref.Document, dict: []const u8, scratch: []u8) PdfError!?lexer.ObjRef {
    if (try lexer.dictLookup(dict, "Dest")) |dv| {
        const res = try doc.resolve(dv, scratch);
        if (res.asArray()) |arr| {
            var it = lexer.ArrayIter.init(arr);
            if (try it.next()) |first| return first.asRef();
        }
    }
    if (try lexer.dictLookup(dict, "A")) |av| {
        const res = try doc.resolve(av, scratch);
        if (res.asDict()) |ad| {
            if (try lexer.dictLookup(ad, "D")) |dv| {
                const dres = try doc.resolve(dv, scratch);
                if (dres.asArray()) |arr| {
                    var it = lexer.ArrayIter.init(arr);
                    if (try it.next()) |first| return first.asRef();
                }
            }
        }
    }
    return null;
}

/// Extracts document metadata from trailer `/Info` dictionary and optional XMP stream.
pub fn extractMetadata(doc: *const xref.Document, scratch: []u8) PdfError!Metadata {
    var meta = Metadata{};
    if (doc.info_ref) |iref| {
        const val = try doc.resolveObjNoDecrypt(iref, scratch);
        if (val.asDict()) |dict| {
            readInfoField(doc, dict, "Title", iref, &meta.title.data, &meta.title.len);
            readInfoField(doc, dict, "Author", iref, &meta.author.data, &meta.author.len);
            readInfoField(doc, dict, "Subject", iref, &meta.subject.data, &meta.subject.len);
            readInfoField(doc, dict, "Keywords", iref, &meta.keywords.data, &meta.keywords.len);
            readInfoField(doc, dict, "Creator", iref, &meta.creator.data, &meta.creator.len);
            readInfoField(doc, dict, "Producer", iref, &meta.producer.data, &meta.producer.len);
            readInfoField(doc, dict, "CreationDate", iref, &meta.creation_date.data, &meta.creation_date.len);
            readInfoField(doc, dict, "ModDate", iref, &meta.mod_date.data, &meta.mod_date.len);
        }
    }

    // Fallback to XMP /Metadata stream in catalog if title or author empty.
    if (meta.title.len == 0 or meta.author.len == 0) {
        if (doc.root_ref) |rref| {
            if (doc.resolveObjNoDecrypt(rref, scratch)) |cat| {
                if (cat.asDict()) |cd| {
                    if ((lexer.dictLookup(cd, "Metadata") catch null)) |mv| {
                        if (mv.asRef()) |mref| {
                            if (doc.resolveObjNoDecrypt(mref, scratch)) |mobj| {
                                if (mobj == .stream) {
                                    var xmp_buf: [4096]u8 = undefined;
                                    if (doc.decodeStreamBytes(mobj.stream, mref.num, mref.gen, &xmp_buf, scratch)) |xmp| {
                                        if (meta.title.len == 0) {
                                            if (extractXmpTag(xmp, "dc:title")) |t| {
                                                const n = @min(t.len, meta.title.data.len);
                                                @memcpy(meta.title.data[0..n], t[0..n]);
                                                meta.title.len = n;
                                            }
                                        }
                                        if (meta.author.len == 0) {
                                            if (extractXmpTag(xmp, "dc:creator")) |a| {
                                                const n = @min(a.len, meta.author.data.len);
                                                @memcpy(meta.author.data[0..n], a[0..n]);
                                                meta.author.len = n;
                                            }
                                        }
                                    } else |_| {}
                                }
                            } else |_| {}
                        }
                    }
                }
            } else |_| {}
        }
    }
    return meta;
}

fn readInfoField(
    doc: *const xref.Document,
    dict: []const u8,
    key: []const u8,
    ref: lexer.ObjRef,
    out: []u8,
    out_len: *usize,
) void {
    const v = (lexer.dictLookup(dict, key) catch return) orelse return;
    const sv = v.asString() orelse return;
    var raw_buf: [256]u8 = undefined;
    const raw = doc.decodeStringBytes(sv, ref.num, ref.gen, &raw_buf) catch return;
    const utf8 = decodePdfTextString(raw, out) catch return;
    out_len.* = utf8.len;
}

pub fn extractXmpTag(xmp: []const u8, tag: []const u8) ?[]const u8 {
    var open_buf: [64]u8 = undefined;
    const open = std.fmt.bufPrint(&open_buf, "<{s}", .{tag}) catch return null;
    const start_pos = std.mem.indexOf(u8, xmp, open) orelse return null;
    const gt = std.mem.indexOfScalarPos(u8, xmp, start_pos, '>') orelse return null;
    var close_buf: [64]u8 = undefined;
    const close = std.fmt.bufPrint(&close_buf, "</{s}>", .{tag}) catch return null;
    const end_pos = std.mem.indexOfPos(u8, xmp, gt + 1, close) orelse return null;
    const inner = xmp[gt + 1 .. end_pos];
    // Handle nested <rdf:li ...>text</rdf:li>
    if (std.mem.indexOf(u8, inner, "<rdf:li")) |li_start| {
        const li_gt = std.mem.indexOfScalarPos(u8, inner, li_start, '>') orelse return null;
        const li_end = std.mem.indexOfPos(u8, inner, li_gt + 1, "</rdf:li>") orelse return null;
        return std.mem.trim(u8, inner[li_gt + 1 .. li_end], " \t\r\n");
    }
    return std.mem.trim(u8, inner, " \t\r\n");
}

/// Decodes a PDF text string (UTF-16BE with BOM, UTF-8 with BOM, or PDFDocEncoding) to UTF-8.
pub fn decodePdfTextString(raw: []const u8, out: []u8) PdfError![]u8 {
    if (raw.len >= 3 and raw[0] == 0xEF and raw[1] == 0xBB and raw[2] == 0xBF) {
        const s = raw[3..];
        const take = @min(s.len, out.len);
        @memcpy(out[0..take], s[0..take]);
        return out[0..take];
    }
    if (raw.len >= 2 and raw[0] == 0xFE and raw[1] == 0xFF) {
        var i: usize = 2;
        var w: usize = 0;
        while (i + 1 < raw.len) {
            const u16_val = std.mem.readInt(u16, raw[i..][0..2], .big);
            i += 2;
            var cp: u21 = u16_val;
            if (u16_val >= 0xD800 and u16_val <= 0xDBFF and i + 1 < raw.len) {
                const lo = std.mem.readInt(u16, raw[i..][0..2], .big);
                if (lo >= 0xDC00 and lo <= 0xDFFF) {
                    cp = 0x10000 + (@as(u21, u16_val - 0xD800) << 10) + (lo - 0xDC00);
                    i += 2;
                }
            }
            var enc: [4]u8 = undefined;
            const n = std.unicode.utf8Encode(cp, &enc) catch continue;
            if (n > out.len - w) break;
            @memcpy(out[w .. w + n], enc[0..n]);
            w += n;
        }
        return out[0..w];
    }
    var w: usize = 0;
    for (raw) |b| {
        const cp = pdfDocToUnicode(b);
        var enc: [4]u8 = undefined;
        const n = std.unicode.utf8Encode(cp, &enc) catch continue;
        if (n > out.len - w) break;
        @memcpy(out[w .. w + n], enc[0..n]);
        w += n;
    }
    return out[0..w];
}

fn pdfDocToUnicode(b: u8) u21 {
    if (b < 0x80 or b >= 0xA1) return b;
    return switch (b) {
        0x80 => 0x2022, // bullet
        0x81 => 0x2020, // dagger
        0x82 => 0x2021, // daggerdbl
        0x83 => 0x2026, // ellipsis
        0x84 => 0x2014, // emdash
        0x85 => 0x2013, // endash
        0x86 => 0x0192, // florin
        0x87 => 0x2044, // fraction
        0x88 => 0x2039, // guilsinglleft
        0x89 => 0x203A, // guilsinglright
        0x8A => 0x2212, // minus
        0x8B => 0x2030, // perthousand
        0x8C => 0x201E, // quotedblbase
        0x8D => 0x201C, // quotedblleft
        0x8E => 0x201D, // quotedblright
        0x8F => 0x2018, // quoteleft
        0x90 => 0x2019, // quoteright
        0x91 => 0x201A, // quotesinglbase
        0x92 => 0x2122, // trademark
        0x93 => 0xFB01, // fi
        0x94 => 0xFB02, // fl
        0x95 => 0x0141, // Lslash
        0x96 => 0x0152, // OE
        0x97 => 0x0160, // Scaron
        0x98 => 0x0178, // Ydieresis
        0x99 => 0x017D, // Zcaron
        0x9A => 0x0131, // dotlessi
        0x9B => 0x0142, // lslash
        0x9C => 0x0153, // oe
        0x9D => 0x0161, // scaron
        0x9E => 0x017E, // zcaron
        0xA0 => 0x20AC, // Euro
        else => b,
    };
}
