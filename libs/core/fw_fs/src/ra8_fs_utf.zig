//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The name codec every FAT and exFAT path goes through: strict UTF-8 to
//! UTF-16LE and back, plus the two name predicates (case-folded compare and
//! all-ASCII). Both on-disk name formats store UTF-16, so every name a caller
//! hands in as UTF-8 crosses here.
//!
//! Decoding rejects what UTF-8 forbids: a stray continuation byte, a short
//! sequence, an overlong form, a surrogate spelled in three bytes (CESU-8),
//! and anything past U+10FFFF. Encoding rejects unpaired surrogates. The case
//! fold stays in C (`exfat_upcase_unit`, the exFAT spec's table).
//!
//! Bounded loops: the decoder appends at least one unit per pass and stops at
//! `cap`; the encoder consumes at least one unit per pass and stops at `units`.

const c = @import("standalone_fs_types.zig");
const fs_upcase = @import("ra8_fs_upcase.zig");

pub const ok: u16 = c.ra8_ok;
pub const err_null_ptr: u16 = c.ra8_err_null_ptr;
pub const err_invalid_arg: u16 = c.ra8_err_invalid_arg;
pub const err_no_mem: u16 = c.ra8_err_no_mem;

const max_per_unit: u32 = 3;
const sur_hi: u32 = 0xD800;
const sur_lo: u32 = 0xDC00;
const sur_last: u32 = 0xDFFF;
const plane1: u32 = 0x10000;
const code_max: u32 = 0x10FFFF;

comptime {
    // Every UTF-8 name buffer is a UTF-16 unit cap times three, plus a NUL.
    const lfn_cap: u32 = @intCast(c.lfn_utf8_cap);
    const lfn_max: u32 = @intCast(c.lfn_write_max);
    const ex_cap: u32 = @intCast(c.exfat_name_u8_cap);
    const ex_max: u32 = @intCast(c.exfat_name_cap);
    if (lfn_cap != max_per_unit * lfn_max + 1) @compileError("lfn_utf8_cap must hold the longest VFAT long name in UTF-8");
    if (ex_cap != max_per_unit * ex_max + 1) @compileError("exfat_name_u8_cap must hold the longest exFAT name in UTF-8");
}

const Lead = struct { len: u32, cp: u32 };

/// Sequence length and payload bits of a lead byte; null for a stray
/// continuation byte or an 0xF8..0xFF byte.
fn lead(b: u8) ?Lead {
    const u: u32 = b;
    if (u <= 0x7F) return .{ .len = 1, .cp = u };
    if (u & 0xE0 == 0xC0) return .{ .len = 2, .cp = u & 0x1F };
    if (u & 0xF0 == 0xE0) return .{ .len = 3, .cp = u & 0x0F };
    if (u & 0xF8 == 0xF0) return .{ .len = 4, .cp = u & 0x07 };
    return null;
}

/// Rejects overlong forms, three-byte surrogates and code points past U+10FFFF.
fn wellFormed(cp: u32, len: u32) bool {
    return switch (len) {
        2 => cp >= 0x80,
        3 => cp >= 0x800 and (cp < sur_hi or cp > sur_last),
        4 => cp >= plane1 and cp <= code_max,
        else => true,
    };
}

/// Decodes the code point at `pos.*` and advances past it.
fn utf8Next(in: [*:0]const u8, pos: *u32) ?u32 {
    const p = pos.*;
    const l = lead(in[p]) orelse return null;
    var cp = l.cp;
    var k: u32 = 1;
    // A NUL is not a continuation byte, so this never reads past the string.
    while (k < l.len) : (k += 1) {
        const b: u32 = in[p + k];
        if (b & 0xC0 != 0x80) return null;
        cp = (cp << 6) | (b & 0x3F);
    }
    if (!wellFormed(cp, l.len)) return null;
    pos.* = p + l.len;
    return cp;
}

/// Appends `cp` as one unit or a surrogate pair.
fn utf16Put(cp: u32, out: [*]u16, cap: u32, n: *u32) u16 {
    const need: u32 = if (cp >= plane1) 2 else 1;
    if (n.* > cap or need > cap - n.*) return err_no_mem;
    if (need == 1) {
        out[n.*] = @intCast(cp);
    } else {
        const rest = cp - plane1;
        out[n.*] = @intCast(sur_hi + (rest >> 10));
        out[n.* + 1] = @intCast(sur_lo + (rest & 0x3FF));
    }
    n.* += need;
    return ok;
}

/// UTF-8 (NUL-terminated) to UTF-16LE; `out_units` gets the unit count.
pub fn utf8_to_utf16(in: ?[*:0]const u8, out: ?[*]u16, cap: u32, out_units: ?*u32) u16 {
    const s = in orelse return err_null_ptr;
    const o = out orelse return err_null_ptr;
    const units = out_units orelse return err_null_ptr;
    units.* = 0;
    var pos: u32 = 0;
    var n: u32 = 0;
    while (n <= cap) {
        if (s[pos] == 0) {
            units.* = n;
            return ok;
        }
        const cp = utf8Next(s, &pos) orelse return err_invalid_arg;
        const err = utf16Put(cp, o, cap, &n);
        if (err != ok) return err;
    }
    return err_no_mem; // unreachable: utf16Put refuses before n passes cap
}

/// Reads one code point (a BMP unit or a surrogate pair) at `i.*`.
fn utf16Take(in: [*]const u16, units: u32, i: *u32) ?u32 {
    const hi: u32 = in[i.*];
    if (hi < sur_hi or hi > sur_last) {
        i.* += 1;
        return hi;
    }
    if (hi >= sur_lo) return null; // a low surrogate with no high one before it
    if (i.* + 1 >= units) return null; // a high surrogate at the end
    const lo: u32 = in[i.* + 1];
    if (lo < sur_lo or lo > sur_last) return null;
    i.* += 2;
    return plane1 + (((hi - sur_hi) << 10) | (lo - sur_lo));
}

fn utf8Len(cp: u32) u32 {
    if (cp < 0x80) return 1;
    if (cp < 0x800) return 2;
    if (cp < plane1) return 3;
    return 4;
}

/// Appends `cp` in UTF-8, keeping room for the terminating NUL.
fn utf8Put(cp: u32, out: [*]u8, cap: u32, n: *u32) u16 {
    const len = utf8Len(cp);
    if (n.* >= cap or len > (cap - 1) - n.*) return err_no_mem;
    const tags = [_]u32{ 0, 0, 0xC0, 0xE0, 0xF0 };
    var rest = cp;
    var k: u32 = len - 1;
    while (k >= 1) : (k -= 1) {
        out[n.* + k] = @intCast(0x80 | (rest & 0x3F));
        rest >>= 6;
    }
    out[n.*] = @intCast(tags[len] | rest);
    n.* += len;
    return ok;
}

/// UTF-16LE to NUL-terminated UTF-8. On overflow `out` is left empty.
pub fn utf16_to_utf8(in: ?[*]const u16, units: u32, out: ?[*]u8, cap: u32) u16 {
    const s = in orelse return err_null_ptr;
    const o = out orelse return err_null_ptr;
    if (cap == 0) return err_null_ptr;
    o[0] = 0;
    var i: u32 = 0;
    var n: u32 = 0;
    while (i < units) {
        const cp = utf16Take(s, units, &i) orelse return err_invalid_arg;
        if (utf8Put(cp, o, cap, &n) != ok) {
            o[0] = 0;
            return err_no_mem;
        }
    }
    o[n] = 0;
    return ok;
}

/// 1 when the names match under the exFAT up-case fold.
pub fn utf16_ieq(a: [*]const u16, an: u32, b: [*]const u16, bn: u32) u8 {
    if (an != bn) return 0;
    for (0..an) |i| {
        if (fs_upcase.exfat_upcase_unit(a[i]) != fs_upcase.exfat_upcase_unit(b[i])) return 0;
    }
    return 1;
}

/// 1 when every unit is 7-bit ASCII.
pub fn utf16_all_ascii(in: [*]const u16, units: u32) u8 {
    for (in[0..units]) |u| {
        if (u > 0x7F) return 0;
    }
    return 1;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // UTF-8 <-> UTF-16LE name codec (RA8FW-747).

    const std = @import("std");
    const fs = @import("root.zig");
    const utf = fs.utf;
    comptime {
        _ = @import("fs_walker_fake.zig");
    }

    fn toUtf16(s: [:0]const u8, out: []u16) !u32 {
        var n: u32 = 0;
        const err = utf.utf8_to_utf16(s.ptr, out.ptr, @intCast(out.len), &n);
        if (err != utf.ok) return error.Codec;
        return n;
    }

    test "ASCII, 2-, 3- and 4-byte forms round-trip, matching std" {
        const names = [_][:0]const u8{ "README.TXT", "caf\xC3\xA9", "\xE6\x97\xA5\xE6\x9C\xAC", "a\xF0\x9F\x98\x80b" };
        for (names) |s| {
            var u16buf: [16]u16 = undefined;
            const n = try toUtf16(s, &u16buf);
            var ref: [16]u16 = undefined;
            const rn = try std.unicode.utf8ToUtf16Le(&ref, s);
            try std.testing.expectEqualSlices(u16, ref[0..rn], u16buf[0..n]);
            var back: [32]u8 = undefined;
            try std.testing.expectEqual(utf.ok, utf.utf16_to_utf8(&u16buf, n, &back, back.len));
            try std.testing.expectEqualStrings(s, std.mem.sliceTo(&back, 0));
        }
    }

    test "malformed UTF-8 is refused" {
        const bad = [_][:0]const u8{ "\x80", "\xC3", "\xC0\xAF", "\xE0\x80\xAF", "\xED\xA0\x80", "\xF4\x90\x80\x80", "\xF8\x88\x80\x80\x80", "\xC3(" };
        for (bad) |s| {
            var out: [8]u16 = undefined;
            var n: u32 = 99;
            try std.testing.expectEqual(utf.err_invalid_arg, utf.utf8_to_utf16(s.ptr, &out, out.len, &n));
            try std.testing.expectEqual(@as(u32, 0), n);
        }
    }

    test "decoder overflow and null arguments" {
        var out: [2]u16 = undefined;
        var n: u32 = 0;
        try std.testing.expectEqual(utf.err_no_mem, utf.utf8_to_utf16("abc", &out, out.len, &n));
        try std.testing.expectEqual(utf.err_no_mem, utf.utf8_to_utf16("a\xF0\x9F\x98\x80", &out, out.len, &n));
        try std.testing.expectEqual(utf.ok, utf.utf8_to_utf16("ab", &out, out.len, &n));
        try std.testing.expectEqual(@as(u32, 2), n);
        try std.testing.expectEqual(utf.err_null_ptr, utf.utf8_to_utf16(null, &out, 2, &n));
        try std.testing.expectEqual(utf.err_null_ptr, utf.utf8_to_utf16("a", null, 2, &n));
        try std.testing.expectEqual(utf.err_null_ptr, utf.utf8_to_utf16("a", &out, 2, null));
    }

    test "unpaired surrogates are refused by the encoder" {
        const cases = [_][]const u16{ &.{0xDC00}, &.{ 'a', 0xD800 }, &.{ 0xD800, 'b' } };
        for (cases) |u| {
            var out: [16]u8 = @splat(0xAA);
            try std.testing.expectEqual(utf.err_invalid_arg, utf.utf16_to_utf8(u.ptr, @intCast(u.len), &out, out.len));
        }
    }

    test "encoder keeps room for the NUL and empties out on overflow" {
        const u = [_]u16{ 'a', 0x00E9 };
        var out: [3]u8 = undefined;
        try std.testing.expectEqual(utf.err_no_mem, utf.utf16_to_utf8(&u, 2, &out, out.len));
        try std.testing.expectEqual(@as(u8, 0), out[0]);
        var fit: [4]u8 = undefined;
        try std.testing.expectEqual(utf.ok, utf.utf16_to_utf8(&u, 2, &fit, fit.len));
        try std.testing.expectEqualStrings("a\xC3\xA9", std.mem.sliceTo(&fit, 0));
        try std.testing.expectEqual(utf.err_null_ptr, utf.utf16_to_utf8(&u, 2, &fit, 0));
        try std.testing.expectEqual(utf.ok, utf.utf16_to_utf8(&u, 0, &fit, 1));
        try std.testing.expectEqual(@as(u8, 0), fit[0]);
    }

    test "case-folded compare and the ASCII predicate" {
        const a = [_]u16{ 'R', 'e', 'A', 'd' };
        const b = [_]u16{ 'r', 'E', 'a', 'D' };
        const d = [_]u16{ 'r', 'E', 'a', 'X' };
        try std.testing.expectEqual(@as(u8, 1), utf.utf16_ieq(&a, 4, &b, 4));
        try std.testing.expectEqual(@as(u8, 0), utf.utf16_ieq(&a, 4, &d, 4));
        try std.testing.expectEqual(@as(u8, 0), utf.utf16_ieq(&a, 4, &b, 3));
        try std.testing.expectEqual(@as(u8, 1), utf.utf16_all_ascii(&a, 4));
        const e = [_]u16{ 'a', 0x80 };
        try std.testing.expectEqual(@as(u8, 0), utf.utf16_all_ascii(&e, 2));
    }
};
