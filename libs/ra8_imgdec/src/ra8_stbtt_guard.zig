//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! sfnt table-directory bounds validator run before `stbtt_InitFont()`
//! (RA8FW-1240), backed by `internal/stbtt_guard.zig`.
//!
//! The C ABI symbol `ra8_stbtt_sfnt_dir_in_bounds` is kept for the callers that
//! declare it extern (the reflow driver seam, the epub chapter TU and the stb
//! fuzz harness) and arrives with the ra8_imgdec archive the build already
//! links, so it resolves in every link, reflow v1 or zig_layout v2.

const guard = @import("internal/stbtt_guard.zig");

pub export fn ra8_stbtt_sfnt_dir_in_bounds(
    data: ?[*]const u8,
    len: usize,
    fontstart: u32,
) callconv(.c) bool {
    const buf = if (data) |ptr| ptr[0..len] else return false;
    return guard.sfntDirInBounds(buf, fontstart);
}
