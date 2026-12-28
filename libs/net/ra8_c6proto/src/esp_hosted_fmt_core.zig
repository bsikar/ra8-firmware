//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure stateless printf-subset formatter helpers shared directly via Zig
//! `@import` by `ra8_esp_hosted_fmt.zig` and `ra8_esp_hosted_log.zig`.

const std = @import("std");
const abi = @import("esp_hosted_types.zig");

const digits_lower = "0123456789abcdef";
const digits_upper = "0123456789ABCDEF";
const digits_max: usize = abi.k_ra8_esp_hosted_fmt_digits_max;
const width_max: u16 = abi.k_ra8_esp_hosted_fmt_width_max;
const spec_max: u8 = abi.k_ra8_esp_hosted_fmt_spec_max;

const Cursor = struct {
    out: []u8,
    len: u32 = 0,

    fn put(self: *Cursor, ch: u8) void {
        if (self.out.len == 0 or self.len >= self.out.len - 1) return;
        self.out[self.len] = ch;
        self.len += 1;
    }

    fn pad(self: *Cursor, ch: u8, count: u16) void {
        const remaining = @min(count, width_max);
        for (0..remaining) |_| self.put(ch);
    }
};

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

inline fn nextUnsigned(ap: *std.builtin.VaList, len_mod: abi.FmtLen) u64 {
    return switch (len_mod) {
        .llong => @intCast(@cVaArg(ap, c_ulonglong)),
        .long => @intCast(@cVaArg(ap, c_ulong)),
        .size => @intCast(@cVaArg(ap, usize)),
        .int => @intCast(@cVaArg(ap, u32)),
    };
}

inline fn nextSigned(ap: *std.builtin.VaList, len_mod: abi.FmtLen) i64 {
    return switch (len_mod) {
        .llong => @intCast(@cVaArg(ap, c_longlong)),
        .long => @intCast(@cVaArg(ap, c_long)),
        .size => @intCast(@cVaArg(ap, isize)),
        .int => @intCast(@cVaArg(ap, i32)),
    };
}

fn emitToken(cur: *Cursor, spec: *const abi.FmtSpec, token: []const u8) void {
    const token_len: u16 = @intCast(@min(token.len, width_max));
    const pad_count: u16 = if (spec.width > token_len) spec.width - token_len else 0;
    const pad_ch: u8 = if (spec.zero_pad and !spec.left_justify) '0' else ' ';

    if (!spec.left_justify) cur.pad(pad_ch, pad_count);
    for (token[0..token_len]) |ch| cur.put(ch);
    if (spec.left_justify) cur.pad(' ', pad_count);
}

inline fn emitConv(cur: *Cursor, spec: *const abi.FmtSpec, ap: *std.builtin.VaList) void {
    var digits: [digits_max + 2]u8 = @splat(0);
    switch (spec.conv) {
        '%' => cur.put('%'),
        'c' => {
            digits[0] = @truncate(@as(u32, @bitCast(@cVaArg(ap, i32))));
            emitToken(cur, spec, digits[0..1]);
        },
        's' => {
            const text = @cVaArg(ap, ?[*:0]const u8);
            const slice: []const u8 = if (text) |p| std.mem.sliceTo(p, 0) else "(null)";
            emitToken(cur, spec, slice[0..@min(slice.len, width_max)]);
        },
        'd', 'i' => {
            const value = nextSigned(ap, spec.len);
            const negative = value < 0;
            const magnitude: u64 = if (negative) ~@as(u64, @bitCast(value)) +% 1 else @intCast(value);
            var used: usize = 0;
            if (negative) {
                digits[0] = '-';
                used = 1;
            }
            const n = utoa(digits[used..], magnitude, 10, false);
            emitToken(cur, spec, digits[0 .. used + n]);
        },
        else => {
            const is_ptr = spec.conv == 'p';
            const upper = spec.conv == 'X';
            const base: u8 = if (spec.conv == 'u') 10 else 16;
            const value: u64 = if (is_ptr)
                @intFromPtr(@cVaArg(ap, ?*const anyopaque))
            else
                nextUnsigned(ap, spec.len);
            const n = utoa(&digits, value, base, upper);
            emitToken(cur, spec, digits[0..n]);
        },
    }
}

pub inline fn vformat(out: []u8, fmt: []const u8, ap_in: abi.va.CValistParam) u32 {
    if (out.len == 0) return 0;

    var cur = Cursor{ .out = out };
    var ap = abi.va.copy(ap_in);
    defer @cVaEnd(&ap);

    var pos: usize = 0;
    const limit = @min(fmt.len, out.len);
    while (pos < limit) {
        const ch = fmt[pos];
        pos += 1;
        if (ch != '%') {
            cur.put(ch);
            continue;
        }
        var spec: abi.FmtSpec = undefined;
        if (!parseSpec(fmt[pos..], &spec)) {
            cur.put('%');
            continue;
        }
        emitConv(&cur, &spec, &ap);
        pos += spec.consumed;
    }

    cur.out[cur.len] = 0;
    return cur.len;
}
