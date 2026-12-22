//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Full-book reader: chapter text extraction, word-wrap, pagination.
//! [Ring 6 / App] {World: NS}

const sh = @import("sh_types.zig");
const util = @import("sh_util.zig");
const book = @import("sh_book.zig");

const k_sh_u8_ascii: u32 = 0x80;
const k_sh_u8_lead2: u32 = 0xC0;
const k_sh_u8_lead3: u32 = 0xE0;
const k_sh_u8_lead4: u32 = 0xF0;
const k_sh_u8_mask2: u32 = 0xE0;
const k_sh_u8_mask3: u32 = 0xF0;
const k_sh_u8_mask4: u32 = 0xF8;
const k_sh_u8_data2: u32 = 0x1F;
const k_sh_u8_data3: u32 = 0x0F;
const k_sh_u8_cont: u32 = 0x3F;
const k_sh_u8_repl: u32 = 0xFFFD;
const k_sh_u8_sh6: u5 = 6;
const k_sh_u8_sh12: u5 = 12;
const k_sh_content_min: usize = 1200;

inline fn book_src_prefetch_chapter(src: *const sh.BookSrc, chapter: u32) u32 {
    const Abi = struct {
        extern fn book_src_prefetch_chapter(src: *const sh.BookSrc, chapter: u32) callconv(.c) u16;
    };
    return @intCast(Abi.book_src_prefetch_chapter(src, chapter));
}

const ShFold = struct { cp: u32, rep: []const u8 };
const k_sh_fold = [_]ShFold{
    .{ .cp = 0x2014, .rep = "--" }, .{ .cp = 0x2013, .rep = "-" },   .{ .cp = 0x2012, .rep = "-" },
    .{ .cp = 0x2010, .rep = "-" },  .{ .cp = 0x2011, .rep = "-" },   .{ .cp = 0x2018, .rep = "'" },
    .{ .cp = 0x2019, .rep = "'" },  .{ .cp = 0x201A, .rep = "'" },   .{ .cp = 0x2032, .rep = "'" },
    .{ .cp = 0x201C, .rep = "\"" }, .{ .cp = 0x201D, .rep = "\"" },  .{ .cp = 0x201E, .rep = "\"" },
    .{ .cp = 0x2033, .rep = "\"" }, .{ .cp = 0x2026, .rep = "..." }, .{ .cp = 0x00A0, .rep = " " },
    .{ .cp = 0x2007, .rep = " " },  .{ .cp = 0x2009, .rep = " " },   .{ .cp = 0x202F, .rep = " " },
    .{ .cp = 0x200A, .rep = " " },  .{ .cp = 0x2002, .rep = " " },   .{ .cp = 0x2003, .rep = " " },
};

fn shUtf8Decode(s: []const u8, cp: *u32) usize {
    const b = s[0];
    if (b < k_sh_u8_ascii) {
        cp.* = b;
        return 1;
    }
    if ((b & k_sh_u8_mask2) == k_sh_u8_lead2 and s.len >= 2) {
        cp.* = ((@as(u32, b) & k_sh_u8_data2) << k_sh_u8_sh6) | (@as(u32, s[1]) & k_sh_u8_cont);
        return 2;
    }
    if ((b & k_sh_u8_mask3) == k_sh_u8_lead3 and s.len >= 3) {
        cp.* = ((@as(u32, b) & k_sh_u8_data3) << k_sh_u8_sh12) |
            ((@as(u32, s[1]) & k_sh_u8_cont) << k_sh_u8_sh6) |
            (@as(u32, s[2]) & k_sh_u8_cont);
        return 3;
    }
    cp.* = k_sh_u8_repl;
    return if ((b & k_sh_u8_mask4) == k_sh_u8_lead4 and s.len >= 4) 4 else 1;
}

fn shFoldLookup(cp: u32) []const u8 {
    for (k_sh_fold) |entry| {
        if (entry.cp == cp) return entry.rep;
    }
    return "";
}

fn shAsciiFold() void {
    var r: usize = 0;
    var w: usize = 0;
    while (r < sh.g_sh.text_len) {
        var cp: u32 = 0;
        const adv = shUtf8Decode(sh.g_sh.text[r..sh.g_sh.text_len], &cp);
        r += adv;
        if (cp < k_sh_u8_ascii) {
            sh.g_sh.text[w] = @intCast(cp);
            w += 1;
            continue;
        }
        for (shFoldLookup(cp)) |c| {
            sh.g_sh.text[w] = c;
            w += 1;
        }
    }
    sh.g_sh.text_len = w;
}

fn shSkipWord(start: usize) usize {
    var i = start;
    while (i < sh.g_sh.text_len and sh.g_sh.text[i] != ' ' and sh.g_sh.text[i] != '\n') : (i += 1) {}
    return i;
}

fn shWrapLine(start: usize, chars: i32, ls: *usize, le: *usize) usize {
    var i = start;
    while (i < sh.g_sh.text_len and sh.g_sh.text[i] == ' ') : (i += 1) {}
    ls.* = i;
    le.* = i;
    var col: i32 = 0;
    while (i < sh.g_sh.text_len) {
        if (sh.g_sh.text[i] == '\n') {
            i += 1;
            break;
        }
        const ws = i;
        const we = shSkipWord(i);
        const need: i32 = (if (col > 0) col + 1 else 0) + @as(i32, @intCast(we - ws));
        if (col > 0 and need > chars) {
            i = ws;
            break;
        }
        i = if (we < sh.g_sh.text_len and sh.g_sh.text[we] == ' ') we + 1 else we;
        le.* = we;
        col = need;
    }
    return i;
}

fn shReaderWrap(chars: i32) void {
    sh.g_sh.line_count = 0;
    var i: usize = 0;
    while (i < sh.g_sh.text_len and sh.g_sh.line_count < sh.k_sh_max_lines) {
        var ls: usize = 0;
        var le: usize = 0;
        i = shWrapLine(i, chars, &ls, &le);
        if (ls >= sh.g_sh.text_len) break;
        sh.g_sh.lines[sh.g_sh.line_count].off = @intCast(ls);
        sh.g_sh.lines[sh.g_sh.line_count].len = @intCast(le - ls);
        sh.g_sh.line_count += 1;
    }
}

fn shLinesPerPage() u32 {
    return @intCast(@divTrunc(@as(i32, @intCast(sh.k_sh_fb_h - sh.k_sh_bar_h)), @as(i32, @intCast(sh.k_sh_line_h))));
}

pub fn shReaderLoadChapter(chapter: u32) void {
    sh.g_sh.chapter = chapter;
    sh.g_sh.page = 0;
    sh.g_sh.text_len = 0;
    var tl: usize = 0;
    if (book.shBookChapterText(chapter, &sh.g_sh.text, sh.g_sh.text.len, &tl) == sh.k_ra8_ok) {
        sh.g_sh.text_len = tl;
    }
    shAsciiFold();
    shReaderWrap(util.shCells(@as(i32, @intCast(sh.k_sh_fb_w)) - (2 * @as(i32, @intCast(sh.k_sh_pad)))));
    const lpp = shLinesPerPage();
    const pages = if (lpp == 0) 1 else (sh.g_sh.line_count + lpp - 1) / lpp;
    sh.g_sh.chap_pages = if (pages == 0) 1 else pages;
}

pub fn shReaderFirstContent() u32 {
    var c: u32 = 0;
    while (c < sh.g_sh.chapter_count) : (c += 1) {
        var tl: usize = 0;
        if (book.shBookChapterText(c, &sh.g_sh.text, sh.g_sh.text.len, &tl) == sh.k_ra8_ok and tl > k_sh_content_min) {
            return c;
        }
    }
    return 0;
}

pub fn shReaderRender() void {
    _ = sh.fw_gfx_clear(sh.k_sh_col_card);
    var right: [sh.k_sh_linebuf]u8 = @splat(0);
    var rp: usize = 0;
    right[0] = 'C';
    right[1] = 'h';
    right[2] = ' ';
    rp = util.shFmtUint(&right, 3, sh.g_sh.chapter + 1);
    right[rp] = '/';
    rp = util.shFmtUint(&right, rp + 1, sh.g_sh.chapter_count);
    right[rp] = ' ';
    right[rp + 1] = ' ';
    rp = util.shFmtUint(&right, rp + 2, sh.g_sh.page + 1);
    right[rp] = '/';
    rp = util.shFmtUint(&right, rp + 1, sh.g_sh.chap_pages);
    right[rp] = 0;
    util.shTitlebar("< Contents", @ptrCast(&right));

    const lpp = shLinesPerPage();
    const first = sh.g_sh.page * lpp;
    var line: [sh.k_sh_linebuf]u8 = @splat(0);
    var r: u32 = 0;
    while (r < lpp) : (r += 1) {
        const li = first + r;
        if (li >= sh.g_sh.line_count) break;
        var len: usize = sh.g_sh.lines[li].len;
        if (len >= line.len) len = line.len - 1;
        sh.cBytesCopy(&line, @as([*]const u8, &sh.g_sh.text) + sh.g_sh.lines[li].off, len);
        line[len] = 0;
        const y: i32 = @as(i32, @intCast(sh.k_sh_bar_h + sh.k_sh_card_pad)) + (@as(i32, @intCast(r)) * @as(i32, @intCast(sh.k_sh_line_h)));
        _ = sh.fw_gfx_text_out(@intCast(sh.k_sh_pad), y, @ptrCast(&line), &sh.fw_gfx_font_8x16, sh.k_sh_col_ink, sh.k_sh_col_card);
    }
}

pub fn shReaderTurn(dir: i32) bool {
    if (dir > 0) {
        if (sh.g_sh.page + 1 < sh.g_sh.chap_pages) {
            sh.g_sh.page += 1;
            return true;
        }
        if (sh.g_sh.chapter + 1 < sh.g_sh.chapter_count) {
            shReaderLoadChapter(sh.g_sh.chapter + 1);
            return true;
        }
        return false;
    }
    if (dir < 0) {
        if (sh.g_sh.page > 0) {
            sh.g_sh.page -= 1;
            return true;
        }
        if (sh.g_sh.chapter > 0) {
            shReaderLoadChapter(sh.g_sh.chapter - 1);
            sh.g_sh.page = if (sh.g_sh.chap_pages > 0) sh.g_sh.chap_pages - 1 else 0;
            return true;
        }
        return false;
    }
    return false;
}

pub fn shReaderPrefetchAdjacent() void {
    if (sh.g_sh.open_fmt != .rabook or sh.g_sh.book_src.vm == null) return;
    const ch = sh.g_sh.chapter;
    if (ch + 1 < sh.g_sh.chapter_count) _ = book_src_prefetch_chapter(&sh.g_sh.book_src, ch + 1);
    if (ch > 0) _ = book_src_prefetch_chapter(&sh.g_sh.book_src, ch - 1);
}
