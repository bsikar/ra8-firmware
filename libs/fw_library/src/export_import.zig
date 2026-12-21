//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure in-memory buffer Markdown & JSON exporter and importer for highlights,
//! notes, bookmarks, and reading progress (RA8FW-1785).
//! Zero heap allocation, freestanding-compatible pure Zig.

const std = @import("std");
const ann_mod = @import("annotations.zig");

pub const Annotation = ann_mod.Annotation;
pub const Bookmark = ann_mod.Bookmark;
pub const ReadingProgress = ann_mod.ReadingProgress;
pub const HighlightColor = ann_mod.HighlightColor;

pub const ExportImportError = error{
    BufferTooSmall,
    InvalidJson,
    InvalidMarkdown,
    TextTooLong,
    CapacityExceeded,
    InvalidUtf8,
};

pub const BookMeta = struct {
    book_id: u32 = 0,
    title: []const u8 = "Untitled",
    author: []const u8 = "Unknown",
};

pub const ImportSummary = struct {
    book_id: u32 = 0,
    annotations_imported: usize = 0,
    bookmarks_imported: usize = 0,
    has_progress: bool = false,
};

// --- Fixed in-memory writer ---

const FixedWriter = struct {
    buf: []u8,
    pos: usize = 0,

    fn writeByte(self: *FixedWriter, b: u8) ExportImportError!void {
        if (self.pos >= self.buf.len) return error.BufferTooSmall;
        self.buf[self.pos] = b;
        self.pos += 1;
    }

    fn writeAll(self: *FixedWriter, s: []const u8) ExportImportError!void {
        if (self.pos + s.len > self.buf.len) return error.BufferTooSmall;
        @memcpy(self.buf[self.pos .. self.pos + s.len], s);
        self.pos += s.len;
    }

    fn writeU64(self: *FixedWriter, value: u64) ExportImportError!void {
        var tmp: [24]u8 = undefined;
        var v = value;
        var i: usize = tmp.len;
        if (v == 0) {
            try self.writeByte('0');
            return;
        }
        while (v > 0) {
            i -= 1;
            tmp[i] = @as(u8, @intCast(v % 10)) + '0';
            v /= 10;
        }
        try self.writeAll(tmp[i..]);
    }

    fn writeJsonString(self: *FixedWriter, s: []const u8) ExportImportError!void {
        try self.writeByte('"');
        for (s) |b| {
            switch (b) {
                '"' => try self.writeAll("\\\""),
                '\\' => try self.writeAll("\\\\"),
                '\n' => try self.writeAll("\\n"),
                '\r' => try self.writeAll("\\r"),
                '\t' => try self.writeAll("\\t"),
                0x08 => try self.writeAll("\\b"),
                0x0C => try self.writeAll("\\f"),
                0x00...0x07, 0x0B, 0x0E...0x1F => {
                    const hex = "0123456789abcdef";
                    try self.writeAll("\\u00");
                    try self.writeByte(hex[b >> 4]);
                    try self.writeByte(hex[b & 0x0F]);
                },
                else => try self.writeByte(b),
            }
        }
        try self.writeByte('"');
    }
};

// JSON EXPORT & IMPORT (RFC 8259)

/// Serializes book metadata, reading progress, highlights/notes, and bookmarks
/// to UTF-8 JSON into `out`. Returns the exact byte length written.
pub fn exportJson(
    meta: BookMeta,
    annotations: []const Annotation,
    bookmarks: []const Bookmark,
    progress: ?ReadingProgress,
    out: []u8,
) ExportImportError!usize {
    var w = FixedWriter{ .buf = out };
    try w.writeAll("{\n  \"schema_version\": 1,\n  \"book_id\": ");
    try w.writeU64(meta.book_id);
    try w.writeAll(",\n  \"title\": ");
    try w.writeJsonString(meta.title);
    try w.writeAll(",\n  \"author\": ");
    try w.writeJsonString(meta.author);

    try w.writeAll(",\n  \"progress\": ");
    if (progress) |p| {
        try w.writeAll("{\"chapter\": ");
        try w.writeU64(p.chapter_idx);
        try w.writeAll(", \"page\": ");
        try w.writeU64(p.page_idx);
        try w.writeAll(", \"total_pages\": ");
        try w.writeU64(p.total_pages);
        try w.writeAll(", \"chapter_offset\": ");
        try w.writeU64(p.chapter_offset);
        try w.writeAll(", \"percent_x100\": ");
        try w.writeU64(p.percent_x100);
        try w.writeAll(", \"updated_at\": ");
        try w.writeU64(p.updated_at_s);
        try w.writeByte('}');
    } else {
        try w.writeAll("null");
    }

    try w.writeAll(",\n  \"highlights\": [");
    var first_ann = true;
    for (annotations) |*a| {
        if (!a.active) continue;
        if (!first_ann) try w.writeByte(',');
        first_ann = false;
        try w.writeAll("\n    {\"id\": ");
        try w.writeU64(a.id);
        try w.writeAll(", \"chapter\": ");
        try w.writeU64(a.chapter_idx);
        try w.writeAll(", \"offset\": ");
        try w.writeU64(a.page_offset);
        try w.writeAll(", \"length\": ");
        try w.writeU64(a.length);
        try w.writeAll(", \"color\": ");
        try w.writeJsonString(a.color.name());
        try w.writeAll(", \"created_at\": ");
        try w.writeU64(a.created_at_s);
        try w.writeAll(", \"updated_at\": ");
        try w.writeU64(a.updated_at_s);
        try w.writeAll(", \"quote\": ");
        try w.writeJsonString(a.quoteSlice());
        try w.writeAll(", \"note\": ");
        try w.writeJsonString(a.noteSlice());
        try w.writeByte('}');
    }
    if (!first_ann) try w.writeAll("\n  ");
    try w.writeByte(']');

    try w.writeAll(",\n  \"bookmarks\": [");
    var first_bm = true;
    for (bookmarks) |*b| {
        if (!b.active) continue;
        if (!first_bm) try w.writeByte(',');
        first_bm = false;
        try w.writeAll("\n    {\"id\": ");
        try w.writeU64(b.id);
        try w.writeAll(", \"chapter\": ");
        try w.writeU64(b.chapter_idx);
        try w.writeAll(", \"page\": ");
        try w.writeU64(b.page_idx);
        try w.writeAll(", \"offset\": ");
        try w.writeU64(b.page_offset);
        try w.writeAll(", \"created_at\": ");
        try w.writeU64(b.created_at_s);
        try w.writeAll(", \"label\": ");
        try w.writeJsonString(b.labelSlice());
        try w.writeByte('}');
    }
    if (!first_bm) try w.writeAll("\n  ");
    try w.writeAll("]\n}\n");
    return w.pos;
}

/// Parses JSON produced by `exportJson` (or compatible schema) directly into
/// caller-owned slices with zero heap allocation.
pub fn importJson(
    json_bytes: []const u8,
    out_annotations: []Annotation,
    out_bookmarks: []Bookmark,
    out_progress: *?ReadingProgress,
) ExportImportError!ImportSummary {
    out_progress.* = null;
    var summary = ImportSummary{};
    var p = JsonParser{ .src = json_bytes };

    try p.expectByte('{');
    p.skipWs();
    if (p.peek() != '}') {
        while (true) {
            var key_buf: [64]u8 = undefined;
            const key = try p.parseStringInto(&key_buf);
            try p.expectByte(':');

            if (std.mem.eql(u8, key, "book_id")) {
                summary.book_id = std.math.cast(@TypeOf(summary.book_id), try p.parseU64()) orelse return error.InvalidJson;
            } else if (std.mem.eql(u8, key, "progress")) {
                p.skipWs();
                if (p.peek() == 'n') {
                    try p.expectLiteral("null");
                } else {
                    const prog = try parseJsonProgress(&p);
                    out_progress.* = prog;
                    summary.has_progress = true;
                }
            } else if (std.mem.eql(u8, key, "highlights")) {
                try parseJsonHighlights(&p, out_annotations, &summary);
            } else if (std.mem.eql(u8, key, "bookmarks")) {
                try parseJsonBookmarks(&p, out_bookmarks, &summary);
            } else {
                try p.skipValue(0);
            }

            p.skipWs();
            if (p.peek() == ',') {
                p.pos += 1;
                continue;
            }
            break;
        }
    }
    try p.expectByte('}');
    p.skipWs();
    if (p.pos != p.src.len) return error.InvalidJson;

    // Back-fill book_id on parsed items in case `book_id` appeared after arrays.
    for (out_annotations[0..summary.annotations_imported]) |*a| {
        if (a.book_id == 0) a.book_id = summary.book_id;
    }
    for (out_bookmarks[0..summary.bookmarks_imported]) |*b| {
        if (b.book_id == 0) b.book_id = summary.book_id;
    }
    if (out_progress.*) |*pr| {
        if (pr.book_id == 0) pr.book_id = summary.book_id;
    }
    return summary;
}

fn parseJsonProgress(p: *JsonParser) ExportImportError!ReadingProgress {
    var prog = ReadingProgress{ .active = true };
    try p.expectByte('{');
    p.skipWs();
    if (p.peek() != '}') {
        while (true) {
            var key_buf: [32]u8 = undefined;
            const key = try p.parseStringInto(&key_buf);
            try p.expectByte(':');
            if (std.mem.eql(u8, key, "book_id")) {
                prog.book_id = std.math.cast(@TypeOf(prog.book_id), try p.parseU64()) orelse return error.InvalidJson;
            } else if (std.mem.eql(u8, key, "chapter")) {
                prog.chapter_idx = std.math.cast(@TypeOf(prog.chapter_idx), try p.parseU64()) orelse return error.InvalidJson;
            } else if (std.mem.eql(u8, key, "page")) {
                prog.page_idx = std.math.cast(@TypeOf(prog.page_idx), try p.parseU64()) orelse return error.InvalidJson;
            } else if (std.mem.eql(u8, key, "total_pages")) {
                prog.total_pages = std.math.cast(@TypeOf(prog.total_pages), try p.parseU64()) orelse return error.InvalidJson;
            } else if (std.mem.eql(u8, key, "chapter_offset")) {
                prog.chapter_offset = std.math.cast(@TypeOf(prog.chapter_offset), try p.parseU64()) orelse return error.InvalidJson;
            } else if (std.mem.eql(u8, key, "percent_x100")) {
                prog.percent_x100 = @intCast(@min(try p.parseU64(), 10000));
            } else if (std.mem.eql(u8, key, "updated_at")) {
                prog.updated_at_s = try p.parseU64();
            } else {
                try p.skipValue(0);
            }
            p.skipWs();
            if (p.peek() == ',') {
                p.pos += 1;
                continue;
            }
            break;
        }
    }
    try p.expectByte('}');
    return prog;
}

fn parseJsonHighlights(
    p: *JsonParser,
    out: []Annotation,
    summary: *ImportSummary,
) ExportImportError!void {
    try p.expectByte('[');
    p.skipWs();
    if (p.peek() != ']') {
        while (true) {
            if (summary.annotations_imported >= out.len) return error.CapacityExceeded;
            var a = Annotation{ .active = true, .book_id = summary.book_id };
            try p.expectByte('{');
            p.skipWs();
            if (p.peek() != '}') {
                while (true) {
                    var key_buf: [32]u8 = undefined;
                    const key = try p.parseStringInto(&key_buf);
                    try p.expectByte(':');
                    if (std.mem.eql(u8, key, "id")) {
                        a.id = std.math.cast(@TypeOf(a.id), try p.parseU64()) orelse return error.InvalidJson;
                    } else if (std.mem.eql(u8, key, "book_id")) {
                        a.book_id = std.math.cast(@TypeOf(a.book_id), try p.parseU64()) orelse return error.InvalidJson;
                    } else if (std.mem.eql(u8, key, "chapter")) {
                        a.chapter_idx = std.math.cast(@TypeOf(a.chapter_idx), try p.parseU64()) orelse return error.InvalidJson;
                    } else if (std.mem.eql(u8, key, "offset")) {
                        a.page_offset = std.math.cast(@TypeOf(a.page_offset), try p.parseU64()) orelse return error.InvalidJson;
                    } else if (std.mem.eql(u8, key, "length")) {
                        a.length = std.math.cast(@TypeOf(a.length), try p.parseU64()) orelse return error.InvalidJson;
                    } else if (std.mem.eql(u8, key, "color")) {
                        var cbuf: [16]u8 = undefined;
                        const cname = try p.parseStringInto(&cbuf);
                        a.color = HighlightColor.fromName(cname) orelse .yellow;
                    } else if (std.mem.eql(u8, key, "created_at")) {
                        a.created_at_s = try p.parseU64();
                    } else if (std.mem.eql(u8, key, "updated_at")) {
                        a.updated_at_s = try p.parseU64();
                    } else if (std.mem.eql(u8, key, "quote")) {
                        const q = try p.parseStringInto(&a.quote);
                        a.quote_len = @intCast(q.len);
                    } else if (std.mem.eql(u8, key, "note")) {
                        const n = try p.parseStringInto(&a.note);
                        a.note_len = @intCast(n.len);
                    } else {
                        try p.skipValue(0);
                    }
                    p.skipWs();
                    if (p.peek() == ',') {
                        p.pos += 1;
                        continue;
                    }
                    break;
                }
            }
            try p.expectByte('}');
            out[summary.annotations_imported] = a;
            summary.annotations_imported += 1;
            p.skipWs();
            if (p.peek() == ',') {
                p.pos += 1;
                continue;
            }
            break;
        }
    }
    try p.expectByte(']');
}

fn parseJsonBookmarks(
    p: *JsonParser,
    out: []Bookmark,
    summary: *ImportSummary,
) ExportImportError!void {
    try p.expectByte('[');
    p.skipWs();
    if (p.peek() != ']') {
        while (true) {
            if (summary.bookmarks_imported >= out.len) return error.CapacityExceeded;
            var b = Bookmark{ .active = true, .book_id = summary.book_id };
            try p.expectByte('{');
            p.skipWs();
            if (p.peek() != '}') {
                while (true) {
                    var key_buf: [32]u8 = undefined;
                    const key = try p.parseStringInto(&key_buf);
                    try p.expectByte(':');
                    if (std.mem.eql(u8, key, "id")) {
                        b.id = std.math.cast(@TypeOf(b.id), try p.parseU64()) orelse return error.InvalidJson;
                    } else if (std.mem.eql(u8, key, "book_id")) {
                        b.book_id = std.math.cast(@TypeOf(b.book_id), try p.parseU64()) orelse return error.InvalidJson;
                    } else if (std.mem.eql(u8, key, "chapter")) {
                        b.chapter_idx = std.math.cast(@TypeOf(b.chapter_idx), try p.parseU64()) orelse return error.InvalidJson;
                    } else if (std.mem.eql(u8, key, "page")) {
                        b.page_idx = std.math.cast(@TypeOf(b.page_idx), try p.parseU64()) orelse return error.InvalidJson;
                    } else if (std.mem.eql(u8, key, "offset")) {
                        b.page_offset = std.math.cast(@TypeOf(b.page_offset), try p.parseU64()) orelse return error.InvalidJson;
                    } else if (std.mem.eql(u8, key, "created_at")) {
                        b.created_at_s = try p.parseU64();
                    } else if (std.mem.eql(u8, key, "label")) {
                        const l = try p.parseStringInto(&b.label);
                        b.label_len = @intCast(l.len);
                    } else {
                        try p.skipValue(0);
                    }
                    p.skipWs();
                    if (p.peek() == ',') {
                        p.pos += 1;
                        continue;
                    }
                    break;
                }
            }
            try p.expectByte('}');
            out[summary.bookmarks_imported] = b;
            summary.bookmarks_imported += 1;
            p.skipWs();
            if (p.peek() == ',') {
                p.pos += 1;
                continue;
            }
            break;
        }
    }
    try p.expectByte(']');
}

const JsonParser = struct {
    src: []const u8,
    pos: usize = 0,

    fn skipWs(self: *JsonParser) void {
        while (self.pos < self.src.len) {
            switch (self.src[self.pos]) {
                ' ', '\t', '\r', '\n' => self.pos += 1,
                else => break,
            }
        }
    }

    fn peek(self: *JsonParser) u8 {
        self.skipWs();
        return if (self.pos < self.src.len) self.src[self.pos] else 0;
    }

    fn expectByte(self: *JsonParser, expected: u8) ExportImportError!void {
        self.skipWs();
        if (self.pos >= self.src.len or self.src[self.pos] != expected) {
            return error.InvalidJson;
        }
        self.pos += 1;
    }

    fn expectLiteral(self: *JsonParser, lit: []const u8) ExportImportError!void {
        self.skipWs();
        if (self.pos + lit.len > self.src.len or !std.mem.eql(u8, self.src[self.pos .. self.pos + lit.len], lit)) {
            return error.InvalidJson;
        }
        self.pos += lit.len;
    }

    fn parseU64(self: *JsonParser) ExportImportError!u64 {
        self.skipWs();
        if (self.pos >= self.src.len) return error.InvalidJson;
        const start = self.pos;
        var val: u64 = 0;
        while (self.pos < self.src.len) {
            const c = self.src[self.pos];
            if (c < '0' or c > '9') break;
            val = std.math.mul(u64, val, 10) catch return error.InvalidJson;
            val = std.math.add(u64, val, c - '0') catch return error.InvalidJson;
            self.pos += 1;
        }
        if (self.pos == start) return error.InvalidJson;
        return val;
    }

    fn parseHex4(self: *JsonParser) ExportImportError!u16 {
        if (self.pos + 4 > self.src.len) return error.InvalidJson;
        var v: u16 = 0;
        for (self.src[self.pos .. self.pos + 4]) |c| {
            const d: u16 = switch (c) {
                '0'...'9' => c - '0',
                'a'...'f' => c - 'a' + 10,
                'A'...'F' => c - 'A' + 10,
                else => return error.InvalidJson,
            };
            v = (v << 4) | d;
        }
        self.pos += 4;
        return v;
    }

    fn parseStringInto(self: *JsonParser, out: []u8) ExportImportError![]const u8 {
        try self.expectByte('"');
        var wpos: usize = 0;
        while (self.pos < self.src.len) {
            const b = self.src[self.pos];
            self.pos += 1;
            if (b == '"') return out[0..wpos];
            if (b < 0x20) return error.InvalidJson;
            if (b == '\\') {
                if (self.pos >= self.src.len) return error.InvalidJson;
                const esc = self.src[self.pos];
                self.pos += 1;
                switch (esc) {
                    '"', '\\', '/' => {
                        if (wpos >= out.len) return error.TextTooLong;
                        out[wpos] = esc;
                        wpos += 1;
                    },
                    'n' => {
                        if (wpos >= out.len) return error.TextTooLong;
                        out[wpos] = '\n';
                        wpos += 1;
                    },
                    'r' => {
                        if (wpos >= out.len) return error.TextTooLong;
                        out[wpos] = '\r';
                        wpos += 1;
                    },
                    't' => {
                        if (wpos >= out.len) return error.TextTooLong;
                        out[wpos] = '\t';
                        wpos += 1;
                    },
                    'b' => {
                        if (wpos >= out.len) return error.TextTooLong;
                        out[wpos] = 0x08;
                        wpos += 1;
                    },
                    'f' => {
                        if (wpos >= out.len) return error.TextTooLong;
                        out[wpos] = 0x0C;
                        wpos += 1;
                    },
                    'u' => {
                        const hi_unit = try self.parseHex4();
                        var cp: u21 = hi_unit;
                        if (hi_unit >= 0xD800 and hi_unit <= 0xDBFF) {
                            if (self.pos + 2 > self.src.len or self.src[self.pos] != '\\' or self.src[self.pos + 1] != 'u') {
                                return error.InvalidJson;
                            }
                            self.pos += 2;
                            const lo_unit = try self.parseHex4();
                            if (lo_unit < 0xDC00 or lo_unit > 0xDFFF) return error.InvalidJson;
                            cp = 0x10000 + ((@as(u21, hi_unit - 0xD800) << 10) | @as(u21, lo_unit - 0xDC00));
                        } else if (hi_unit >= 0xDC00 and hi_unit <= 0xDFFF) {
                            return error.InvalidJson;
                        }
                        var utf8_buf: [4]u8 = undefined;
                        const ulen = std.unicode.utf8Encode(cp, &utf8_buf) catch return error.InvalidUtf8;
                        if (wpos + ulen > out.len) return error.TextTooLong;
                        @memcpy(out[wpos .. wpos + ulen], utf8_buf[0..ulen]);
                        wpos += ulen;
                    },
                    else => return error.InvalidJson,
                }
            } else {
                if (wpos >= out.len) return error.TextTooLong;
                out[wpos] = b;
                wpos += 1;
            }
        }
        return error.InvalidJson;
    }

    fn skipString(self: *JsonParser) ExportImportError!void {
        try self.expectByte('"');
        while (self.pos < self.src.len) {
            const b = self.src[self.pos];
            self.pos += 1;
            if (b == '"') return;
            if (b < 0x20) return error.InvalidJson;
            if (b == '\\') {
                if (self.pos >= self.src.len) return error.InvalidJson;
                const esc = self.src[self.pos];
                self.pos += 1;
                if (esc == 'u') _ = try self.parseHex4();
            }
        }
        return error.InvalidJson;
    }

    fn skipValue(self: *JsonParser, depth: u8) ExportImportError!void {
        if (depth >= 16) return error.InvalidJson;
        const c = self.peek();
        switch (c) {
            '"' => try self.skipString(),
            '{' => {
                self.pos += 1;
                self.skipWs();
                if (self.peek() != '}') {
                    while (true) {
                        try self.skipString();
                        try self.expectByte(':');
                        try self.skipValue(depth + 1);
                        self.skipWs();
                        if (self.peek() == ',') {
                            self.pos += 1;
                            continue;
                        }
                        break;
                    }
                }
                try self.expectByte('}');
            },
            '[' => {
                self.pos += 1;
                self.skipWs();
                if (self.peek() != ']') {
                    while (true) {
                        try self.skipValue(depth + 1);
                        self.skipWs();
                        if (self.peek() == ',') {
                            self.pos += 1;
                            continue;
                        }
                        break;
                    }
                }
                try self.expectByte(']');
            },
            't' => try self.expectLiteral("true"),
            'f' => try self.expectLiteral("false"),
            'n' => try self.expectLiteral("null"),
            '-', '0'...'9' => {
                if (c == '-') self.pos += 1;
                if (self.pos >= self.src.len or self.src[self.pos] < '0' or self.src[self.pos] > '9') {
                    return error.InvalidJson;
                }
                while (self.pos < self.src.len) {
                    switch (self.src[self.pos]) {
                        '0'...'9', '.', 'e', 'E', '+', '-' => self.pos += 1,
                        else => break,
                    }
                }
            },
            else => return error.InvalidJson,
        }
    }
};

// MARKDOWN EXPORT & IMPORT

/// Exports book highlights, notes, bookmarks, and reading progress as readable
/// Markdown with structured HTML metadata comments enabling lossless round-trip
/// re-import. Pure in-memory buffer API.
pub fn exportMarkdown(
    meta: BookMeta,
    annotations: []const Annotation,
    bookmarks: []const Bookmark,
    progress: ?ReadingProgress,
    out: []u8,
) ExportImportError!usize {
    var w = FixedWriter{ .buf = out };
    try w.writeAll("# ");
    try w.writeAll(meta.title);
    try w.writeAll("\nBy ");
    try w.writeAll(meta.author);
    try w.writeAll("\n<!-- fw_library:book id=");
    try w.writeU64(meta.book_id);
    try w.writeAll(" -->\n");

    if (progress) |p| {
        try w.writeAll("<!-- fw_library:progress chapter=");
        try w.writeU64(p.chapter_idx);
        try w.writeAll(" page=");
        try w.writeU64(p.page_idx);
        try w.writeAll(" total_pages=");
        try w.writeU64(p.total_pages);
        try w.writeAll(" offset=");
        try w.writeU64(p.chapter_offset);
        try w.writeAll(" percent_x100=");
        try w.writeU64(p.percent_x100);
        try w.writeAll(" updated_at=");
        try w.writeU64(p.updated_at_s);
        try w.writeAll(" -->\n");
    }

    try w.writeAll("\n## Highlights & Notes\n");
    for (annotations) |*a| {
        if (!a.active) continue;
        try w.writeAll("\n### Chapter ");
        try w.writeU64(a.chapter_idx);
        try w.writeAll(" (offset ");
        try w.writeU64(a.page_offset);
        try w.writeAll(", len ");
        try w.writeU64(a.length);
        try w.writeAll(", ");
        try w.writeAll(a.color.name());
        try w.writeAll(")\n<!-- fw_library:highlight id=");
        try w.writeU64(a.id);
        try w.writeAll(" chapter=");
        try w.writeU64(a.chapter_idx);
        try w.writeAll(" offset=");
        try w.writeU64(a.page_offset);
        try w.writeAll(" length=");
        try w.writeU64(a.length);
        try w.writeAll(" color=");
        try w.writeAll(a.color.name());
        try w.writeAll(" created_at=");
        try w.writeU64(a.created_at_s);
        try w.writeAll(" updated_at=");
        try w.writeU64(a.updated_at_s);
        try w.writeAll(" -->\n");

        // Write multi-line blockquote cleanly.
        const q = a.quoteSlice();
        var qpos: usize = 0;
        while (true) {
            const nl = std.mem.indexOfScalarPos(u8, q, qpos, '\n');
            const line = if (nl) |end| q[qpos..end] else q[qpos..];
            try w.writeAll("> ");
            try w.writeAll(line);
            try w.writeByte('\n');
            if (nl) |end| {
                qpos = end + 1;
            } else break;
        }
        const note = a.noteSlice();
        if (note.len > 0) {
            try w.writeAll("\nNote: ");
            var npos: usize = 0;
            while (npos < note.len) : (npos += 1) {
                if (note[npos] == '\n') {
                    try w.writeAll("\\n");
                } else {
                    try w.writeByte(note[npos]);
                }
            }
            try w.writeByte('\n');
        }
    }

    try w.writeAll("\n## Bookmarks\n\n");
    for (bookmarks) |*b| {
        if (!b.active) continue;
        try w.writeAll("- **Chapter ");
        try w.writeU64(b.chapter_idx);
        try w.writeAll(", Page ");
        try w.writeU64(b.page_idx);
        try w.writeAll("**");
        if (b.label_len > 0) {
            try w.writeAll(" -- ");
            try w.writeAll(b.labelSlice());
        }
        try w.writeAll(" <!-- fw_library:bookmark id=");
        try w.writeU64(b.id);
        try w.writeAll(" chapter=");
        try w.writeU64(b.chapter_idx);
        try w.writeAll(" page=");
        try w.writeU64(b.page_idx);
        try w.writeAll(" offset=");
        try w.writeU64(b.page_offset);
        try w.writeAll(" created_at=");
        try w.writeU64(b.created_at_s);
        try w.writeAll(" -->\n");
    }

    return w.pos;
}

/// Imports highlights, notes, bookmarks, and reading progress from Markdown
/// produced by `exportMarkdown` (and also accepts hand-authored `> quote` +
/// `Note: ...` blocks).
pub fn importMarkdown(
    md_bytes: []const u8,
    out_annotations: []Annotation,
    out_bookmarks: []Bookmark,
    out_progress: *?ReadingProgress,
) ExportImportError!ImportSummary {
    out_progress.* = null;
    var summary = ImportSummary{};

    var current_ann: ?Annotation = null;
    var saw_quote_line = false;

    var line_iter = std.mem.splitScalar(u8, md_bytes, '\n');
    while (line_iter.next()) |raw_line| {
        const line = std.mem.trimEnd(u8, raw_line, "\r");

        if (std.mem.startsWith(u8, line, "<!-- fw_library:book ")) {
            summary.book_id = std.math.cast(@TypeOf(summary.book_id), parseKvU64(line, "id") orelse 0) orelse return error.InvalidMarkdown;
            continue;
        }
        if (std.mem.startsWith(u8, line, "<!-- fw_library:progress ")) {
            out_progress.* = .{
                .book_id = summary.book_id,
                .chapter_idx = @intCast(@min(parseKvU64(line, "chapter") orelse 0, std.math.maxInt(u32))),
                .page_idx = @intCast(@min(parseKvU64(line, "page") orelse 0, std.math.maxInt(u32))),
                .total_pages = @intCast(@min(parseKvU64(line, "total_pages") orelse 0, std.math.maxInt(u32))),
                .chapter_offset = @intCast(@min(parseKvU64(line, "offset") orelse 0, std.math.maxInt(u32))),
                .percent_x100 = @intCast(@min(parseKvU64(line, "percent_x100") orelse 0, 10000)),
                .updated_at_s = parseKvU64(line, "updated_at") orelse 0,
                .active = true,
            };
            summary.has_progress = true;
            continue;
        }
        if (std.mem.startsWith(u8, line, "<!-- fw_library:highlight ")) {
            if (current_ann) |ann| {
                try pushAnnotation(ann, out_annotations, &summary);
            }
            var color = HighlightColor.yellow;
            if (parseKvStr(line, "color")) |cname| {
                color = HighlightColor.fromName(cname) orelse .yellow;
            }
            current_ann = .{
                .id = @intCast(@min(parseKvU64(line, "id") orelse 0, std.math.maxInt(u32))),
                .book_id = summary.book_id,
                .chapter_idx = @intCast(@min(parseKvU64(line, "chapter") orelse 0, std.math.maxInt(u32))),
                .page_offset = @intCast(@min(parseKvU64(line, "offset") orelse 0, std.math.maxInt(u32))),
                .length = @intCast(@min(parseKvU64(line, "length") orelse 0, std.math.maxInt(u32))),
                .color = color,
                .created_at_s = parseKvU64(line, "created_at") orelse 0,
                .updated_at_s = parseKvU64(line, "updated_at") orelse 0,
                .active = true,
            };
            saw_quote_line = false;
            continue;
        }
        if (std.mem.startsWith(u8, line, "> ")) {
            if (current_ann == null) {
                // Support hand-authored plain Markdown blockquote without comment header.
                current_ann = .{ .book_id = summary.book_id, .active = true };
                saw_quote_line = false;
            }
            const qline = line[2..];
            var ann = &current_ann.?;
            if (saw_quote_line) {
                if (ann.quote_len + 1 > ann_mod.MAX_QUOTE_LEN) return error.TextTooLong;
                ann.quote[ann.quote_len] = '\n';
                ann.quote_len += 1;
            }
            if (ann.quote_len + qline.len > ann_mod.MAX_QUOTE_LEN) return error.TextTooLong;
            @memcpy(ann.quote[ann.quote_len .. ann.quote_len + qline.len], qline);
            ann.quote_len += @intCast(qline.len);
            saw_quote_line = true;
            continue;
        }
        if (std.mem.startsWith(u8, line, "Note: ")) {
            if (current_ann != null) {
                var ann = &current_ann.?;
                const raw_note = line[6..];
                var i: usize = 0;
                var nlen: usize = 0;
                while (i < raw_note.len) : (i += 1) {
                    if (nlen >= ann_mod.MAX_NOTE_LEN) return error.TextTooLong;
                    if (raw_note[i] == '\\' and i + 1 < raw_note.len and raw_note[i + 1] == 'n') {
                        ann.note[nlen] = '\n';
                        nlen += 1;
                        i += 1;
                    } else {
                        ann.note[nlen] = raw_note[i];
                        nlen += 1;
                    }
                }
                ann.note_len = @intCast(nlen);
            }
            continue;
        }
        if (std.mem.startsWith(u8, line, "## Bookmarks")) {
            if (current_ann) |ann| {
                try pushAnnotation(ann, out_annotations, &summary);
                current_ann = null;
            }
            continue;
        }
        if (std.mem.startsWith(u8, line, "- ")) {
            if (std.mem.indexOf(u8, line, "<!-- fw_library:bookmark ")) |meta_pos| {
                if (summary.bookmarks_imported >= out_bookmarks.len) return error.CapacityExceeded;
                const meta_part = line[meta_pos..];
                var bm = Bookmark{
                    .id = @intCast(@min(parseKvU64(meta_part, "id") orelse 0, std.math.maxInt(u32))),
                    .book_id = summary.book_id,
                    .chapter_idx = @intCast(@min(parseKvU64(meta_part, "chapter") orelse 0, std.math.maxInt(u32))),
                    .page_idx = @intCast(@min(parseKvU64(meta_part, "page") orelse 0, std.math.maxInt(u32))),
                    .page_offset = @intCast(@min(parseKvU64(meta_part, "offset") orelse 0, std.math.maxInt(u32))),
                    .created_at_s = parseKvU64(meta_part, "created_at") orelse 0,
                    .active = true,
                };
                if (std.mem.indexOf(u8, line[0..meta_pos], " -- ")) |sep| {
                    const label_raw = std.mem.trim(u8, line[sep + 4 .. meta_pos], " ");
                    if (label_raw.len > ann_mod.MAX_LABEL_LEN) return error.TextTooLong;
                    @memcpy(bm.label[0..label_raw.len], label_raw);
                    bm.label_len = @intCast(label_raw.len);
                }
                out_bookmarks[summary.bookmarks_imported] = bm;
                summary.bookmarks_imported += 1;
            }
        }
    }

    if (current_ann) |ann| {
        try pushAnnotation(ann, out_annotations, &summary);
    }
    return summary;
}

fn pushAnnotation(
    ann: Annotation,
    out: []Annotation,
    summary: *ImportSummary,
) ExportImportError!void {
    if (summary.annotations_imported >= out.len) return error.CapacityExceeded;
    out[summary.annotations_imported] = ann;
    summary.annotations_imported += 1;
}

fn parseKvStr(haystack: []const u8, key: []const u8) ?[]const u8 {
    var pos: usize = 0;
    while (pos < haystack.len) {
        const idx = std.mem.indexOfPos(u8, haystack, pos, key) orelse return null;
        const after_key = idx + key.len;
        const valid_prev = (idx == 0 or haystack[idx - 1] == ' ');
        if (valid_prev and after_key < haystack.len and haystack[after_key] == '=') {
            const val_start = after_key + 1;
            var val_end = val_start;
            while (val_end < haystack.len and haystack[val_end] != ' ' and haystack[val_end] != '\t') : (val_end += 1) {}
            return haystack[val_start..val_end];
        }
        pos = idx + 1;
    }
    return null;
}

fn parseKvU64(haystack: []const u8, key: []const u8) ?u64 {
    const val = parseKvStr(haystack, key) orelse return null;
    return std.fmt.parseInt(u64, val, 10) catch null;
}

test "JSON and Markdown export/import round-trip Unicode, escapes, bookmarks, and progress" {
    var a1 = Annotation{
        .id = 1,
        .book_id = 42,
        .chapter_idx = 3,
        .page_offset = 128,
        .length = 34,
        .color = .green,
        .created_at_s = 1_700_000_001,
        .updated_at_s = 1_700_000_050,
        .active = true,
    };
    try a1.setQuote("Line 1 \"quoted\" \\ path\n東京駅前図書館");
    try a1.setNote("Note with\nnewline & \"quotes\"");

    var bm1 = Bookmark{
        .id = 9,
        .book_id = 42,
        .chapter_idx = 4,
        .page_idx = 11,
        .page_offset = 512,
        .created_at_s = 1_700_000_100,
        .active = true,
    };
    try bm1.setLabel("Key theorem");

    const prog = ReadingProgress{
        .book_id = 42,
        .chapter_idx = 4,
        .page_idx = 12,
        .total_pages = 200,
        .chapter_offset = 1024,
        .percent_x100 = 600,
        .updated_at_s = 1_700_000_200,
        .active = true,
    };

    const meta = BookMeta{ .book_id = 42, .title = "Quantum \"Optics\" & 電子書籍", .author = "A. Author" };
    const anns = [_]Annotation{a1};
    const bms = [_]Bookmark{bm1};

    var json_buf: [4096]u8 = undefined;
    const jlen = try exportJson(meta, &anns, &bms, prog, &json_buf);

    var out_anns: [4]Annotation = undefined;
    var out_bms: [4]Bookmark = undefined;
    var out_prog: ?ReadingProgress = null;
    const jsum = try importJson(json_buf[0..jlen], &out_anns, &out_bms, &out_prog);
    try std.testing.expectEqual(@as(u32, 42), jsum.book_id);
    try std.testing.expectEqual(@as(usize, 1), jsum.annotations_imported);
    try std.testing.expectEqual(@as(usize, 1), jsum.bookmarks_imported);
    try std.testing.expectEqualStrings(a1.quoteSlice(), out_anns[0].quoteSlice());
    try std.testing.expectEqualStrings(a1.noteSlice(), out_anns[0].noteSlice());
    try std.testing.expectEqualStrings("Key theorem", out_bms[0].labelSlice());
    try std.testing.expectEqual(@as(u16, 600), out_prog.?.percent_x100);

    var md_buf: [4096]u8 = undefined;
    const mlen = try exportMarkdown(meta, &anns, &bms, prog, &md_buf);
    var md_anns: [4]Annotation = undefined;
    var md_bms: [4]Bookmark = undefined;
    var md_prog: ?ReadingProgress = null;
    const msum = try importMarkdown(md_buf[0..mlen], &md_anns, &md_bms, &md_prog);
    try std.testing.expectEqual(@as(u32, 42), msum.book_id);
    try std.testing.expectEqual(@as(usize, 1), msum.annotations_imported);
    try std.testing.expectEqual(@as(usize, 1), msum.bookmarks_imported);
    try std.testing.expectEqualStrings(a1.quoteSlice(), md_anns[0].quoteSlice());
    try std.testing.expectEqualStrings(a1.noteSlice(), md_anns[0].noteSlice());
    try std.testing.expectEqualStrings("Key theorem", md_bms[0].labelSlice());
    try std.testing.expectEqual(@as(u16, 600), md_prog.?.percent_x100);
}

test "JSON import handles unicode surrogate pairs, shuffled keys, extra fields, and rejects malformed input" {
    // Surrogate pair \uD83D\uDCDA == U+1F4DA ("📚") + \u6771\u4EAC ("東京")
    const json =
        \\{
        \\  "extra_nested": {"a": [true, false, null, -12.5e2]},
        \\  "highlights": [
        \\    {
        \\      "note": "Emoji \uD83D\uDCDA and \u6771\u4EAC\t\"ok\"",
        \\      "quote": "LineA\nLineB\\C",
        \\      "color": "pink",
        \\      "length": 15,
        \\      "offset": 90,
        \\      "chapter": 2,
        \\      "id": 77,
        \\      "created_at": 100,
        \\      "updated_at": 200,
        \\      "unknown_tag": "ignored"
        \\    }
        \\  ],
        \\  "bookmarks": [],
        \\  "progress": null,
        \\  "book_id": 55
        \\}
    ;

    var anns: [4]Annotation = undefined;
    var bms: [4]Bookmark = undefined;
    var prog: ?ReadingProgress = null;
    const sum = try importJson(json, &anns, &bms, &prog);

    try std.testing.expectEqual(@as(u32, 55), sum.book_id);
    try std.testing.expectEqual(@as(usize, 1), sum.annotations_imported);
    try std.testing.expect(!sum.has_progress);
    try std.testing.expect(prog == null);
    try std.testing.expectEqual(@as(u32, 55), anns[0].book_id);
    try std.testing.expectEqual(@as(u32, 77), anns[0].id);
    try std.testing.expectEqual(HighlightColor.pink, anns[0].color);
    try std.testing.expectEqualStrings("LineA\nLineB\\C", anns[0].quoteSlice());
    try std.testing.expectEqualStrings("Emoji \xf0\x9f\x93\x9a and 東京\t\"ok\"", anns[0].noteSlice());

    // Malformed JSON cases must fail cleanly.
    try std.testing.expectError(error.InvalidJson, importJson("{", &anns, &bms, &prog));
    try std.testing.expectError(error.InvalidJson, importJson("{} trailing", &anns, &bms, &prog));
    try std.testing.expectError(
        error.InvalidJson,
        importJson("{\"highlights\":[{\"quote\":\"\\uD800\"}]}", &anns, &bms, &prog),
    );
    try std.testing.expectError(
        error.CapacityExceeded,
        importJson(json, anns[0..0], &bms, &prog),
    );
}

test "Markdown import handles hand-authored notes and BufferTooSmall on tiny export buffer" {
    const hand_md =
        \\# Personal Reading Notes
        \\
        \\> First highlighted sentence
        \\> continued on line two.
        \\
        \\Note: Remember to cross-check chapter 5.
        \\
    ;
    var anns: [4]Annotation = undefined;
    var bms: [4]Bookmark = undefined;
    var prog: ?ReadingProgress = null;
    const sum = try importMarkdown(hand_md, &anns, &bms, &prog);

    try std.testing.expectEqual(@as(usize, 1), sum.annotations_imported);
    try std.testing.expectEqualStrings(
        "First highlighted sentence\ncontinued on line two.",
        anns[0].quoteSlice(),
    );
    try std.testing.expectEqualStrings(
        "Remember to cross-check chapter 5.",
        anns[0].noteSlice(),
    );

    // Export into too-small buffer returns error.BufferTooSmall cleanly.
    var tiny: [16]u8 = undefined;
    const meta = BookMeta{ .book_id = 1, .title = "Book", .author = "Author" };
    try std.testing.expectError(
        error.BufferTooSmall,
        exportJson(meta, anns[0..1], bms[0..0], null, &tiny),
    );
    try std.testing.expectError(
        error.BufferTooSmall,
        exportMarkdown(meta, anns[0..1], bms[0..0], null, &tiny),
    );
}
