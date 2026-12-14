//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `rabook_compile` (no `export fn` emissions).

pub const t = @import("rabook_types.zig");

pub const abi = struct {
    pub extern fn rabook_compile_from_epub(
        book: ?*anyopaque,
        bufs: ?*const anyopaque,
        scr: ?*const anyopaque,
        mount: ?*anyopaque,
        out_path: ?[*:0]const u8,
    ) callconv(.c) t.ra8_err_t;
};
