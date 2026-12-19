//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Touch hit-testing and tap/swipe gesture recognizer for `.ra8app` SDK apps
//! (`RA8FW-1807`). Zero heap, freestanding Zig.

const sys = @import("syscall.zig");

pub const Rect = sys.Rect;
pub const TouchEvent = sys.TouchEvent;

/// Cardinal swipe direction.
pub const Direction = enum(u8) {
    up,
    down,
    left,
    right,
};

/// Decoded high-level UI gesture.
pub const Gesture = union(enum) {
    tap: struct { x: u16, y: u16 },
    swipe: Direction,
    button_down: u16,
    button_up: u16,
};

/// Return true when `(x, y)` falls inside `r`.
pub fn hitTest(r: Rect, x: u16, y: u16) bool {
    return x >= r.x and y >= r.y and
        @as(u32, x) < @as(u32, r.x) + r.w and
        @as(u32, y) < @as(u32, r.y) + r.h;
}

/// Stateful tap / swipe recognizer.
pub const GestureDetector = struct {
    swipe_threshold_px: u16 = 24,
    pressed: bool = false,
    start_x: u16 = 0,
    start_y: u16 = 0,
    last_x: u16 = 0,
    last_y: u16 = 0,

    pub fn feed(self: *GestureDetector, ev: TouchEvent) ?Gesture {
        return switch (ev.kind) {
            .press => {
                self.pressed = true;
                self.start_x = ev.x;
                self.start_y = ev.y;
                self.last_x = ev.x;
                self.last_y = ev.y;
                return null;
            },
            .move => {
                if (self.pressed) {
                    self.last_x = ev.x;
                    self.last_y = ev.y;
                }
                return null;
            },
            .release => {
                if (!self.pressed) return null;
                self.pressed = false;
                const end_x = ev.x;
                const end_y = ev.y;
                const dx: i32 = @as(i32, end_x) - @as(i32, self.start_x);
                const dy: i32 = @as(i32, end_y) - @as(i32, self.start_y);
                const adx: u32 = @abs(dx);
                const ady: u32 = @abs(dy);
                if (adx >= self.swipe_threshold_px or ady >= self.swipe_threshold_px) {
                    if (adx >= ady) {
                        return .{ .swipe = if (dx > 0) .right else .left };
                    } else {
                        return .{ .swipe = if (dy > 0) .down else .up };
                    }
                }
                return .{ .tap = .{ .x = end_x, .y = end_y } };
            },
            .button_down => .{ .button_down = ev.button },
            .button_up => .{ .button_up = ev.button },
            else => null,
        };
    }
};
