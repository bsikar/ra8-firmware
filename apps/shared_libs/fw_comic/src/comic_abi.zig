//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for `comic` core and RAR backends (`inc/comic.h`, `inc/fw_rar.h`, `inc/fw_rar5.h`).

const t = @import("comic_types");
const core = @import("comic.zig");
const rar = @import("fw_rar.zig");
const rar5 = @import("fw_rar5.zig");

pub export fn comic_open(
    c: ?*t.Comic,
    read: ?t.ComicReadFn,
    ctx: ?*anyopaque,
    size: u64,
    pages: ?[*]t.ComicPage,
    page_cap: u32,
    names: ?[*]u8,
    names_cap: u32,
) callconv(.c) t.ra8_err_t {
    return core.comic_open(c, read, ctx, size, pages, page_cap, names, names_cap);
}

pub export fn comic_page_info(
    c: ?*const t.Comic,
    page: u32,
    name_buf: ?[*]u8,
    name_cap: u16,
    out_name_len: ?*u16,
    out_raw_size: ?*u64,
    out_extractable: ?*u8,
) callconv(.c) t.ra8_err_t {
    return core.comic_page_info(c, page, name_buf, name_cap, out_name_len, out_raw_size, out_extractable);
}

pub export fn comic_page_read(
    c: ?*t.Comic,
    page: u32,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) t.ra8_err_t {
    return core.comic_page_read(c, page, buf, cap, got);
}

pub export fn comic_close(c: ?*t.Comic) callconv(.c) t.ra8_err_t {
    return core.comic_close(c);
}

pub export fn fw_rar_open(
    r: ?*t.Ra8Rar,
    read: ?t.Ra8RarReadFn,
    ctx: ?*anyopaque,
    size: u64,
) callconv(.c) t.ra8_err_t {
    return rar.fw_rar_open(r, read, ctx, size);
}

pub export fn fw_rar_next(
    r: ?*const t.Ra8Rar,
    off: u64,
    name_buf: ?[*]u8,
    name_cap: u16,
    out: ?*t.Ra8RarEntry,
) callconv(.c) t.ra8_err_t {
    return rar.fw_rar_next(r, off, name_buf, name_cap, out);
}

pub export fn fw_rar_extract_stored(
    r: ?*const t.Ra8Rar,
    ent: ?*const t.Ra8RarEntry,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) t.ra8_err_t {
    return rar.fw_rar_extract_stored(r, ent, buf, cap, got);
}

pub export fn fw_rar_extract(
    r: ?*const t.Ra8Rar,
    ent: ?*const t.Ra8RarEntry,
    buf: ?[*]u8,
    cap: usize,
    st: ?*t.Ra8Rar5State,
    got: ?*usize,
) callconv(.c) t.ra8_err_t {
    return rar.fw_rar_extract(r, ent, buf, cap, st, got);
}

pub export fn fw_rar5_decompress(
    r: ?*const t.Ra8Rar,
    data_off: u64,
    pack_size: u64,
    out: ?[*]u8,
    out_cap: usize,
    unp_size: u64,
    st: ?*t.Ra8Rar5State,
    got: ?*usize,
) callconv(.c) t.ra8_err_t {
    return rar5.fw_rar5_decompress(r, data_off, pack_size, out, out_cap, unp_size, st, got);
}
