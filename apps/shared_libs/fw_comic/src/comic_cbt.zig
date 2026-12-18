//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CBT backend: walk a tar archive (unarch_tar) and index/extract its pages.
//! Ported from src/comic_cbt.c.

const std = @import("std");
const t = @import("comic_types");
const comic_core = @import("comic.zig");

const s_tag_cbt: [:0]const u8 = "comic_cbt";
const k_cbt_name_max: usize = 256;
const k_cbt_max_members: u32 = 100000;

fn internalAddMember(
    comic: *t.Comic,
    ent: *const t.UnarchTarEntry,
    name: [*]const u8,
    nlen: u16,
) t.ra8_err_t {
    if (ent.is_file == 0) return t.k_ra8_ok;
    if (!comic_core.priv_comic_is_page_name(name, nlen)) return t.k_ra8_ok;
    return comic_core.priv_comic_page_add(
        comic,
        name,
        nlen,
        ent.size,
        1,
        t.k_ra8_rar_method_store,
        0,
        ent.data_off,
        ent.size,
    );
}

pub fn priv_comic_cbt_open(c: ?*t.Comic) callconv(.c) t.ra8_err_t {
    const comic = c orelse {
        t.logError(s_tag_cbt, "cbt open: null c");
        return t.k_ra8_err_null_ptr;
    };
    if (!comic.tar.live) return t.k_ra8_err_invalid_state;

    var off: u64 = 0;
    var n: u32 = 0;
    while (n < k_cbt_max_members) : (n += 1) {
        var nb: [k_cbt_name_max]u8 = @splat(0);
        var ent: t.UnarchTarEntry = .{};
        const nerr = t.unarch_tar_next(&comic.tar, off, &nb, @intCast(nb.len), &ent);
        if (nerr == t.k_ra8_err_not_found) return t.k_ra8_ok;
        if (nerr != t.k_ra8_ok) return nerr;
        const ae = internalAddMember(comic, &ent, &nb, ent.name_len);
        if (ae != t.k_ra8_ok) return ae;
        off = ent.next_off;
    }
    return t.k_ra8_err_validation_failed;
}

pub fn priv_comic_cbt_extract(
    c: ?*t.Comic,
    p: ?*const t.ComicPage,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) t.ra8_err_t {
    const comic = c orelse {
        t.logError(s_tag_cbt, "cbt extract: null c");
        return t.k_ra8_err_null_ptr;
    };
    const page = p orelse {
        t.logError(s_tag_cbt, "cbt extract: null p");
        return t.k_ra8_err_null_ptr;
    };
    const out_buf = buf orelse {
        t.logError(s_tag_cbt, "cbt extract: null buf");
        return t.k_ra8_err_null_ptr;
    };
    const out_got = got orelse {
        t.logError(s_tag_cbt, "cbt extract: null got");
        return t.k_ra8_err_null_ptr;
    };
    out_got.* = 0;
    if (!comic.tar.live) return t.k_ra8_err_invalid_state;

    const ent: t.UnarchTarEntry = .{
        .is_file = 1,
        .data_off = page.data_off,
        .size = page.raw_size,
    };
    return t.unarch_tar_read(&comic.tar, &ent, out_buf, cap, out_got);
}
