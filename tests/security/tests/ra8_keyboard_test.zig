// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/security/src/test_ra8_keyboard.c`.
//! Exercises keyboard layout geometry, typing layers, all printable ASCII symbols,
//! shift/glyph/edge no-ops, MC/DC frame and glyph guards, and null guards via the C ABI.

const std = @import("std");
const c = @import("security_test_compat");

const k_keyboard_scan_rounds: u32 = 200;
const k_fx: i32 = 0;
const k_fy: i32 = 600;
const k_fw: i32 = 1024;
const k_fh: i32 = 360;
const k_expect_letters: u8 = 31;

var s_kb: c.ra8_kbd_layout_t = .{};

fn keyOf(ch: u8) u8 {
    for (0..s_kb.count) |i| {
        if (s_kb.keys[i].kind == c.k_ra8_kbd_key_char and s_kb.keys[i].ch_lower == ch) {
            return @intCast(i);
        }
    }
    return c.k_ra8_kbd_no_hit;
}

fn keyOfKind(kind: c.ra8_kbd_key_kind_t) u8 {
    for (0..s_kb.count) |i| {
        if (s_kb.keys[i].kind == kind) {
            return @intCast(i);
        }
    }
    return c.k_ra8_kbd_no_hit;
}

fn keyOfLayer(aux: u8) u8 {
    for (0..s_kb.count) |i| {
        if (s_kb.keys[i].kind == c.k_ra8_kbd_key_layer and s_kb.keys[i].aux == aux) {
            return @intCast(i);
        }
    }
    return c.k_ra8_kbd_no_hit;
}

fn tap(t: *c.ra8_kbd_text_t, idx: u8) !void {
    try std.testing.expect(idx < s_kb.keys.len);
    const r = &s_kb.keys[idx].rect;
    const cx = r.x + @divTrunc(r.w, 2);
    const cy = r.y + @divTrunc(r.h, 2);
    try std.testing.expectEqual(idx, c.ra8_kbd_hit(&s_kb, cx, cy));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_apply(t, &s_kb, idx));
}

fn typeLc(t: *c.ra8_kbd_text_t, s: []const u8) !void {
    for (s) |ch| {
        try tap(t, keyOf(ch));
    }
}

fn reachableHere(ch: u8) bool {
    for (0..s_kb.count) |i| {
        if (s_kb.keys[i].kind == c.k_ra8_kbd_key_char and s_kb.keys[i].ch_lower == ch) {
            return true;
        }
    }
    return false;
}

test "keyboard letters layer: 31 keys, lowercase + shift + 123" {
    const frame: c.fw_ui_rect_t = .{ .x = k_fx, .y = k_fy, .w = k_fw, .h = k_fh };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_layout_init(&s_kb, &frame));
    try std.testing.expectEqual(k_expect_letters, s_kb.count);
    try std.testing.expect(!s_kb.shift);
    try std.testing.expectEqual(c.k_ra8_kbd_layer_letters, s_kb.layer);

    for (0..s_kb.count) |i| {
        const r = &s_kb.keys[i].rect;
        try std.testing.expect(r.x >= k_fx and (r.x + r.w) <= (k_fx + k_fw));
        try std.testing.expect(r.y >= k_fy and (r.y + r.h) <= (k_fy + k_fh));
    }
    try std.testing.expect(keyOf('q') != c.k_ra8_kbd_no_hit);
    try std.testing.expect(keyOfKind(c.k_ra8_kbd_key_shift) != c.k_ra8_kbd_no_hit);
    try std.testing.expect(keyOfKind(c.k_ra8_kbd_key_layer) != c.k_ra8_kbd_no_hit);
    try std.testing.expectEqual(c.k_ra8_kbd_no_hit, keyOf('9'));
}

test "keyboard typing: case + layer toggle + digit + commit" {
    const frame: c.fw_ui_rect_t = .{ .x = k_fx, .y = k_fy, .w = k_fw, .h = k_fh };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_layout_init(&s_kb, &frame));
    var t: c.ra8_kbd_text_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_text_init(&t));

    try tap(&t, keyOfKind(c.k_ra8_kbd_key_shift));
    try std.testing.expect(s_kb.shift);
    try typeLc(&t, "hi");
    try std.testing.expect(!s_kb.shift);
    try std.testing.expectEqualStrings("Hi", std.mem.sliceTo(&t.buf, 0));

    try tap(&t, keyOfKind(c.k_ra8_kbd_key_space));
    try tap(&t, keyOfLayer(c.k_ra8_kbd_layer_numbers));
    try std.testing.expectEqual(c.k_ra8_kbd_layer_numbers, s_kb.layer);
    try typeLc(&t, "9");
    try std.testing.expectEqualStrings("Hi 9", std.mem.sliceTo(&t.buf, 0));

    try tap(&t, keyOfLayer(c.k_ra8_kbd_layer_symbols));
    try std.testing.expectEqual(c.k_ra8_kbd_layer_symbols, s_kb.layer);
    try typeLc(&t, "[");
    try std.testing.expectEqualStrings("Hi 9[", std.mem.sliceTo(&t.buf, 0));
    try tap(&t, keyOfLayer(c.k_ra8_kbd_layer_numbers));
    try std.testing.expectEqual(c.k_ra8_kbd_layer_numbers, s_kb.layer);
    try tap(&t, keyOfLayer(c.k_ra8_kbd_layer_letters));
    try std.testing.expectEqual(c.k_ra8_kbd_layer_letters, s_kb.layer);

    try tap(&t, keyOfKind(c.k_ra8_kbd_key_backspace));
    try std.testing.expectEqualStrings("Hi 9", std.mem.sliceTo(&t.buf, 0));
    try std.testing.expect(!t.committed);
    try tap(&t, keyOfKind(c.k_ra8_kbd_key_enter));
    try std.testing.expect(t.committed);
}

test "keyboard covers every printable ASCII symbol + digit" {
    const frame: c.fw_ui_rect_t = .{ .x = k_fx, .y = k_fy, .w = k_fw, .h = k_fh };
    const k_all = "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~0123456789";
    var tmp: c.ra8_kbd_text_t = .{};

    for (k_all) |ch| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_layout_init(&s_kb, &frame));
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_text_init(&tmp));
        var found = reachableHere(ch);
        if (!found) {
            try std.testing.expectEqual(
                c.k_ra8_ok,
                c.ra8_kbd_apply(&tmp, &s_kb, keyOfLayer(c.k_ra8_kbd_layer_numbers)),
            );
            found = reachableHere(ch);
        }
        if (!found) {
            try std.testing.expectEqual(
                c.k_ra8_ok,
                c.ra8_kbd_apply(&tmp, &s_kb, keyOfLayer(c.k_ra8_kbd_layer_symbols)),
            );
            found = reachableHere(ch);
        }
        try std.testing.expect(found);
    }
}

test "keyboard glyph/case + edge no-ops" {
    const frame: c.fw_ui_rect_t = .{ .x = k_fx, .y = k_fy, .w = k_fw, .h = k_fh };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_layout_init(&s_kb, &frame));
    const q = keyOf('q');
    try std.testing.expectEqual(@as(u8, 'q'), @as(u8, @bitCast(c.ra8_kbd_key_glyph(&s_kb, q))));
    s_kb.shift = true;
    try std.testing.expectEqual(@as(u8, 'Q'), @as(u8, @bitCast(c.ra8_kbd_key_glyph(&s_kb, q))));
    s_kb.shift = false;
    try std.testing.expectEqual(@as(u8, 0), @as(u8, @bitCast(c.ra8_kbd_key_glyph(&s_kb, keyOfKind(c.k_ra8_kbd_key_enter)))));
    try std.testing.expectEqual(@as(u8, 0), @as(u8, @bitCast(c.ra8_kbd_key_glyph(null, 0))));

    var t: c.ra8_kbd_text_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_text_init(&t));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_apply(&t, &s_kb, keyOfKind(c.k_ra8_kbd_key_backspace)));
    try std.testing.expectEqual(@as(u8, 0), t.len);
    try std.testing.expectEqual(c.k_ra8_kbd_no_hit, c.ra8_kbd_hit(&s_kb, -100, -100));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_apply(&t, &s_kb, c.k_ra8_kbd_no_hit));
    try std.testing.expectEqual(@as(u8, 0), t.len);

    const a = keyOf('a');
    for (0..k_keyboard_scan_rounds) |_| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_apply(&t, &s_kb, a));
    }
    try std.testing.expectEqual(@as(u8, c.k_ra8_kbd_text_max - 1), t.len);
}

test "layout frame-reject MC/DC: w<=0 || h<=0" {
    const v1_ok: c.fw_ui_rect_t = .{ .x = k_fx, .y = k_fy, .w = k_fw, .h = k_fh };
    const v2_w0: c.fw_ui_rect_t = .{ .x = k_fx, .y = k_fy, .w = 0, .h = k_fh };
    const v3_h0: c.fw_ui_rect_t = .{ .x = k_fx, .y = k_fy, .w = k_fw, .h = 0 };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_layout_init(&s_kb, &v1_ok));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_kbd_layout_init(&s_kb, &v2_w0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_kbd_layout_init(&s_kb, &v3_h0));
}

test "key-glyph guard MC/DC: kb==nullptr || key_idx>=count" {
    const frame: c.fw_ui_rect_t = .{ .x = k_fx, .y = k_fy, .w = k_fw, .h = k_fh };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_kbd_layout_init(&s_kb, &frame));
    const q = keyOf('q');
    try std.testing.expect(c.ra8_kbd_key_glyph(&s_kb, q) != 0);
    try std.testing.expectEqual(@as(u8, 0), @as(u8, @bitCast(c.ra8_kbd_key_glyph(null, 0))));
    try std.testing.expectEqual(@as(u8, 0), @as(u8, @bitCast(c.ra8_kbd_key_glyph(&s_kb, s_kb.count))));
}

test "keyboard null guards" {
    const frame: c.fw_ui_rect_t = .{ .x = 0, .y = 0, .w = 10, .h = 10 };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_kbd_layout_init(null, &frame));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_kbd_layout_init(&s_kb, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_kbd_text_init(null));
    try std.testing.expectEqual(c.k_ra8_kbd_no_hit, c.ra8_kbd_hit(null, 0, 0));
}
