//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI export for `comic_open_wrapped` (`inc/comic.h`).

const t = @import("comic_types");
const wrapped = @import("comic_wrapped.zig");

pub export fn comic_open_wrapped(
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
    return wrapped.comic_open_wrapped(
        c,
        read,
        ctx,
        size,
        pages,
        page_cap,
        names,
        names_cap,
        arena,
        arena_cap,
        xz_scratch,
        xz_scratch_len,
    );
}
