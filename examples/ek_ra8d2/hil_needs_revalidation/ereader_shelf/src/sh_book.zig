//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Format-agnostic book backend: rabook (.rabook) + epub (.epub).
//! [Ring 6 / App] {World: NS}

const sh = @import("sh_types.zig");
const util = @import("sh_util.zig");
const sd = @import("sh_sd.zig");
const img = @import("sh_image.zig");
const paged = @import("sh_paged.zig");

const k_sh_xhtml_cap: usize = 256 * 1024;
const k_sh_cover_cap: usize = 512 * 1024;
const k_sh_arena_cap: usize = 64 * 1024;
const k_sh_col_white: u32 = 0xFFFFFF;
const k_sh_luma_r: u32 = 77;
const k_sh_luma_g: u32 = 150;
const k_sh_luma_b: u32 = 29;
const k_sh_luma_sh: u5 = 8;
const k_sh_r5_sh: u5 = 11;
const k_sh_g6_sh: u5 = 5;
const k_sh_r5_mask: u32 = 0x1F;
const k_sh_g6_mask: u32 = 0x3F;
const k_sh_5to8: u5 = 3;
const k_sh_6to8: u5 = 2;

const k_u8_1max: u32 = 0x80;
const k_u8_2max: u32 = 0x800;
const k_u8_cont: u32 = 0x80;
const k_u8_2lead: u32 = 0xC0;
const k_u8_3lead: u32 = 0xE0;
const k_u8_data: u32 = 0x3F;
const k_u8_sh6: u5 = 6;
const k_u8_sh12: u5 = 12;
const k_ent_dec: u32 = 10;
const k_ent_hex: u32 = 16;
const k_ent_a10: u32 = 10;

pub var s_epub: sh.EpubBook = .{};
pub var s_epub_open: bool = false;
var s_xhtml: [k_sh_xhtml_cap]u8 align(8) linksection(".sdram_data") = undefined;
var s_cover: [k_sh_cover_cap]u8 align(8) linksection(".sdram_data") = undefined;
var s_arena: [k_sh_arena_cap]u8 align(8) linksection(".sdram_data") = undefined;
var s_thumb_rgb: [sh.k_sh_thumb_w * sh.k_sh_thumb_h]u16 align(8) linksection(".sdram_data") = undefined;

inline fn epub_get_chapter_count(book: *const sh.EpubBook, out_count: *u16) u32 {
    const Abi = struct {
        extern fn epub_get_chapter_count(book: *const sh.EpubBook, out_count: *u16) callconv(.c) u16;
    };
    return @intCast(Abi.epub_get_chapter_count(book, out_count));
}
inline fn epub_load_chapter(book: *sh.EpubBook, chapter_idx: u16, out_buf: [*]u8, max_len: usize, got_len: *usize) u32 {
    const Abi = struct {
        extern fn epub_load_chapter(book: *sh.EpubBook, chapter_idx: u16, out_buf: [*]u8, max_len: usize, got_len: *usize) callconv(.c) u16;
    };
    return @intCast(Abi.epub_load_chapter(book, chapter_idx, out_buf, max_len, got_len));
}
inline fn epub_get_toc_count(book: *const sh.EpubBook, out_count: *u16) u32 {
    const Abi = struct {
        extern fn epub_get_toc_count(book: *const sh.EpubBook, out_count: *u16) callconv(.c) u16;
    };
    return @intCast(Abi.epub_get_toc_count(book, out_count));
}
inline fn epub_get_toc_entry(book: *const sh.EpubBook, idx: u16, out_entry: *sh.EpubTocEntry) u32 {
    const Abi = struct {
        extern fn epub_get_toc_entry(book: *const sh.EpubBook, idx: u16, out_entry: *sh.EpubTocEntry) callconv(.c) u16;
    };
    return @intCast(Abi.epub_get_toc_entry(book, idx, out_entry));
}
inline fn epub_toc_entry_to_chapter(book: *const sh.EpubBook, toc_idx: u16, out_chapter_idx: *u16) u32 {
    const Abi = struct {
        extern fn epub_toc_entry_to_chapter(book: *const sh.EpubBook, toc_idx: u16, out_chapter_idx: *u16) callconv(.c) u16;
    };
    return @intCast(Abi.epub_toc_entry_to_chapter(book, toc_idx, out_chapter_idx));
}
inline fn epub_get_metadata(book: *const sh.EpubBook, out_meta: *sh.EpubMetadata) u32 {
    const Abi = struct {
        extern fn epub_get_metadata(book: *const sh.EpubBook, out_meta: *sh.EpubMetadata) callconv(.c) u16;
    };
    return @intCast(Abi.epub_get_metadata(book, out_meta));
}
inline fn epub_get_cover_image(book: *sh.EpubBook, out_buf: [*]u8, max_len: usize, got_len: *usize) u32 {
    const Abi = struct {
        extern fn epub_get_cover_image(book: *sh.EpubBook, out_buf: [*]u8, max_len: usize, got_len: *usize) callconv(.c) u16;
    };
    return @intCast(Abi.epub_get_cover_image(book, out_buf, max_len, got_len));
}
inline fn book_src_read(src: *const sh.BookSrc, off: u32, dst: *anyopaque, len: u32) u32 {
    const Abi = struct {
        extern fn book_src_read(src: *const sh.BookSrc, off: u32, dst: *anyopaque, len: u32) callconv(.c) u16;
    };
    return @intCast(Abi.book_src_read(src, off, dst, len));
}
inline fn book_chapter_text_src(src: *const sh.BookSrc, chapter: u32, out: [*]u8, cap: usize, out_len: *usize) u32 {
    const Abi = struct {
        extern fn book_chapter_text_src(src: *const sh.BookSrc, chapter: u32, out: [*]u8, cap: usize, out_len: *usize) callconv(.c) u16;
    };
    return @intCast(Abi.book_chapter_text_src(src, chapter, out, cap, out_len));
}

pub var comicOpenHook: *const fn (u16) bool = undefined;
pub var comicCloseHook: *const fn () void = undefined;
pub var decodeCoverHook: *const fn (u16, *const sh.BookSrc) void = undefined;

fn tagMatch(tag: []const u8, list: []const []const u8) bool {
    for (list) |item| {
        if (sh.std.mem.eql(u8, tag, item)) return true;
    }
    return false;
}

fn shXhtmlIsBlock(tag: []const u8) bool {
    const blocks = [_][]const u8{
        "p",          "br",      "div",    "h1",     "h2",     "h3",         "h4",  "h5",
        "h6",         "li",      "ul",     "ol",     "tr",     "hr",         "pre", "section",
        "blockquote", "article", "header", "footer", "figure", "figcaption",
    };
    return tagMatch(tag, &blocks);
}

fn shXhtmlIsSuppress(tag: []const u8) bool {
    const skips = [_][]const u8{ "head", "title", "style", "script" };
    return tagMatch(tag, &skips);
}

fn shEmitCp(out: [*]u8, cap: usize, pos: *usize, cp: u32) void {
    if (cp < k_u8_1max and pos.* < cap) {
        out[pos.*] = @intCast(cp);
        pos.* += 1;
    } else if (cp < k_u8_2max and pos.* + 1 < cap) {
        out[pos.*] = @intCast(k_u8_2lead | (cp >> k_u8_sh6));
        out[pos.* + 1] = @intCast(k_u8_cont | (cp & k_u8_data));
        pos.* += 2;
    } else if (pos.* + 2 < cap) {
        out[pos.*] = @intCast(k_u8_3lead | (cp >> k_u8_sh12));
        out[pos.* + 1] = @intCast(k_u8_cont | ((cp >> k_u8_sh6) & k_u8_data));
        out[pos.* + 2] = @intCast(k_u8_cont | (cp & k_u8_data));
        pos.* += 3;
    }
}

fn shDigit(c: u8, base: u32) ?u32 {
    if (c >= '0' and c <= '9') return c - '0';
    if (base == k_ent_hex and c >= 'a' and c <= 'f') return (c - 'a') + k_ent_a10;
    if (base == k_ent_hex and c >= 'A' and c <= 'F') return (c - 'A') + k_ent_a10;
    return null;
}

fn shParseNumeric(s: []const u8, consumed: *usize, cp: *u32) bool {
    if (s.len < 4 or s[1] != '#') return false;
    const hex = (s[2] == 'x') or (s[2] == 'X');
    const base = if (hex) k_ent_hex else k_ent_dec;
    var j: usize = if (hex) 3 else 2;
    var v: u32 = 0;
    var dig: usize = 0;
    while (j < s.len and s[j] != ';') : (j += 1) {
        const d = shDigit(s[j], base) orelse return false;
        v = (v * base) + d;
        dig += 1;
    }
    if (dig == 0 or j >= s.len or s[j] != ';') return false;
    cp.* = v;
    consumed.* = j + 1;
    return true;
}

fn shDecodeEntity(s: []const u8, consumed: *usize, cp: *u32) bool {
    const named = [_]struct { name: []const u8, cp: u32 }{
        .{ .name = "&amp;", .cp = '&' },
        .{ .name = "&lt;", .cp = '<' },
        .{ .name = "&gt;", .cp = '>' },
        .{ .name = "&quot;", .cp = '"' },
        .{ .name = "&apos;", .cp = '\'' },
    };
    for (named) |e| {
        if (s.len >= e.name.len and sh.std.mem.eql(u8, s[0..e.name.len], e.name)) {
            cp.* = e.cp;
            consumed.* = e.name.len;
            return true;
        }
    }
    return shParseNumeric(s, consumed, cp);
}

const ShStrip = struct {
    pos: usize = 0,
    at_break: bool = true,
    suppress: i32 = 0,
};

fn shStripBreak(out: [*]u8, st: *ShStrip) void {
    while (st.pos > 0 and out[st.pos - 1] == ' ') {
        st.pos -= 1;
    }
    st.at_break = true;
    if (st.pos > 0 and out[st.pos - 1] != '\n') {
        out[st.pos] = '\n';
        st.pos += 1;
    }
}

fn shStripText(out: [*]u8, cap: usize, st: *ShStrip, cp: u32) void {
    const ws = (cp == ' ') or (cp == '\t') or (cp == '\n') or (cp == '\r');
    if (ws) {
        if (!st.at_break and st.pos < cap) {
            out[st.pos] = ' ';
            st.pos += 1;
            st.at_break = true;
        }
        return;
    }
    shEmitCp(out, cap, &st.pos, cp);
    st.at_break = false;
}

fn shStripTag(x: []const u8, start_i: usize, out: [*]u8, st: *ShStrip) usize {
    var i = start_i;
    var j = i + 1;
    const close = (j < x.len) and (x[j] == '/');
    if (close) j += 1;
    const ts = j;
    while (j < x.len and ((x[j] >= 'a' and x[j] <= 'z') or (x[j] >= 'A' and x[j] <= 'Z') or (x[j] >= '0' and x[j] <= '9'))) {
        j += 1;
    }
    const tn = x[ts..j];
    if (shXhtmlIsSuppress(tn)) {
        st.suppress += if (close) -1 else 1;
        if (st.suppress < 0) st.suppress = 0;
    } else if (st.suppress == 0 and shXhtmlIsBlock(tn)) {
        shStripBreak(out, st);
    }
    while (i < x.len and x[i] != '>') : (i += 1) {}
    return if (i < x.len) i + 1 else x.len;
}

fn shStripXhtml(x: []const u8, out: [*]u8, cap: usize) usize {
    var st: ShStrip = .{};
    var i: usize = 0;
    var itr: u32 = 0;
    while (i < x.len and st.pos < cap and itr < k_sh_xhtml_cap) {
        itr += 1;
        if (x[i] == '<') {
            i = shStripTag(x, i, out, &st);
            continue;
        }
        if (st.suppress > 0) {
            i += 1;
            continue;
        }
        if (x[i] == '&') {
            var cp: u32 = 0;
            var adv: usize = 0;
            if (shDecodeEntity(x[i..], &adv, &cp)) {
                shStripText(out, cap, &st, cp);
                i += adv;
                continue;
            }
        }
        shStripText(out, cap, &st, x[i]);
        i += 1;
    }
    return st.pos;
}

fn shLuma565(px: u16) u8 {
    const p: u32 = px;
    const r = ((p >> k_sh_r5_sh) & k_sh_r5_mask) << k_sh_5to8;
    const g = ((p >> k_sh_g6_sh) & k_sh_g6_mask) << k_sh_6to8;
    const b = (p & k_sh_r5_mask) << k_sh_5to8;
    return @intCast(((r * k_sh_luma_r) + (g * k_sh_luma_g) + (b * k_sh_luma_b)) >> k_sh_luma_sh);
}

fn shEpubThumb(idx: u16) bool {
    var got: usize = 0;
    if (epub_get_cover_image(&s_epub, &s_cover, s_cover.len, &got) != sh.k_ra8_ok or got == 0) {
        return false;
    }
    _ = sh.fw_gfx_init(&s_thumb_rgb, @intCast(sh.k_sh_thumb_w), @intCast(sh.k_sh_thumb_h), sh.k_ra8_gfx_format_rgb565);
    _ = sh.fw_gfx_clear(k_sh_col_white);
    var arena: sh.Ra8ImgArena = .{ .base = &s_arena, .cap = s_arena.len };
    var w: i32 = 0;
    var h: i32 = 0;
    const err = sh.ra8_img_decode_blit(&arena, &s_cover, got, 0, 0, @intCast(sh.k_sh_thumb_w), @intCast(sh.k_sh_thumb_h), &w, &h);
    if (err == sh.k_ra8_ok) {
        var y: i32 = 0;
        while (y < h) : (y += 1) {
            var x: i32 = 0;
            while (x < w) : (x += 1) {
                const dst_idx: usize = @intCast(y * w + x);
                const src_idx: usize = @intCast(y * @as(i32, @intCast(sh.k_sh_thumb_w)) + x);
                sh.g_sh.thumb[idx][dst_idx] = shLuma565(s_thumb_rgb[src_idx]);
            }
        }
        sh.g_sh.thumb_w[idx] = @intCast(w);
        sh.g_sh.thumb_h[idx] = @intCast(h);
    }
    _ = sh.fw_gfx_init(sh.shFbPixels(), @intCast(sh.k_sh_fb_w), @intCast(sh.k_sh_fb_h), sh.k_ra8_gfx_format_rgb565);
    return err == sh.k_ra8_ok;
}

pub fn shBookDecodeThumb(idx: u16) bool {
    sh.g_sh.thumb_w[idx] = 0;
    sh.g_sh.thumb_h[idx] = 0;
    if (sh.g_sh.open_fmt == .epub) return shEpubThumb(idx);
    if (sh.g_sh.book_src.vm != null) decodeCoverHook(idx, &sh.g_sh.book_src);
    return sh.g_sh.thumb_w[idx] > 0;
}

pub fn shBookCoverFullscreen(x: i32, y: i32, w: i32, h: i32) void {
    if (sh.g_sh.open_fmt == .epub) {
        var got: usize = 0;
        if (epub_get_cover_image(&s_epub, &s_cover, s_cover.len, &got) == sh.k_ra8_ok and got > 0) {
            var arena: sh.Ra8ImgArena = .{ .base = &s_arena, .cap = s_arena.len };
            var dw: i32 = 0;
            var dh: i32 = 0;
            _ = sh.ra8_img_decode_blit(&arena, &s_cover, got, x, y, w, h, &dw, &dh);
        }
        return;
    }
    if (sh.g_sh.book_src.vm == null) return;
    const cover = sh.g_sh.book_src.hdr.cover_image_index;
    if (cover != sh.k_book_nil) {
        _ = img.shImageBlitCover(&sh.g_sh.book_src, cover, x, y, w, h, null, null);
    }
}

fn shSrcString(src: *const sh.BookSrc, off: u32, out: []u8) void {
    if (out.len == 0) return;
    out[0] = 0;
    if (out.len < 2) return;
    const pool_end = @as(u64, src.hdr.string_off) + src.hdr.string_size;
    const abs = @as(u64, src.hdr.string_off) + off;
    if (abs >= pool_end) return;
    var n = pool_end - abs;
    if (n > out.len - 1) n = out.len - 1;
    if (book_src_read(src, @intCast(abs), out.ptr, @intCast(n)) != sh.k_ra8_ok) {
        out[0] = 0;
        return;
    }
    out[@intCast(n)] = 0;
}

fn shBookCaptureMeta(idx: u16) void {
    const e = &sh.g_sh.entry[idx];
    if (sh.g_sh.open_fmt == .epub) {
        var m: sh.EpubMetadata = .{};
        if (epub_get_metadata(&s_epub, &m) == sh.k_ra8_ok) {
            sh.cStrCopy(&e.title, m.title);
            sh.cStrCopy(&e.author, m.author);
        }
    } else if (sh.g_sh.book_src.vm != null) {
        shSrcString(&sh.g_sh.book_src, sh.g_sh.book_src.hdr.title_off, &e.title);
        shSrcString(&sh.g_sh.book_src, sh.g_sh.book_src.hdr.author_off, &e.author);
    }
    _ = shBookDecodeThumb(idx);
}

fn shBookOpenRabook(e: *const sh.ShEntry) bool {
    if (e.from_sd) {
        var len: u32 = 0;
        if (!sd.shSdBookOpen(@ptrCast(&e.sd_name), &len)) return false;
        return paged.shPagedOpen(sd.shSdBookRead, null, len);
    }
    return paged.shPagedOpenMram(e.blob, e.blob_len);
}

pub fn shBookOpen(idx: u16) bool {
    if (idx >= sh.g_sh.book_count) return false;
    if (s_epub_open) {
        sd.shSdCloseEpub(&s_epub);
        s_epub_open = false;
    }
    paged.shPagedClose();
    comicCloseHook();
    const e = &sh.g_sh.entry[idx];

    if (e.fmt == .cbz or e.fmt == .cbr or e.fmt == .cbt) {
        if (!comicOpenHook(idx)) return false;
        sh.g_sh.open_fmt = e.fmt;
        sh.g_sh.chapter_count = 0;
        return true;
    }
    if (e.fmt == .epub) {
        if (!sd.shSdOpenEpub(@ptrCast(&e.sd_name), &s_epub)) return false;
        var n: u16 = 0;
        if (epub_get_chapter_count(&s_epub, &n) != sh.k_ra8_ok) {
            sd.shSdCloseEpub(&s_epub);
            return false;
        }
        s_epub_open = true;
        sh.g_sh.open_fmt = .epub;
        sh.g_sh.chapter_count = n;
    } else {
        if (!shBookOpenRabook(e)) {
            paged.shPagedClose();
            return false;
        }
        sh.g_sh.open_fmt = .rabook;
        sh.g_sh.chapter_count = sh.g_sh.book_src.hdr.chapter_count;
    }
    if (e.from_sd and sh.g_sh.thumb_w[idx] == 0) {
        shBookCaptureMeta(idx);
    }
    return true;
}

pub fn shBookChapterText(chapter: u32, out: [*]u8, cap: usize, out_len: *usize) u32 {
    if (sh.g_sh.open_fmt == .epub) {
        var got: usize = 0;
        const err = epub_load_chapter(&s_epub, @intCast(chapter), &s_xhtml, s_xhtml.len, &got);
        if (err != sh.k_ra8_ok) return err;
        out_len.* = shStripXhtml(s_xhtml[0..got], out, cap);
        return sh.k_ra8_ok;
    }
    return book_chapter_text_src(&sh.g_sh.book_src, chapter, out, cap, out_len);
}

fn shEpubLabel(chapter: u32, out: []u8) bool {
    var tc: u16 = 0;
    if (epub_get_toc_count(&s_epub, &tc) != sh.k_ra8_ok) return false;
    var i: u16 = 0;
    while (i < tc) : (i += 1) {
        var mapped: u16 = 0xFFFF;
        if (epub_toc_entry_to_chapter(&s_epub, i, &mapped) == sh.k_ra8_ok and @as(u32, mapped) == chapter) {
            var entry: sh.EpubTocEntry = .{};
            if (epub_get_toc_entry(&s_epub, i, &entry) == sh.k_ra8_ok and entry.title[0] != 0) {
                sh.cStrCopy(out, @ptrCast(&entry.title));
                return true;
            }
        }
    }
    return false;
}

fn shRabookLabel(chapter: u32, out: []u8) bool {
    const src = &sh.g_sh.book_src;
    if (src.vm == null or chapter >= src.hdr.chapter_count) return false;
    var ch: sh.BookChapter = .{};
    const off = @as(u64, src.hdr.chapter_off) + (@as(u64, chapter) * @sizeOf(sh.BookChapter));
    if (book_src_read(src, @intCast(off), &ch, @sizeOf(sh.BookChapter)) != sh.k_ra8_ok) return false;
    shSrcString(src, ch.title_off, out);
    return out[0] != 0;
}

pub fn shBookChapterLabel(chapter: u32, out: []u8) void {
    if (sh.g_sh.open_fmt == .rabook) {
        if (shRabookLabel(chapter, out)) return;
    } else if (shEpubLabel(chapter, out)) {
        return;
    }
    var p: usize = 0;
    out[p] = 'C';
    out[p + 1] = 'h';
    out[p + 2] = '.';
    out[p + 3] = ' ';
    p = util.shFmtUint(out, 4, chapter + 1);
    out[p] = 0;
}
