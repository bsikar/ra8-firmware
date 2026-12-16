//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Facade for the comic-archive reader: magic detect, page index, dispatch.
//! Ported from src/comic.c behind inc/comic.h and src/comic_internal.h.

const std = @import("std");
const t = @import("comic_types");
const cbz = @import("comic_cbz.zig");
const cbr = @import("comic_cbr.zig");
const cbt = @import("comic_cbt.zig");
const fw_rar = @import("fw_rar.zig");

const s_tag_comic: [:0]const u8 = "comic";

const k_zip_b0: u8 = 0x50;
const k_zip_b1: u8 = 0x4B;
const k_zip_lfh_b2: u8 = 0x03;
const k_zip_lfh_b3: u8 = 0x04;
const k_zip_eocd_b2: u8 = 0x05;
const k_zip_eocd_b3: u8 = 0x06;
const k_comic_sig_min: usize = 4;

fn internalLower(c: u8) u8 {
    const up: u8 = if ((c -% 'A') < 26) 1 else 0;
    return c | (up << 5);
}

fn internalEndsWithCi(name: [*]const u8, len: u16, ext: []const u8) bool {
    if (@as(usize, len) < ext.len) return false;
    const start: usize = @as(usize, len) - ext.len;
    for (ext, 0..) |eb, i| {
        if (internalLower(name[start + i]) != internalLower(eb)) return false;
    }
    return true;
}

fn internalIsImageExt(name: [*]const u8, len: u16) bool {
    const k_exts = [_][]const u8{ ".jpg", ".jpeg", ".png", ".gif", ".bmp" };
    for (k_exts) |ext| {
        if (internalEndsWithCi(name, len, ext)) return true;
    }
    return false;
}

pub fn priv_comic_is_page_name(name: ?[*]const u8, len: u16) callconv(.c) bool {
    const n = name orelse return false;
    if (len == 0) return false;
    var base: usize = 0;
    var i: usize = 0;
    while (i < @as(usize, len)) : (i += 1) {
        if (n[i] == '/' or n[i] == '\\') {
            base = i + 1;
        }
    }
    if (base < @as(usize, len) and n[base] == '.') {
        return false;
    }
    return internalIsImageExt(n, len);
}

pub fn priv_comic_page_add(
    c: ?*t.Comic,
    name: ?[*]const u8,
    name_len: u16,
    raw_size: u64,
    extractable: u8,
    method: u8,
    zip_index: u32,
    data_off: u64,
    pack_size: u64,
) callconv(.c) t.ra8_err_t {
    const comic = c orelse {
        t.logError(s_tag_comic, "add: null c");
        return t.k_ra8_err_null_ptr;
    };
    const nm = name orelse {
        t.logError(s_tag_comic, "add: null name");
        return t.k_ra8_err_null_ptr;
    };
    if (comic.page_count >= comic.page_cap) return t.k_ra8_err_invalid_size;
    if ((@as(u64, comic.names_len) + @as(u64, name_len)) > @as(u64, comic.names_cap)) {
        return t.k_ra8_err_invalid_size;
    }
    const pages = comic.pages orelse {
        t.logError(s_tag_comic, "add: null pages");
        return t.k_ra8_err_null_ptr;
    };
    const names = comic.names orelse {
        t.logError(s_tag_comic, "add: null names");
        return t.k_ra8_err_null_ptr;
    };
    const p = &pages[comic.page_count];
    p.* = .{
        .name_off = comic.names_len,
        .name_len = name_len,
        .extractable = extractable,
        .rar_method = method,
        .zip_index = zip_index,
        .data_off = data_off,
        .pack_size = pack_size,
        .raw_size = raw_size,
    };
    if (name_len > 0) {
        const dst = names[comic.names_len..][0..name_len];
        @memcpy(dst, nm[0..name_len]);
    }
    comic.names_len += @as(u32, name_len);
    comic.page_count += 1;
    return t.k_ra8_ok;
}

fn internalNameCmp(a: [*]const u8, alen: u16, b: [*]const u8, blen: u16) i32 {
    const m: usize = @min(alen, blen);
    var i: usize = 0;
    while (i < m) : (i += 1) {
        if (a[i] != b[i]) {
            return if (a[i] < b[i]) -1 else 1;
        }
    }
    if (alen < blen) return -1;
    if (alen > blen) return 1;
    return 0;
}

fn internalSort(comic: *t.Comic) void {
    const pages = comic.pages orelse return;
    const names = comic.names orelse return;
    var i: u32 = 1;
    while (i < comic.page_count) : (i += 1) {
        const key = pages[i];
        const kn = names + key.name_off;
        var j: u32 = i;
        while (j > 0) {
            const prev = pages[j - 1];
            if (internalNameCmp(names + prev.name_off, prev.name_len, kn, key.name_len) <= 0) {
                break;
            }
            pages[j] = prev;
            j -= 1;
        }
        pages[j] = key;
    }
}

fn internalIsZip(sig: []const u8) bool {
    if (sig[0] != k_zip_b0 or sig[1] != k_zip_b1) return false;
    if (sig[2] == k_zip_lfh_b2) return sig[3] == k_zip_lfh_b3;
    if (sig[2] == k_zip_eocd_b2) return sig[3] == k_zip_eocd_b3;
    return false;
}

fn internalOpenDetect(comic: *t.Comic) t.ra8_err_t {
    var sig: [t.k_comic_magic_len]u8 = @splat(0);
    const read_fn = comic.read orelse return t.k_ra8_err_null_ptr;
    const got = read_fn(comic.ctx, 0, &sig, sig.len);
    if (got < k_comic_sig_min) return t.k_ra8_err_invalid_size;
    if (internalIsZip(&sig)) {
        comic.kind = t.k_comic_kind_cbz;
        comic.stream.read = comic.read;
        comic.stream.ctx = comic.ctx;
        comic.stream.size = comic.size;
        return cbz.priv_comic_cbz_open(comic);
    }
    if (fw_rar.fw_rar_open(&comic.rar, comic.read, comic.ctx, comic.size) == t.k_ra8_ok) {
        comic.kind = t.k_comic_kind_cbr;
        return cbr.priv_comic_cbr_open(comic);
    }
    if (t.unarch_tar_open(&comic.tar, comic.read, comic.ctx, comic.size, null) == t.k_ra8_ok) {
        comic.kind = t.k_comic_kind_cbt;
        return cbt.priv_comic_cbt_open(comic);
    }
    return t.k_ra8_err_not_supported;
}

pub fn comic_open(
    c: ?*t.Comic,
    read: ?t.ComicReadFn,
    ctx: ?*anyopaque,
    size: u64,
    pages: ?[*]t.ComicPage,
    page_cap: u32,
    names: ?[*]u8,
    names_cap: u32,
) callconv(.c) t.ra8_err_t {
    const comic = c orelse {
        t.logError(s_tag_comic, "open: null c");
        return t.k_ra8_err_null_ptr;
    };
    const rfn = read orelse {
        t.logError(s_tag_comic, "open: null read");
        return t.k_ra8_err_null_ptr;
    };
    const pgs = pages orelse {
        t.logError(s_tag_comic, "open: null pages");
        return t.k_ra8_err_null_ptr;
    };
    const nms = names orelse {
        t.logError(s_tag_comic, "open: null names");
        return t.k_ra8_err_null_ptr;
    };
    // Zero in place so we never materialise a 169 KiB Comic temporary on the stack.
    const raw: [*]u8 = @ptrCast(comic);
    @memset(raw[0..@sizeOf(t.Comic)], 0);

    if (size == 0 or page_cap == 0 or names_cap == 0) {
        return t.k_ra8_err_invalid_size;
    }
    comic.read = rfn;
    comic.ctx = ctx;
    comic.size = size;
    comic.pages = pgs;
    comic.page_cap = page_cap;
    comic.names = nms;
    comic.names_cap = names_cap;

    const err = internalOpenDetect(comic);
    if (err != t.k_ra8_ok) {
        _ = comic_close(comic);
        return err;
    }
    if (comic.page_count == 0) {
        _ = comic_close(comic);
        return t.k_ra8_err_not_found;
    }
    internalSort(comic);
    return t.k_ra8_ok;
}

pub fn comic_page_info(
    c: ?*const t.Comic,
    page: u32,
    name_buf: ?[*]u8,
    name_cap: u16,
    out_name_len: ?*u16,
    out_raw_size: ?*u64,
    out_extractable: ?*u8,
) callconv(.c) t.ra8_err_t {
    const comic = c orelse {
        t.logError(s_tag_comic, "info: null c");
        return t.k_ra8_err_null_ptr;
    };
    if (comic.kind == t.k_comic_kind_none) return t.k_ra8_err_invalid_state;
    if (page >= comic.page_count) return t.k_ra8_err_out_of_range;

    const pages = comic.pages orelse return t.k_ra8_err_invalid_state;
    const names = comic.names orelse return t.k_ra8_err_invalid_state;
    const p = &pages[page];
    if (name_buf) |nb| {
        const want: u16 = @min(p.name_len, name_cap);
        if (want > 0) {
            @memcpy(nb[0..want], names[p.name_off..][0..want]);
        }
        if (out_name_len) |onl| onl.* = want;
    } else if (out_name_len) |onl| {
        onl.* = p.name_len;
    }
    if (out_raw_size) |ors| ors.* = p.raw_size;
    if (out_extractable) |oex| oex.* = p.extractable;
    return t.k_ra8_ok;
}

pub fn comic_page_read(
    c: ?*t.Comic,
    page: u32,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) t.ra8_err_t {
    const comic = c orelse {
        t.logError(s_tag_comic, "read: null c");
        return t.k_ra8_err_null_ptr;
    };
    const out_buf = buf orelse {
        t.logError(s_tag_comic, "read: null buf");
        return t.k_ra8_err_null_ptr;
    };
    const out_got = got orelse {
        t.logError(s_tag_comic, "read: null got");
        return t.k_ra8_err_null_ptr;
    };
    out_got.* = 0;
    if (comic.kind == t.k_comic_kind_none) return t.k_ra8_err_invalid_state;
    if (page >= comic.page_count) return t.k_ra8_err_out_of_range;

    const pages = comic.pages orelse return t.k_ra8_err_invalid_state;
    const p = &pages[page];
    if (comic.kind == t.k_comic_kind_cbz) {
        return cbz.priv_comic_cbz_extract(comic, p, out_buf, cap, out_got);
    }
    if (comic.kind == t.k_comic_kind_cbt) {
        return cbt.priv_comic_cbt_extract(comic, p, out_buf, cap, out_got);
    }
    return cbr.priv_comic_cbr_extract(comic, p, out_buf, cap, out_got);
}

pub fn comic_close(c: ?*t.Comic) callconv(.c) t.ra8_err_t {
    const comic = c orelse {
        t.logError(s_tag_comic, "close: null c");
        return t.k_ra8_err_null_ptr;
    };
    if (comic.kind == t.k_comic_kind_cbz) {
        _ = cbz.priv_comic_cbz_close(comic);
    }
    comic.kind = t.k_comic_kind_none;
    comic.page_count = 0;
    comic.zip_active = 0;
    comic.tar.live = false;
    return t.k_ra8_ok;
}
