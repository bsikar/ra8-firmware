//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Module entry point for `fw_keyboard` (re-exports pure-Zig API; no static
//! C-ABI symbols).

pub const core = @import("core");

pub const rows = core.rows;
pub const max_keys = core.max_keys;
pub const text_max = core.text_max;
pub const Rect = core.Rect;
pub const Key = core.Key;
pub const Layout = core.Layout;
pub const Text = core.Text;
pub const Layer = core.Layer;
pub const KeyKind = core.KeyKind;
pub const FrameFault = core.FrameFault;

pub const layoutInit = core.layoutInit;
pub const hit = core.hit;
pub const keyGlyph = core.keyGlyph;
pub const textInit = core.textInit;
pub const apply = core.apply;

test "layoutInit rejects non-positive frame dimensions" {
    var kb: kbd.Layout = .{};
    try std.testing.expectError(error.NoArea, kbd.layoutInit(&kb, &.{ .x = 0, .y = 0, .w = 0, .h = 100 }));
    try std.testing.expectError(error.NoArea, kbd.layoutInit(&kb, &.{ .x = 0, .y = 0, .w = 100, .h = 0 }));
    try std.testing.expectError(error.NoArea, kbd.layoutInit(&kb, &.{ .x = 0, .y = 0, .w = -1, .h = 100 }));
    try kbd.layoutInit(&kb, &default_frame);
    try std.testing.expectEqual(@as(u8, 31), kb.count);
}

const std = @import("std");
const kbd = @This();
const default_frame = kbd.Rect{ .x = 0, .y = 600, .w = 1024, .h = 360 };

fn findChar(kb: *const kbd.Layout, ch: u8) ?u8 {
    var i: u8 = 0;
    while (i < kb.count) : (i += 1) {
        if (kb.keys[i].kind == @backingInt(kbd.KeyKind.char) and kb.keys[i].ch_lower == ch) return i;
    }
    return null;
}

fn findKind(kb: *const kbd.Layout, kind: kbd.KeyKind) ?u8 {
    var i: u8 = 0;
    while (i < kb.count) : (i += 1) {
        if (kb.keys[i].kind == @backingInt(kind)) return i;
    }
    return null;
}

test "hit returns matching key index or null outside frame" {
    const kb = try kbd.Layout.init(default_frame);
    const q = findChar(&kb, 'q').?;
    const r = kb.keys[q].rect;
    try std.testing.expectEqual(@as(?u8, q), kbd.hit(&kb, r.x + @divTrunc(r.w, 2), r.y + @divTrunc(r.h, 2)));
    try std.testing.expectEqual(@as(?u8, null), kbd.hit(&kb, -10, -10));
    try std.testing.expectEqual(@as(?u8, null), kbd.hit(&kb, 2000, 2000));
}

test "keyGlyph reflects shift state and returns 0 for non-char or out-of-range" {
    var kb = try kbd.Layout.init(default_frame);
    const q = findChar(&kb, 'q').?;
    try std.testing.expectEqual(@as(u8, 'q'), kbd.keyGlyph(&kb, q));
    kb.shift = true;
    try std.testing.expectEqual(@as(u8, 'Q'), kbd.keyGlyph(&kb, q));
    try std.testing.expectEqual(@as(u8, 0), kbd.keyGlyph(&kb, findKind(&kb, .shift).?));
    try std.testing.expectEqual(@as(u8, 0), kbd.keyGlyph(&kb, kb.count));
}

test "typing across layers produces expected text and commit flag" {
    var kb = try kbd.Layout.init(default_frame);
    var t = kbd.Text.init();
    kbd.apply(&t, &kb, findKind(&kb, .shift).?);
    kbd.apply(&t, &kb, findChar(&kb, 'h').?);
    kbd.apply(&t, &kb, findChar(&kb, 'i').?);
    kbd.apply(&t, &kb, findKind(&kb, .space).?);
    kbd.apply(&t, &kb, findKind(&kb, .layer).?);
    kbd.apply(&t, &kb, findChar(&kb, '9').?);
    kbd.apply(&t, &kb, findKind(&kb, .enter).?);
    try std.testing.expectEqualStrings("Hi 9", t.slice());
    try std.testing.expect(t.committed);
}
