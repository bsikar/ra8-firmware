//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wrapped comic open: gzip / XZ unwrap in front of container detect.
//! Pure-Zig implementation.

const std = @import("std");
const t = @import("comic_types");
const comic_core = @import("comic.zig");

const s_tag_wrap: [:0]const u8 = "comic_wrap";

const k_wrap_hdr_bytes: usize =
    (@sizeOf(t.UnarchMem) + t.k_comic_wrap_align - 1) & ~(t.k_comic_wrap_align - 1);

fn internalUnwrap(
    read: t.ComicReadFn,
    ctx: ?*anyopaque,
    size: u64,
    is_gzip: bool,
    payload: [*]u8,
    payload_cap: usize,
    xz_scratch: ?*anyopaque,
    xz_scratch_len: u32,
    out_len: *usize,
) t.ra8_err_t {
    if (is_gzip) {
        return t.unarch_gzip_unwrap(
            @ptrCast(read),
            ctx,
            size,
            payload,
            payload_cap,
            null,
            out_len,
        );
    }
    return t.unarch_xz_unwrap(
        @ptrCast(read),
        ctx,
        size,
        payload,
        payload_cap,
        xz_scratch,
        xz_scratch_len,
        null,
        out_len,
    );
}

fn internalArenaValid(arena: [*]u8, arena_cap: usize) bool {
    return (@intFromPtr(arena) % t.k_comic_wrap_align) == 0 and (arena_cap > k_wrap_hdr_bytes);
}

fn internalOpenUnwrapped(
    comic: *t.Comic,
    payload: [*]u8,
    inner_len: usize,
    pages: ?[*]t.ComicPage,
    page_cap: u32,
    names: ?[*]u8,
    names_cap: u32,
    arena: [*]u8,
) t.ra8_err_t {
    const inner_gzip = t.unarch_gzip_magic(payload, inner_len);
    const inner_xz = t.unarch_xz_magic(payload, inner_len);
    if (inner_gzip or inner_xz) return t.k_ra8_err_decomp_depth;

    const memory: *t.UnarchMem = @ptrCast(@alignCast(arena));
    memory.* = .{
        .base = payload,
        .len = inner_len,
    };
    return comic_core.comic_open(
        comic,
        t.unarch_mem_read,
        memory,
        @intCast(inner_len),
        pages,
        page_cap,
        names,
        names_cap,
    );
}

pub fn comic_open_wrapped(
    c: ?*t.Comic,
    read: ?t.ComicReadFn,
    ctx: ?*anyopaque,
    size: u64,
    pages: ?[*]t.ComicPage,
    page_cap: u32,
    names: ?[*]u8,
    names_cap: u32,
    arena: ?[*]u8,
    arena_cap: usize,
    xz_scratch: ?*anyopaque,
    xz_scratch_len: u32,
) callconv(.c) t.ra8_err_t {
    const comic = c orelse {
        t.logError(s_tag_wrap, "wrapped open: null c");
        return t.k_ra8_err_null_ptr;
    };
    const rfn = read orelse {
        t.logError(s_tag_wrap, "wrapped open: null read");
        return t.k_ra8_err_null_ptr;
    };
    const arena_ptr = arena orelse {
        t.logError(s_tag_wrap, "wrapped open: null arena");
        return t.k_ra8_err_null_ptr;
    };
    if (size == 0) return t.k_ra8_err_invalid_size;

    var sig: [t.k_comic_magic_len]u8 = @splat(0);
    const got = @min(rfn(ctx, 0, &sig, sig.len), sig.len);
    const is_gzip = t.unarch_gzip_magic(&sig, got);
    const is_xz = t.unarch_xz_magic(&sig, got);
    if (!is_gzip and !is_xz) {
        return comic_core.comic_open(comic, rfn, ctx, size, pages, page_cap, names, names_cap);
    }
    if (!internalArenaValid(arena_ptr, arena_cap)) {
        return t.k_ra8_err_invalid_size;
    }
    const payload = arena_ptr + k_wrap_hdr_bytes;
    const payload_cap = arena_cap - k_wrap_hdr_bytes;
    var inner_len: usize = 0;
    const uerr = internalUnwrap(
        rfn,
        ctx,
        size,
        is_gzip,
        payload,
        payload_cap,
        xz_scratch,
        xz_scratch_len,
        &inner_len,
    );
    if (uerr != t.k_ra8_ok) return uerr;
    return internalOpenUnwrapped(comic, payload, inner_len, pages, page_cap, names, names_cap, arena_ptr);
}
