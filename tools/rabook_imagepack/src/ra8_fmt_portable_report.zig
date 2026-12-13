//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared sink-formatting, CLI-argument, and arena-slot helpers for the
//! portable rabook_imagepack subcommands.

const std = @import("std");
const c = @import("c");

/// Append a byte slice through an injected sink.
pub fn writeText(sink: *const c.ra8_fmt_sink_t, text: []const u8) c.ra8_err_t {
    const write_fn = sink.write orelse return c.k_ra8_err_null_ptr;
    const ptr: ?[*]const u8 = if (text.len == 0) null else text.ptr;
    return write_fn(sink.ctx, ptr, text.len);
}

/// Append an unsigned 64-bit integer in base 10 through an injected sink.
pub fn writeU64(sink: *const c.ra8_fmt_sink_t, value: u64) c.ra8_err_t {
    var buf: [20]u8 = undefined;
    const text = std.fmt.bufPrint(&buf, "{d}", .{value}) catch unreachable;
    return writeText(sink, text);
}

/// Append a numeric field followed by a suffix while `status` remains OK.
pub fn writeField(
    sink: *const c.ra8_fmt_sink_t,
    value: u64,
    suffix: []const u8,
    status: *c.ra8_err_t,
) void {
    if (status.* == c.k_ra8_ok) {
        status.* = writeU64(sink, value);
    }
    if (status.* == c.k_ra8_ok) {
        status.* = writeText(sink, suffix);
    }
}

/// Emit one diagnostic line with a prefix, status code, and closing newline.
pub fn writeErrorStatus(
    sink: *const c.ra8_fmt_sink_t,
    prefix: []const u8,
    status: c.ra8_err_t,
) void {
    var rc = writeText(sink, prefix);
    writeField(sink, @intCast(status), ")\n", &rc);
}

/// Declare one arena slot when `bytes != 0`, or write null for zero bytes.
pub fn addArenaSlot(
    slots: []c.ra8_arena_slot_t,
    count: u32,
    bytes: u32,
    align_bytes: u32,
    out_ptr: *?*anyopaque,
) u32 {
    if (bytes == 0) {
        out_ptr.* = null;
        return count;
    }
    slots[count] = .{
        .bytes = bytes,
        .@"align" = align_bytes,
        .out_ptr = @ptrCast(out_ptr),
    };
    return count + 1;
}

/// Return argv[index] as a byte slice when present and non-null.
pub fn argSlice(argv: ?[*]?[*:0]u8, index: usize) ?[]const u8 {
    const z = argZ(argv, index) orelse return null;
    return std.mem.span(z);
}

/// Return argv[index] as a NUL-terminated pointer when present and non-null.
pub fn argZ(argv: ?[*]?[*:0]u8, index: usize) ?[*:0]const u8 {
    const vec = argv orelse return null;
    return vec[index];
}
