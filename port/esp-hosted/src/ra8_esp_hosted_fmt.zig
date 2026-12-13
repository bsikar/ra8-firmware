//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded freestanding printf-subset formatter for the esp-hosted log bridge.

const std = @import("std");
const c = @import("c");
const va = @import("va_compat.zig");

const digits_lower = "0123456789abcdef";
const digits_upper = "0123456789ABCDEF";
const digits_max: usize = c.k_ra8_esp_hosted_fmt_digits_max;
const width_max: u16 = @intCast(c.k_ra8_esp_hosted_fmt_width_max);
const spec_max: u8 = @intCast(c.k_ra8_esp_hosted_fmt_spec_max);

const Cursor = struct {
    out: [*]u8,
    cap: u32,
    len: u32 = 0,

    fn put(self: *Cursor, ch: u8) void {
        if (self.len + 1 >= self.cap) return;
        self.out[self.len] = ch;
        self.len += 1;
    }

    fn pad(self: *Cursor, ch: u8, count: u16) void {
        const remaining = @min(count, width_max);
        for (0..remaining) |_| self.put(ch);
    }
};

pub export fn priv_ra8_esp_hosted_fmt_utoa(
    buf_opt: ?[*]u8,
    value: u64,
    base: u8,
    upper: bool,
) callconv(.c) u8 {
    const buf = buf_opt orelse return 0;
    if (base < 2 or base > 16) return 0;

    const glyphs: []const u8 = if (upper) digits_upper else digits_lower;
    var remaining = value;
    var count: u8 = 0;

    for (0..digits_max) |_| {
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

pub export fn priv_ra8_esp_hosted_fmt_parse(
    after_percent_opt: ?[*:0]const u8,
    out_opt: ?*c.ra8_esp_hosted_fmt_spec_t,
) callconv(.c) bool {
    const text = after_percent_opt orelse return false;
    const out = out_opt orelse return false;
    out.* = std.mem.zeroes(c.ra8_esp_hosted_fmt_spec_t);

    var used: u8 = 0;
    for (0..spec_max) |_| {
        if (text[used] == '0') {
            out.zero_pad = true;
        } else if (text[used] == '-') {
            out.left_justify = true;
        } else break;
        used += 1;
    }

    var width: u32 = 0;
    for (0..spec_max) |_| {
        const ch = text[used];
        if (ch < '0' or ch > '9') break;
        width = @min(width * 10 + @as(u32, ch - '0'), @as(u32, width_max));
        used += 1;
    }
    out.width = @intCast(width);

    out.len = c.k_ra8_esp_hosted_fmt_len_int;
    if (text[used] == 'z') {
        out.len = c.k_ra8_esp_hosted_fmt_len_size;
        used += 1;
    } else if (text[used] == 'l') {
        if (text[used + 1] == 'l') {
            out.len = c.k_ra8_esp_hosted_fmt_len_llong;
            used += 2;
        } else {
            out.len = c.k_ra8_esp_hosted_fmt_len_long;
            used += 1;
        }
    }

    const conv = text[used];
    if (!isSupportedConv(conv)) return false;

    out.conv = conv;
    out.consumed = used + 1;
    return true;
}

inline fn nextUnsigned(ap: *std.builtin.VaList, len_mod: c.ra8_esp_hosted_fmt_len_t) u64 {
    if (len_mod == c.k_ra8_esp_hosted_fmt_len_llong) {
        return @intCast(@cVaArg(ap, c_ulonglong));
    }
    if (len_mod == c.k_ra8_esp_hosted_fmt_len_long) {
        return @intCast(@cVaArg(ap, c_ulong));
    }
    if (len_mod == c.k_ra8_esp_hosted_fmt_len_size) {
        return @intCast(@cVaArg(ap, usize));
    }
    return @intCast(@cVaArg(ap, c_uint));
}

inline fn nextSigned(ap: *std.builtin.VaList, len_mod: c.ra8_esp_hosted_fmt_len_t) i64 {
    if (len_mod == c.k_ra8_esp_hosted_fmt_len_llong) {
        return @intCast(@cVaArg(ap, c_longlong));
    }
    if (len_mod == c.k_ra8_esp_hosted_fmt_len_long) {
        return @intCast(@cVaArg(ap, c_long));
    }
    if (len_mod == c.k_ra8_esp_hosted_fmt_len_size) {
        return @intCast(@cVaArg(ap, isize));
    }
    return @intCast(@cVaArg(ap, c_int));
}

fn emitToken(cur: *Cursor, spec: *const c.ra8_esp_hosted_fmt_spec_t, token: [*]const u8, token_len: u16) void {
    const pad_count: u16 = if (spec.width > token_len) spec.width - token_len else 0;
    const pad_ch: u8 = if (spec.zero_pad and !spec.left_justify) '0' else ' ';

    if (!spec.left_justify) cur.pad(pad_ch, pad_count);
    for (0..token_len) |i| cur.put(token[i]);
    if (spec.left_justify) cur.pad(' ', pad_count);
}

fn boundedLen(text: [*:0]const u8) u16 {
    var len: u16 = 0;
    while (len < width_max and text[len] != 0) : (len += 1) {}
    return len;
}

inline fn emitConv(cur: *Cursor, spec: *const c.ra8_esp_hosted_fmt_spec_t, ap: *std.builtin.VaList) void {
    var digits: [digits_max + 2]u8 = @splat(0);
    switch (spec.conv) {
        '%' => cur.put('%'),
        'c' => {
            digits[0] = @truncate(@as(u32, @bitCast(@cVaArg(ap, c_int))));
            emitToken(cur, spec, &digits, 1);
        },
        's' => {
            const text = @cVaArg(ap, ?[*:0]const u8);
            const safe: [*:0]const u8 = text orelse "(null)";
            emitToken(cur, spec, safe, boundedLen(safe));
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
            const n = priv_ra8_esp_hosted_fmt_utoa(digits[used..].ptr, magnitude, 10, false);
            emitToken(cur, spec, &digits, @as(u16, @intCast(used)) + n);
        },
        else => {
            const is_ptr = spec.conv == 'p';
            const upper = spec.conv == 'X';
            const base: u8 = if (spec.conv == 'u') 10 else 16;
            const value: u64 = if (is_ptr)
                @intFromPtr(@cVaArg(ap, ?*const anyopaque))
            else
                nextUnsigned(ap, spec.len);
            const n = priv_ra8_esp_hosted_fmt_utoa(&digits, value, base, upper);
            emitToken(cur, spec, &digits, n);
        },
    }
}

pub export fn priv_ra8_esp_hosted_fmt_vformat(
    out_opt: ?[*]u8,
    cap: u32,
    fmt_opt: ?[*:0]const u8,
    ap_in: va.CValistParam,
) callconv(.c) u32 {
    const out = out_opt orelse return 0;
    if (cap == 0) return 0;
    const fmt = fmt_opt orelse {
        out[0] = 0;
        return 0;
    };

    var cur = Cursor{ .out = out, .cap = cap };
    var ap = va.copy(ap_in);
    defer @cVaEnd(&ap);

    var pos: usize = 0;
    for (0..cap) |_| {
        const ch = fmt[pos];
        if (ch == 0) break;
        pos += 1;
        if (ch != '%') {
            cur.put(ch);
            continue;
        }
        var spec: c.ra8_esp_hosted_fmt_spec_t = undefined;
        if (!priv_ra8_esp_hosted_fmt_parse(fmt + pos, &spec)) {
            cur.put('%');
            continue;
        }
        emitConv(&cur, &spec, &ap);
        pos += spec.consumed;
    }

    cur.out[cur.len] = 0;
    return cur.len;
}
