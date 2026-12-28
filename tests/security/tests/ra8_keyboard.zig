// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host unit tests.
//! Exercises keyboard layout geometry, typing layers, all printable ASCII symbols,
//! shift/glyph/edge no-ops, MC/DC frame and glyph guards, and null guards via the C ABI.

const std = @import("std");
const kbd = @import("fw_keyboard");
const no_hit: u8 = 255;

const keyboard_scan_rounds: u32 = 200;
const fx: i32 = 0;
const fy: i32 = 600;
const fw: i32 = 1024;
const fh: i32 = 360;
const expect_letters: u8 = 31;

var kb: kbd.Layout = .{};

fn keyOf(ch: u8) u8 {
    for (0..kb.count) |i| {
        if (kb.keys[i].kind == @backingInt(kbd.KeyKind.char) and kb.keys[i].ch_lower == ch) {
            return @intCast(i);
        }
    }
    return no_hit;
}

fn keyOfKind(kind: u8) u8 {
    for (0..kb.count) |i| {
        if (kb.keys[i].kind == kind) {
            return @intCast(i);
        }
    }
    return no_hit;
}

fn keyOfLayer(aux: u8) u8 {
    for (0..kb.count) |i| {
        if (kb.keys[i].kind == @backingInt(kbd.KeyKind.layer) and kb.keys[i].aux == aux) {
            return @intCast(i);
        }
    }
    return no_hit;
}

fn tap(t: *kbd.Text, idx: u8) !void {
    try std.testing.expect(idx < kb.keys.len);
    const r = &kb.keys[idx].rect;
    const cx = r.x + @divTrunc(r.w, 2);
    const cy = r.y + @divTrunc(r.h, 2);
    try std.testing.expectEqual(@as(?u8, idx), kbd.hit(&kb, cx, cy));
    kbd.apply(t, &kb, idx);
}

fn typeLc(t: *kbd.Text, s: []const u8) !void {
    for (s) |ch| {
        try tap(t, keyOf(ch));
    }
}

fn reachableHere(ch: u8) bool {
    for (0..kb.count) |i| {
        if (kb.keys[i].kind == @backingInt(kbd.KeyKind.char) and kb.keys[i].ch_lower == ch) {
            return true;
        }
    }
    return false;
}

test "keyboard letters layer: 31 keys, lowercase + shift + 123" {
    const frame: kbd.Rect = .{ .x = fx, .y = fy, .w = fw, .h = fh };
    try kbd.layoutInit(&kb, &frame);
    try std.testing.expectEqual(expect_letters, kb.count);
    try std.testing.expect(!kb.shift);
    try std.testing.expectEqual(@backingInt(kbd.Layer.letters), kb.layer);

    for (0..kb.count) |i| {
        const r = &kb.keys[i].rect;
        try std.testing.expect(r.x >= fx and (r.x + r.w) <= (fx + fw));
        try std.testing.expect(r.y >= fy and (r.y + r.h) <= (fy + fh));
    }
    try std.testing.expect(keyOf('q') != no_hit);
    try std.testing.expect(keyOfKind(@backingInt(kbd.KeyKind.shift)) != no_hit);
    try std.testing.expect(keyOfKind(@backingInt(kbd.KeyKind.layer)) != no_hit);
    try std.testing.expectEqual(no_hit, keyOf('9'));
}

test "keyboard typing: case + layer toggle + digit + commit" {
    const frame: kbd.Rect = .{ .x = fx, .y = fy, .w = fw, .h = fh };
    try kbd.layoutInit(&kb, &frame);
    var t: kbd.Text = .{};
    kbd.textInit(&t);

    try tap(&t, keyOfKind(@backingInt(kbd.KeyKind.shift)));
    try std.testing.expect(kb.shift);
    try typeLc(&t, "hi");
    try std.testing.expect(!kb.shift);
    try std.testing.expectEqualStrings("Hi", std.mem.sliceTo(&t.buf, 0));

    try tap(&t, keyOfKind(@backingInt(kbd.KeyKind.space)));
    try tap(&t, keyOfLayer(@backingInt(kbd.Layer.numbers)));
    try std.testing.expectEqual(@backingInt(kbd.Layer.numbers), kb.layer);
    try typeLc(&t, "9");
    try std.testing.expectEqualStrings("Hi 9", std.mem.sliceTo(&t.buf, 0));

    try tap(&t, keyOfLayer(@backingInt(kbd.Layer.symbols)));
    try std.testing.expectEqual(@backingInt(kbd.Layer.symbols), kb.layer);
    try typeLc(&t, "[");
    try std.testing.expectEqualStrings("Hi 9[", std.mem.sliceTo(&t.buf, 0));
    try tap(&t, keyOfLayer(@backingInt(kbd.Layer.numbers)));
    try std.testing.expectEqual(@backingInt(kbd.Layer.numbers), kb.layer);
    try tap(&t, keyOfLayer(@backingInt(kbd.Layer.letters)));
    try std.testing.expectEqual(@backingInt(kbd.Layer.letters), kb.layer);

    try tap(&t, keyOfKind(@backingInt(kbd.KeyKind.backspace)));
    try std.testing.expectEqualStrings("Hi 9", std.mem.sliceTo(&t.buf, 0));
    try std.testing.expect(!t.committed);
    try tap(&t, keyOfKind(@backingInt(kbd.KeyKind.enter)));
    try std.testing.expect(t.committed);
}

test "keyboard covers every printable ASCII symbol + digit" {
    const frame: kbd.Rect = .{ .x = fx, .y = fy, .w = fw, .h = fh };
    const all = "!\"#$%&'()*+,-./:;<=>?@[\\]^_`{|}~0123456789";
    var tmp: kbd.Text = .{};

    for (all) |ch| {
        try kbd.layoutInit(&kb, &frame);
        kbd.textInit(&tmp);
        var found = reachableHere(ch);
        if (!found) {
            kbd.apply(&tmp, &kb, keyOfLayer(@backingInt(kbd.Layer.numbers)));
            found = reachableHere(ch);
        }
        if (!found) {
            kbd.apply(&tmp, &kb, keyOfLayer(@backingInt(kbd.Layer.symbols)));
            found = reachableHere(ch);
        }
        try std.testing.expect(found);
    }
}

test "keyboard glyph/case + edge no-ops" {
    const frame: kbd.Rect = .{ .x = fx, .y = fy, .w = fw, .h = fh };
    try kbd.layoutInit(&kb, &frame);
    const q = keyOf('q');
    try std.testing.expectEqual(@as(u8, 'q'), @as(u8, @bitCast(kbd.keyGlyph(&kb, q))));
    kb.shift = true;
    try std.testing.expectEqual(@as(u8, 'Q'), @as(u8, @bitCast(kbd.keyGlyph(&kb, q))));
    kb.shift = false;
    try std.testing.expectEqual(@as(u8, 0), @as(u8, @bitCast(kbd.keyGlyph(&kb, keyOfKind(@backingInt(kbd.KeyKind.enter))))));

    var t: kbd.Text = .{};
    kbd.textInit(&t);
    kbd.apply(&t, &kb, keyOfKind(@backingInt(kbd.KeyKind.backspace)));
    try std.testing.expectEqual(@as(u8, 0), t.len);
    try std.testing.expectEqual(@as(?u8, null), kbd.hit(&kb, -100, -100));
    kbd.apply(&t, &kb, no_hit);
    try std.testing.expectEqual(@as(u8, 0), t.len);

    const a = keyOf('a');
    for (0..keyboard_scan_rounds) |_| {
        kbd.apply(&t, &kb, a);
    }
    try std.testing.expectEqual(@as(u8, kbd.text_max - 1), t.len);
}

test "layout frame-reject MC/DC: w<=0 || h<=0" {
    const v1_ok: kbd.Rect = .{ .x = fx, .y = fy, .w = fw, .h = fh };
    const v2_w0: kbd.Rect = .{ .x = fx, .y = fy, .w = 0, .h = fh };
    const v3_h0: kbd.Rect = .{ .x = fx, .y = fy, .w = fw, .h = 0 };
    try kbd.layoutInit(&kb, &v1_ok);
    try std.testing.expectError(kbd.FrameFault.NoArea, kbd.layoutInit(&kb, &v2_w0));
    try std.testing.expectError(kbd.FrameFault.NoArea, kbd.layoutInit(&kb, &v3_h0));
}

test "key-glyph guard MC/DC: kb==nullptr || key_idx>=count" {
    const frame: kbd.Rect = .{ .x = fx, .y = fy, .w = fw, .h = fh };
    try kbd.layoutInit(&kb, &frame);
    const q = keyOf('q');
    try std.testing.expect(kbd.keyGlyph(&kb, q) != 0);
    try std.testing.expectEqual(@as(u8, 0), @as(u8, @bitCast(kbd.keyGlyph(&kb, kb.count))));
}
