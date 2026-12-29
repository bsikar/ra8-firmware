//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig bounded freestanding formatter helpers shared directly via Zig
//! `@import` by `ra8_esp_hosted_fmt.zig` and `ra8_esp_hosted_log.zig`.

const std = @import("std");
const abi = @import("esp_hosted_types.zig");

const digits_lower = "0123456789abcdef";
const digits_upper = "0123456789ABCDEF";
const digits_max: usize = abi.ra8_esp_hosted_fmt_digits_max;
const width_max: u16 = abi.ra8_esp_hosted_fmt_width_max;
const spec_max: u8 = abi.ra8_esp_hosted_fmt_spec_max;

pub fn utoa(buf: []u8, value: u64, base: u8, upper: bool) u8 {
    if (buf.len == 0 or base < 2 or base > 16) return 0;

    const glyphs: []const u8 = if (upper) digits_upper else digits_lower;
    var remaining = value;
    var count: u8 = 0;
    const limit = @min(digits_max, buf.len - 1);

    for (0..limit) |_| {
        buf[count] = glyphs[@intCast(remaining % @as(u64, base))];
        count += 1;
        remaining /= @as(u64, base);
        if (remaining == 0) break;
    }
    buf[count] = 0;

    for (0..count / 2) |i| {
        const j: usize = @as(usize, count) - 1 - i;
        const swap = buf[i];
        buf[i] = buf[j];
        buf[j] = swap;
    }
    return count;
}

fn isSupportedConv(conv: u8) bool {
    return switch (conv) {
        'd', 'i', 'u', 'x', 'X', 'c', 's', 'p', '%' => true,
        else => false,
    };
}

pub fn parseSpec(text: []const u8, out: *abi.FmtSpec) bool {
    out.* = .{};

    var used: u8 = 0;
    for (0..spec_max) |_| {
        if (used >= text.len) return false;
        if (text[used] == '0') {
            out.zero_pad = true;
        } else if (text[used] == '-') {
            out.left_justify = true;
        } else break;
        used += 1;
    }

    var width: u32 = 0;
    for (0..spec_max) |_| {
        if (used >= text.len) return false;
        const ch = text[used];
        if (ch < '0' or ch > '9') break;
        width = @min(width * 10 + @as(u32, ch - '0'), @as(u32, width_max));
        used += 1;
    }
    out.width = @intCast(width);

    out.len = .int;
    if (used >= text.len) return false;
    if (text[used] == 'z') {
        out.len = .size;
        used += 1;
    } else if (text[used] == 'l') {
        if (used + 1 < text.len and text[used + 1] == 'l') {
            out.len = .llong;
            used += 2;
        } else {
            out.len = .long;
            used += 1;
        }
    }

    if (used >= text.len) return false;
    const conv = text[used];
    if (!isSupportedConv(conv)) return false;

    out.conv = conv;
    out.consumed = used + 1;
    return true;
}

/// Format into `out` as a bounded NUL-terminated string, returning the byte
/// count written (excluding the trailing NUL). Output exceeding `out.len - 1`
/// is truncated cleanly and NUL-terminated.
pub fn format(out: []u8, comptime fmt: []const u8, args: anytype) u32 {
    if (out.len == 0) return 0;
    const body = out[0 .. out.len - 1];
    if (std.fmt.bufPrint(body, fmt, args)) |written| {
        out[written.len] = 0;
        return @intCast(written.len);
    } else |_| {
        var writer = std.Io.Writer.fixed(body);
        writer.print(fmt, args) catch {};
        const n = @min(writer.end, body.len);
        out[n] = 0;
        return @intCast(n);
    }
}
