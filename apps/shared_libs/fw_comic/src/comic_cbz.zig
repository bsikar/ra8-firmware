//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CBZ backend: streaming miniz ZIP reader that indexes and extracts pages.
//! Ported from src/comic_cbz.c.

const std = @import("std");
const t = @import("comic_types");
const comic_core = @import("comic.zig");

const s_tag_cbz: [:0]const u8 = "comic_cbz";
const k_cbz_name_max: usize = 256;

fn internalZip(comic: *t.Comic) *t.MzZipArchive {
    return @ptrCast(&comic.zip_storage[0]);
}

fn internalStreamRead(
    opaque_ctx: ?*anyopaque,
    file_ofs: u64,
    buf: ?*anyopaque,
    n: usize,
) callconv(.c) usize {
    const sm: *const t.ComicStream = @ptrCast(@alignCast(opaque_ctx orelse return 0));
    const read_fn = sm.read orelse return 0;
    if (file_ofs >= sm.size) return 0;
    const avail = sm.size - file_ofs;
    const want: usize = if (@as(u64, n) > avail) @intCast(avail) else n;
    return read_fn(sm.ctx, file_ofs, buf, want);
}

fn internalSetAlloc(comic: *t.Comic, zip: *t.MzZipArchive) t.ra8_err_t {
    const err = t.epub_miniz_arena_init(
        &comic.miniz_arena,
        &comic.miniz_workspace.bytes[0],
        comic.miniz_workspace.bytes.len,
    );
    if (err != t.k_ra8_ok) return err;
    zip.m_pAlloc = t.epub_miniz_alloc;
    zip.m_pFree = t.epub_miniz_free;
    zip.m_pRealloc = t.epub_miniz_realloc;
    zip.m_pAlloc_opaque = &comic.miniz_arena;
    return t.k_ra8_ok;
}

fn internalAddEntry(comic: *t.Comic, zip: *t.MzZipArchive, i: c_uint) t.ra8_err_t {
    if (t.mz_zip_reader_is_file_a_directory(zip, i) != 0) {
        return t.k_ra8_ok;
    }
    var nb: [k_cbz_name_max]u8 = @splat(0);
    _ = t.mz_zip_reader_get_filename(zip, i, &nb, @intCast(nb.len));
    nb[nb.len - 1] = 0;
    var nl: usize = 0;
    while (nl < nb.len and nb[nl] != 0) : (nl += 1) {}
    if (!comic_core.priv_comic_is_page_name(&nb, @intCast(nl))) {
        return t.k_ra8_ok;
    }
    var st: t.MzZipArchiveFileStat = .{};
    if (t.mz_zip_reader_file_stat(zip, i, &st) == 0) {
        return t.k_ra8_ok;
    }
    const lim = t.ra8_decomp_limits_default();
    const derr = t.ra8_decomp_check_declared(&lim, st.m_comp_size, st.m_uncomp_size);
    if (derr != t.k_ra8_ok) return derr;

    return comic_core.priv_comic_page_add(
        comic,
        &nb,
        @intCast(nl),
        st.m_uncomp_size,
        1,
        t.k_ra8_rar_method_store,
        @intCast(i),
        0,
        0,
    );
}

pub fn priv_comic_cbz_open(c: ?*t.Comic) callconv(.c) t.ra8_err_t {
    const comic = c orelse {
        t.logError(s_tag_cbz, "cbz open: null c");
        return t.k_ra8_err_null_ptr;
    };
    const cap_err = t.ra8_decomp_zip_entry_preflight(
        @ptrCast(comic.stream.read),
        comic.stream.ctx,
        comic.size,
    );
    if (cap_err != t.k_ra8_ok) return cap_err;

    const zip = internalZip(comic);
    zip.* = .{};
    const aerr = internalSetAlloc(comic, zip);
    if (aerr != t.k_ra8_ok) return aerr;

    zip.m_pRead = internalStreamRead;
    zip.m_pIO_opaque = &comic.stream;
    if (t.mz_zip_reader_init(zip, comic.size, 0) == 0) {
        t.epub_miniz_arena_deinit(&comic.miniz_arena);
        return t.k_ra8_err_validation_failed;
    }
    comic.zip_active = 1;
    const num = t.mz_zip_reader_get_num_files(zip);
    const lim = t.ra8_decomp_limits_default();
    if (@as(u64, num) > @as(u64, lim.max_entries)) {
        _ = priv_comic_cbz_close(comic);
        return t.k_ra8_err_decomp_entries;
    }
    var i: c_uint = 0;
    while (i < num) : (i += 1) {
        const e = internalAddEntry(comic, zip, i);
        if (e != t.k_ra8_ok) {
            _ = priv_comic_cbz_close(comic);
            return e;
        }
    }
    return t.k_ra8_ok;
}

pub fn priv_comic_cbz_extract(
    c: ?*t.Comic,
    p: ?*const t.ComicPage,
    buf: ?[*]u8,
    cap: usize,
    got: ?*usize,
) callconv(.c) t.ra8_err_t {
    const comic = c orelse {
        t.logError(s_tag_cbz, "cbz extract: null c");
        return t.k_ra8_err_null_ptr;
    };
    const page = p orelse {
        t.logError(s_tag_cbz, "cbz extract: null p");
        return t.k_ra8_err_null_ptr;
    };
    const out_buf = buf orelse {
        t.logError(s_tag_cbz, "cbz extract: null buf");
        return t.k_ra8_err_null_ptr;
    };
    const out_got = got orelse {
        t.logError(s_tag_cbz, "cbz extract: null got");
        return t.k_ra8_err_null_ptr;
    };
    out_got.* = 0;
    if (comic.zip_active == 0) return t.k_ra8_err_invalid_state;
    if (@as(u64, cap) < page.raw_size) return t.k_ra8_err_no_mem;

    const zip = internalZip(comic);
    if (t.mz_zip_reader_extract_to_mem(zip, @intCast(page.zip_index), out_buf, cap, 0) == 0) {
        return t.k_ra8_err_validation_failed;
    }
    out_got.* = @intCast(page.raw_size);
    return t.k_ra8_ok;
}

pub fn priv_comic_cbz_close(c: ?*t.Comic) callconv(.c) t.ra8_err_t {
    const comic = c orelse {
        t.logError(s_tag_cbz, "cbz close: null c");
        return t.k_ra8_err_null_ptr;
    };
    if (comic.zip_active != 0) {
        _ = t.mz_zip_reader_end(internalZip(comic));
        comic.zip_active = 0;
    }
    t.epub_miniz_arena_deinit(&comic.miniz_arena);
    return t.k_ra8_ok;
}
