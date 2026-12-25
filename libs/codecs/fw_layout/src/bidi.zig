//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding Unicode/UTF-8 classification and UAX #9 inspired Bidirectional
//! Algorithm for EPUB inline layout: paragraph base direction (P2-P3 or explicit
//! `dir`), strong/weak/neutral embedding level assignment, and L2 visual run
//! reordering with zero heap allocation.

const std = @import("std");

pub const Direction = enum(u8) {
    ltr,
    rtl,
};

pub const BidiClass = enum(u8) {
    l,
    r,
    al,
    en,
    an,
    et,
    es,
    cs,
    ws,
    on,
    bn,
};

pub const Codepoint = struct {
    cp: u21,
    len: u3,
};

pub fn decodeUtf8(bytes: []const u8, offset: usize) Codepoint {
    if (offset >= bytes.len) return .{ .cp = 0, .len = 0 };
    const first = bytes[offset];
    if (first < 0x80) return .{ .cp = first, .len = 1 };
    const seq_len = std.unicode.utf8ByteSequenceLength(first) catch return .{ .cp = 0xFFFD, .len = 1 };
    if (offset + seq_len > bytes.len) return .{ .cp = 0xFFFD, .len = 1 };
    const cp = std.unicode.utf8Decode(bytes[offset .. offset + seq_len]) catch return .{ .cp = 0xFFFD, .len = 1 };
    return .{ .cp = cp, .len = @intCast(seq_len) };
}

pub fn isAsciiWs(ch: u8) bool {
    return ch == ' ' or ch == '\t' or ch == '\n' or ch == '\r' or ch == 0x0C;
}

pub fn isSpaceCp(cp: u21) bool {
    return cp == ' ' or cp == '\t' or cp == '\n' or cp == '\r' or cp == 0x0C or
        cp == 0x1680 or (cp >= 0x2000 and cp <= 0x200A) or cp == 0x3000;
}

pub fn isSoftHyphen(cp: u21) bool {
    return cp == 0x00AD;
}

pub fn isZeroWidthSpace(cp: u21) bool {
    return cp == 0x200B;
}

pub fn isNbsp(cp: u21) bool {
    return cp == 0x00A0 or cp == 0x202F or cp == 0xFEFF;
}

pub fn isCjkBreakable(cp: u21) bool {
    return (cp >= 0x3040 and cp <= 0x30FF) or
        (cp >= 0x3400 and cp <= 0x4DBF) or
        (cp >= 0x4E00 and cp <= 0x9FFF) or
        (cp >= 0xAC00 and cp <= 0xD7AF) or
        (cp >= 0xF900 and cp <= 0xFAFF) or
        (cp >= 0xFF00 and cp <= 0xFFEF);
}

pub fn classifyBidi(cp: u21) BidiClass {
    if (cp == 0x00AD or cp == 0x200B or cp == 0x200C or cp == 0x200D or cp == 0xFEFF) return .bn;
    if (cp == 0x200E) return .l;
    if (cp == 0x200F) return .r;
    if (cp == ' ' or cp == '\t' or cp == '\n' or cp == '\r' or cp == 0x0C or cp == 0x3000) return .ws;
    if (cp >= '0' and cp <= '9') return .en;
    if (cp == '+' or cp == '-') return .es;
    if (cp == '.' or cp == ',' or cp == ':' or cp == '/' or cp == 0x00A0) return .cs;
    if (cp == '$' or cp == '%' or cp == '#' or cp == 0x20AC) return .et;
    if ((cp >= 0x0590 and cp <= 0x05FF) or (cp >= 0x07C0 and cp <= 0x085F) or (cp >= 0xFB1D and cp <= 0xFB4F)) {
        return .r;
    }
    if ((cp >= 0x0600 and cp <= 0x065F) or (cp >= 0x066E and cp <= 0x07BF) or
        (cp >= 0x08A0 and cp <= 0x08FF) or (cp >= 0xFB50 and cp <= 0xFDFF) or
        (cp >= 0xFE70 and cp <= 0xFEFF))
    {
        return .al;
    }
    if ((cp >= 0x0660 and cp <= 0x0669) or (cp >= 0x06F0 and cp <= 0x06F9)) {
        return .an;
    }
    if ((cp >= 'A' and cp <= 'Z') or (cp >= 'a' and cp <= 'z')) return .l;
    if (cp >= 0x00C0 and cp <= 0x02AF) return .l;
    if (cp >= 0x0370 and cp <= 0x058F) return .l;
    if (cp >= 0x0900 and cp <= 0x1FFF) return .l;
    if (cp >= 0x3040 and cp <= 0xD7AF) return .l;
    if (cp >= 0xF900 and cp <= 0xFAFF) return .l;
    return .on;
}

pub fn inferBaseDirection(text: []const u8) Direction {
    var pos: usize = 0;
    while (pos < text.len) {
        const d = decodeUtf8(text, pos);
        if (d.len == 0) break;
        pos += d.len;
        switch (classifyBidi(d.cp)) {
            .l => return .ltr,
            .r, .al => return .rtl,
            else => {},
        }
    }
    return .ltr;
}

pub fn resolveRunLevel(text: []const u8, base_dir: Direction) u8 {
    const base_level: u8 = if (base_dir == .rtl) 1 else 0;
    var has_l = false;
    var has_r = false;
    var has_en = false;
    var has_an = false;
    var pos: usize = 0;
    while (pos < text.len) {
        const d = decodeUtf8(text, pos);
        if (d.len == 0) break;
        pos += d.len;
        switch (classifyBidi(d.cp)) {
            .l => has_l = true,
            .r, .al => has_r = true,
            .en => has_en = true,
            .an => has_an = true,
            else => {},
        }
    }
    if (base_dir == .ltr) {
        if (has_r and !has_l) return 1;
        return 0;
    } else {
        if (has_l and !has_r) return 2;
        if ((has_en or has_an) and !has_r and !has_l) return 2;
        return base_level;
    }
}

pub fn reorderVisual(comptime T: type, items: []T) void {
    if (items.len <= 1) return;
    var max_level: u8 = 0;
    var min_odd: u8 = 255;
    for (items) |item| {
        if (item.bidi_level > max_level) max_level = item.bidi_level;
        if ((item.bidi_level & 1) == 1 and item.bidi_level < min_odd) {
            min_odd = item.bidi_level;
        }
    }
    if (min_odd == 255) return;

    var level: u8 = max_level;
    while (true) {
        var i: usize = 0;
        while (i < items.len) {
            if (items[i].bidi_level >= level) {
                var j = i + 1;
                while (j < items.len and items[j].bidi_level >= level) : (j += 1) {}
                std.mem.reverse(T, items[i..j]);
                i = j;
            } else {
                i += 1;
            }
        }
        if (level <= min_odd) break;
        level -= 1;
    }
}

pub fn reverseUtf8Codepoints(src: []const u8, dst: []u8) []const u8 {
    std.debug.assert(dst.len >= src.len);
    var out_end: usize = src.len;
    var pos: usize = 0;
    while (pos < src.len) {
        const d = decodeUtf8(src, pos);
        if (d.len == 0) break;
        const step: usize = d.len;
        out_end -= step;
        @memcpy(dst[out_end .. out_end + step], src[pos .. pos + step]);
        pos += step;
    }
    return dst[out_end..src.len];
}

test "bidi base direction and L2 visual reordering" {
    try std.testing.expectEqual(Direction.ltr, inferBaseDirection("Hello world"));
    try std.testing.expectEqual(Direction.rtl, inferBaseDirection("שלום עולם"));
    try std.testing.expectEqual(Direction.rtl, inferBaseDirection("مرحبا بالعالم"));

    const Item = struct { id: u8, bidi_level: u8 };
    var runs = [_]Item{
        .{ .id = 1, .bidi_level = 1 },
        .{ .id = 2, .bidi_level = 2 },
        .{ .id = 3, .bidi_level = 1 },
    };
    reorderVisual(Item, &runs);
    try std.testing.expectEqual(@as(u8, 3), runs[0].id);
    try std.testing.expectEqual(@as(u8, 2), runs[1].id);
    try std.testing.expectEqual(@as(u8, 1), runs[2].id);
}
