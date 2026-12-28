// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Exercises keyboard layout geometry, typing layers, all printable ASCII symbols,
//! shift/glyph/edge no-ops, MC/DC frame and glyph guards, and null guards via the C ABI.

const std = @import("std");
const c = @import("security_api");

const keyboard_scan_rounds: u32 = 200;
const fx: i32 = 0;
const fy: i32 = 600;
const fw: i32 = 1024;
const fh: i32 = 360;
const expect_letters: u8 = 31;

var kb: c.Ra8KbdLayout = .{};

fn keyOf(ch: u8) u8 {
    for (0..kb.count) |i| {
        if (kb.keys[i].kind == c.k_ra8_kbd_key_char and kb.keys[i].ch_lower == ch) {
            return @intCast(i);
        }
    }
    return c.k_ra8_kbd_no_hit;
}

fn keyOfKind(kind: c.Ra8KbdKeyKind) u8 {
    for (0..kb.count) |i| {
        if (kb.keys[i].kind == kind) {
            return @intCast(i);
        }
    }
    return c.k_ra8_kbd_no_hit;
}

fn keyOfLayer(aux: u8) u8 {
    for (0..kb.count) |i| {
        if (kb.keys[i].kind == c.k_ra8_kbd_key_layer and kb.keys[i].aux == aux) {
            return @intCast(i);
        }
    }
    return c.k_ra8_kbd_no_hit;
}

fn tap(t: *c.Ra8KbdText, idx: u8) !void {
    try std.testing.expect(idx < kb.keys.len);
    const r = &kb.keys[idx].rect;
    const cx = r.x + @divTrunc(r.w, 2);
    const cy = r.y + @divTrunc(r.h, 2);
    try std.testing.expectEqual(idx, c.ra8_kbd_hit(&kb, cx, cy));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_apply(t, &kb, idx));
}

fn typeLc(t: *c.Ra8KbdText, s: []const u8) !void {
    for (s) |ch| {
        try tap(t, keyOf(ch));
    }
}

fn reachableHere(ch: u8) bool {
    for (0..kb.count) |i| {
        if (kb.keys[i].kind == c.k_ra8_kbd_key_char and kb.keys[i].ch_lower == ch) {
            return true;
        }
    }
    return false;
}

test "keyboard letters layer: 31 keys, lowercase + shift + 123" {
    const frame: c.FwUiRect = .{ .x = fx, .y = fy, .w = fw, .h = fh };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_layout_init(&kb, &frame));
    try std.testing.expectEqual(expect_letters, kb.count);
    try std.testing.expect(!kb.shift);
    try std.testing.expectEqual(c.k_ra8_kbd_layer_letters, kb.layer);

    for (0..kb.count) |i| {
        const r = &kb.keys[i].rect;
        try std.testing.expect(r.x >= fx and (r.x + r.w) <= (fx + fw));
        try std.testing.expect(r.y >= fy and (r.y + r.h) <= (fy + fh));
    }
    try std.testing.expect(keyOf('q') != c.k_ra8_kbd_no_hit);
    try std.testing.expect(keyOfKind(c.k_ra8_kbd_key_shift) != c.k_ra8_kbd_no_hit);
    try std.testing.expect(keyOfKind(c.k_ra8_kbd_key_layer) != c.k_ra8_kbd_no_hit);
    try std.testing.expectEqual(c.k_ra8_kbd_no_hit, keyOf('9'));
}

test "keyboard typing: case + layer toggle + digit + commit" {
    const frame: c.FwUiRect = .{ .x = fx, .y = fy, .w = fw, .h = fh };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_layout_init(&kb, &frame));
    var t: c.Ra8KbdText = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_text_init(&t));

    try tap(&t, keyOfKind(c.k_ra8_kbd_key_shift));
    try std.testing.expect(kb.shift);
    try typeLc(&t, "hi");
    try std.testing.expect(!kb.shift);
    try std.testing.expectEqualStrings("Hi", std.mem.sliceTo(&t.buf, 0));

    try tap(&t, keyOfKind(c.k_ra8_kbd_key_space));
    try tap(&t, keyOfLayer(c.k_ra8_kbd_layer_numbers));
    try std.testing.expectEqual(c.k_ra8_kbd_layer_numbers, kb.layer);
    try typeLc(&t, "9");
    try std.testing.expectEqualStrings("Hi 9", std.mem.sliceTo(&t.buf, 0));

    try tap(&t, keyOfLayer(c.k_ra8_kbd_layer_symbols));
    try std.testing.expectEqual(c.k_ra8_kbd_layer_symbols, kb.layer);
    try typeLc(&t, "[");
    try std.testing.expectEqualStrings("Hi 9[", std.mem.sliceTo(&t.buf, 0));
    try tap(&t, keyOfLayer(c.k_ra8_kbd_layer_numbers));
    try std.testing.expectEqual(c.k_ra8_kbd_layer_numbers, kb.layer);
    try tap(&t, keyOfLayer(c.k_ra8_kbd_layer_letters));
    try std.testing.expectEqual(c.k_ra8_kbd_layer_letters, kb.layer);

    try tap(&t, keyOfKind(c.k_ra8_kbd_key_backspace));
    try std.testing.expectEqualStrings("Hi 9", std.mem.sliceTo(&t.buf, 0));
    try std.testing.expect(!t.committed);
    try tap(&t, keyOfKind(c.k_ra8_kbd_key_enter));
    try std.testing.expect(t.committed);
}

test "keyboard covers every printable ASCII symbol + digit" {
    const frame: c.FwUiRect = .{ .x = fx, .y = fy, .w = fw, .h = fh };
    const all = "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~0123456789";
    var tmp: c.Ra8KbdText = .{};

    for (all) |ch| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_layout_init(&kb, &frame));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_text_init(&tmp));
        var found = reachableHere(ch);
        if (!found) {
            try std.testing.expectEqual(
                c.k_ra8_ok,
                c.ra8_kbd_apply(&tmp, &kb, keyOfLayer(c.k_ra8_kbd_layer_numbers)),
            );
            found = reachableHere(ch);
        }
        if (!found) {
            try std.testing.expectEqual(
                c.k_ra8_ok,
                c.ra8_kbd_apply(&tmp, &kb, keyOfLayer(c.k_ra8_kbd_layer_symbols)),
            );
            found = reachableHere(ch);
        }
        try std.testing.expect(found);
    }
}

test "keyboard glyph/case + edge no-ops" {
    const frame: c.FwUiRect = .{ .x = fx, .y = fy, .w = fw, .h = fh };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_layout_init(&kb, &frame));
    const q = keyOf('q');
    try std.testing.expectEqual(@as(u8, 'q'), @as(u8, @bitCast(c.ra8_kbd_key_glyph(&kb, q))));
    kb.shift = true;
    try std.testing.expectEqual(@as(u8, 'Q'), @as(u8, @bitCast(c.ra8_kbd_key_glyph(&kb, q))));
    kb.shift = false;
    try std.testing.expectEqual(@as(u8, 0), @as(u8, @bitCast(c.ra8_kbd_key_glyph(&kb, keyOfKind(c.k_ra8_kbd_key_enter)))));
    try std.testing.expectEqual(@as(u8, 0), @as(u8, @bitCast(c.ra8_kbd_key_glyph(null, 0))));

    var t: c.Ra8KbdText = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_text_init(&t));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_apply(&t, &kb, keyOfKind(c.k_ra8_kbd_key_backspace)));
    try std.testing.expectEqual(@as(u8, 0), t.len);
    try std.testing.expectEqual(c.k_ra8_kbd_no_hit, c.ra8_kbd_hit(&kb, -100, -100));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_apply(&t, &kb, c.k_ra8_kbd_no_hit));
    try std.testing.expectEqual(@as(u8, 0), t.len);

    const a = keyOf('a');
    for (0..keyboard_scan_rounds) |_| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_apply(&t, &kb, a));
    }
    try std.testing.expectEqual(@as(u8, c.k_ra8_kbd_text_max - 1), t.len);
}

test "layout frame-reject MC/DC: w<=0 || h<=0" {
    const v1_ok: c.FwUiRect = .{ .x = fx, .y = fy, .w = fw, .h = fh };
    const v2_w0: c.FwUiRect = .{ .x = fx, .y = fy, .w = 0, .h = fh };
    const v3_h0: c.FwUiRect = .{ .x = fx, .y = fy, .w = fw, .h = 0 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_layout_init(&kb, &v1_ok));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_kbd_layout_init(&kb, &v2_w0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_kbd_layout_init(&kb, &v3_h0));
}

test "key-glyph guard MC/DC: kb==nullptr || key_idx>=count" {
    const frame: c.FwUiRect = .{ .x = fx, .y = fy, .w = fw, .h = fh };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_layout_init(&kb, &frame));
    const q = keyOf('q');
    try std.testing.expect(c.ra8_kbd_key_glyph(&kb, q) != 0);
    try std.testing.expectEqual(@as(u8, 0), @as(u8, @bitCast(c.ra8_kbd_key_glyph(null, 0))));
    try std.testing.expectEqual(@as(u8, 0), @as(u8, @bitCast(c.ra8_kbd_key_glyph(&kb, kb.count))));
}

test "keyboard null guards" {
    const frame: c.FwUiRect = .{ .x = 0, .y = 0, .w = 10, .h = 10 };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_kbd_layout_init(null, &frame));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_kbd_layout_init(&kb, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_kbd_text_init(null));
    try std.testing.expectEqual(c.k_ra8_kbd_no_hit, c.ra8_kbd_hit(null, 0, 0));
}
