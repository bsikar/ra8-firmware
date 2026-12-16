//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CBR backend: walk a RAR archive (fw_rar) and index/extract its page images.
//! Ported from src/comic_cbr.c.

const std = @import("std");
const t = @import("comic_types");
const comic_core = @import("comic.zig");
const fw_rar = @import("fw_rar.zig");

const s_tag_cbr: [:0]const u8 = "comic_cbr";
const k_cbr_name_max: usize = 256;
const k_cbr_max_blocks: u32 = 100000;

fn internalAddMember(
    comic: *t.Comic,
    ent: *const t.Ra8RarEntry,
    name: [*]const u8,
    nlen: u16,
) t.ra8_err_t {
    if (ent.is_file == 0 or ent.is_dir != 0) return t.k_ra8_ok;
    if (!comic_core.priv_comic_is_page_name(name, nlen)) return t.k_ra8_ok;

    const lim = t.ra8_decomp_limits_default();
    const derr = t.ra8_decomp_check_declared(&lim, ent.pack_size, ent.unp_size);
    if (derr != t.k_ra8_ok) return derr;

    const is_store = ent.method == t.k_ra8_rar_method_store;
    const is_rar5 = comic.rar.version == t.k_ra8_rar_ver_5;
    const extractable: u8 = if (is_store or is_rar5) 1 else 0;
    return comic_core.priv_comic_page_add(
        comic,
        name,
        nlen,
        ent.unp_size,
        extractable,
        ent.method,
        0,
        ent.data_off,
        ent.pack_size,
    );
}

pub fn priv_comic_cbr_open(c: ?*t.Comic) callconv(.c) t.ra8_err_t {
    const comic = c orelse {
        t.logError(s_tag_cbr, "cbr open: null c");
        return t.k_ra8_err_null_ptr;
    };
    if (comic.rar.version == t.k_ra8_rar_ver_none) return t.k_ra8_err_invalid_state;

    var budget: t.Ra8DecompBudget = .{
        .limits = t.ra8_decomp_limits_default(),
    };
    var off: u64 = comic.rar.first_off;
    var n: u32 = 0;
    while (n < k_cbr_max_blocks) : (n += 1) {
        if (off >= comic.rar.size) break;
        const ce = t.ra8_decomp_budget_charge_entry(&budget);
        if (ce != t.k_ra8_ok) return ce;

        var nb: [k_cbr_name_max]u8 = @splat(0);
        var ent: t.Ra8RarEntry = .{};
        if (fw_rar.fw_rar_next(&comic.rar, off, &nb, @intCast(nb.len), &ent) != t.k_ra8_ok) {
            off = comic.rar.size;
            continue;
        }
        const ae = internalAddMember(comic, &ent, &nb, ent.name_len);
        if (ae != t.k_ra8_ok) return ae;
        off = ent.next_off;
    }
    return t.k_ra8_ok;
}

pub fn priv_comic_cbr_extract(
    c: ?*t.Comic,
    p: ?*const t.ComicPage,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) t.ra8_err_t {
    const comic = c orelse {
        t.logError(s_tag_cbr, "cbr extract: null c");
        return t.k_ra8_err_null_ptr;
    };
    const page = p orelse {
        t.logError(s_tag_cbr, "cbr extract: null p");
        return t.k_ra8_err_null_ptr;
    };
    const out_buf = buf orelse {
        t.logError(s_tag_cbr, "cbr extract: null buf");
        return t.k_ra8_err_null_ptr;
    };
    const out_got = got orelse {
        t.logError(s_tag_cbr, "cbr extract: null got");
        return t.k_ra8_err_null_ptr;
    };
    out_got.* = 0;
    if (comic.rar.version == t.k_ra8_rar_ver_none) return t.k_ra8_err_invalid_state;
    if (page.extractable == 0) return t.k_ra8_err_not_supported;

    var ent: t.Ra8RarEntry = .{
        .is_file = 1,
        .is_dir = 0,
        .method = page.rar_method,
        .data_off = page.data_off,
        .pack_size = page.pack_size,
        .unp_size = page.raw_size,
    };
    return fw_rar.fw_rar_extract(&comic.rar, &ent, out_buf, cap, &comic.rar5_state, out_got);
}
