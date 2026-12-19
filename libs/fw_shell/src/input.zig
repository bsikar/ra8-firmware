//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic input event model, hit-testing registry, and gesture/key dispatcher.

const std = @import("std");
const canvas_mod = @import("canvas.zig");

pub const Rect = canvas_mod.Rect;

pub const Key = enum(u8) {
    up,
    down,
    left,
    right,
    select,
    back,
    home,
    page_next,
    page_prev,
    vol_up,
    vol_down,
    play_pause,
    menu,
    power,
    zoom_in,
    zoom_out,
    tab_next,
    tab_prev,
    search,
    bookmark,
    dict,
    lock,
    backspace,
    digit_0,
    digit_1,
    digit_2,
    digit_3,
    digit_4,
    digit_5,
    digit_6,
    digit_7,
    digit_8,
    digit_9,

    pub fn toDigit(self: Key) ?u8 {
        return switch (self) {
            .digit_0 => '0',
            .digit_1 => '1',
            .digit_2 => '2',
            .digit_3 => '3',
            .digit_4 => '4',
            .digit_5 => '5',
            .digit_6 => '6',
            .digit_7 => '7',
            .digit_8 => '8',
            .digit_9 => '9',
            else => null,
        };
    }
};

pub const TouchKind = enum(u8) {
    tap,
    long_press,
    swipe_left,
    swipe_right,
    swipe_up,
    swipe_down,
};

pub const TouchEvent = struct {
    kind: TouchKind,
    x: i16,
    y: i16,
};

pub const InputEvent = union(enum) {
    key: Key,
    text_char: u8,
    touch: TouchEvent,
    tick_ms: u32,
};

pub const ActionKind = enum(u8) {
    ignored,
    handled,
    redraw,
    navigate,
    pop,
    lock_requested,
    unlock_succeeded,
};

pub const HitRegion = struct {
    rect: Rect,
    action_id: u16,
    param: u16 = 0,
};

pub const HitRegistry = struct {
    pub const max_regions: usize = 48;

    items: [max_regions]HitRegion = undefined,
    len: usize = 0,

    pub fn clear(self: *HitRegistry) void {
        self.len = 0;
    }

    pub fn add(self: *HitRegistry, rect: Rect, action_id: u16, param: u16) void {
        if (self.len >= max_regions) return;
        self.items[self.len] = .{
            .rect = rect,
            .action_id = action_id,
            .param = param,
        };
        self.len += 1;
    }

    /// Searches from newest to oldest so overlays win over background tiles.
    pub fn hitTest(self: *const HitRegistry, x: i16, y: i16) ?HitRegion {
        var i: usize = self.len;
        while (i > 0) {
            i -= 1;
            if (self.items[i].rect.contains(x, y)) return self.items[i];
        }
        return null;
    }
};

pub const GlobalShortcut = enum(u8) {
    none,
    go_home,
    lock_device,
    volume_up,
    volume_down,
    toggle_playback,
};

pub const InputDispatcher = struct {
    hits: HitRegistry = .{},
    idle_ms: u32 = 0,

    pub fn resetFrame(self: *InputDispatcher) void {
        self.hits.clear();
    }

    pub fn registerHit(self: *InputDispatcher, rect: Rect, action_id: u16, param: u16) void {
        self.hits.add(rect, action_id, param);
    }

    pub fn hitTest(self: *const InputDispatcher, x: i16, y: i16) ?HitRegion {
        return self.hits.hitTest(x, y);
    }

    pub fn noteEvent(self: *InputDispatcher, event: InputEvent) void {
        switch (event) {
            .tick_ms => |dt| self.idle_ms +|= dt,
            else => self.idle_ms = 0,
        }
    }

    pub fn classifyGlobalShortcut(event: InputEvent, locked: bool) GlobalShortcut {
        if (locked) return .none;
        return switch (event) {
            .key => |k| switch (k) {
                .home => .go_home,
                .lock, .power => .lock_device,
                .vol_up => .volume_up,
                .vol_down => .volume_down,
                .play_pause => .toggle_playback,
                else => .none,
            },
            else => .none,
        };
    }
};

// --- tests ---

test "hit registry prefers newest overlapping overlay region" {
    var disp = InputDispatcher{};
    disp.registerHit(.{ .x = 0, .y = 0, .w = 100, .h = 100 }, 1, 10);
    disp.registerHit(.{ .x = 20, .y = 20, .w = 40, .h = 40 }, 2, 20);

    const hit_overlay = disp.hitTest(30, 30).?;
    try std.testing.expectEqual(@as(u16, 2), hit_overlay.action_id);
    try std.testing.expectEqual(@as(u16, 20), hit_overlay.param);

    const hit_bg = disp.hitTest(5, 5).?;
    try std.testing.expectEqual(@as(u16, 1), hit_bg.action_id);

    try std.testing.expect(disp.hitTest(200, 200) == null);
}

test "global shortcuts are suppressed while locked" {
    try std.testing.expectEqual(
        GlobalShortcut.go_home,
        InputDispatcher.classifyGlobalShortcut(.{ .key = .home }, false),
    );
    try std.testing.expectEqual(
        GlobalShortcut.none,
        InputDispatcher.classifyGlobalShortcut(.{ .key = .home }, true),
    );
}
