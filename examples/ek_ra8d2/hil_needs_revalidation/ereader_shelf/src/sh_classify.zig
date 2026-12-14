//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Book-format classification by file extension (long-name aware).

const std = @import("std");

pub const sh_book_fmt_t = u8;
pub const k_sh_fmt_rabook: sh_book_fmt_t = 0;
pub const k_sh_fmt_epub: sh_book_fmt_t = 1;
pub const k_sh_fmt_cbz: sh_book_fmt_t = 2;
pub const k_sh_fmt_cbr: sh_book_fmt_t = 3;
pub const k_sh_fmt_cbt: sh_book_fmt_t = 4;

pub fn sh_fmt_is_comic(fmt: sh_book_fmt_t) bool {
    return fmt == k_sh_fmt_cbz or fmt == k_sh_fmt_cbr or fmt == k_sh_fmt_cbt;
}

pub fn sh_ascii_lower(ch: u8) u8 {
    return if (ch >= 'A' and ch <= 'Z') ch + ('a' - 'A') else ch;
}

pub fn sh_ext_match(name: []const u8, ext: []const u8) bool {
    if (name.len <= ext.len) return false;
    const tail = name[name.len - ext.len ..];
    for (tail, ext) |a, b| {
        if (sh_ascii_lower(a) != sh_ascii_lower(b)) return false;
    }
    return true;
}

pub fn sh_book_classify(name_opt: ?[*:0]const u8, out_fmt_opt: ?*sh_book_fmt_t) bool {
    const name_z = name_opt orelse return false;
    const out_fmt = out_fmt_opt orelse return false;
    const name = std.mem.span(name_z);
    if (sh_ext_match(name, ".rabook") or sh_ext_match(name, ".rbk")) {
        out_fmt.* = k_sh_fmt_rabook;
        return true;
    }
    if (sh_ext_match(name, ".epub") or sh_ext_match(name, ".epb")) {
        out_fmt.* = k_sh_fmt_epub;
        return true;
    }
    if (sh_ext_match(name, ".cbz")) {
        out_fmt.* = k_sh_fmt_cbz;
        return true;
    }
    if (sh_ext_match(name, ".cbr")) {
        out_fmt.* = k_sh_fmt_cbr;
        return true;
    }
    if (sh_ext_match(name, ".cbt")) {
        out_fmt.* = k_sh_fmt_cbt;
        return true;
    }
    return false;
}
