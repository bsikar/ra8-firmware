//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Input abstraction for capacitive touch (1024x600 ER-TFT070-6) and optional
//! side rotary push-knob encoder (quadrature detents + click + long-press).

const std = @import("std");
const fb = @import("framebuffer.zig");

pub const TouchKind = enum(u8) {
    press = 0,
    move = 1,
    release = 2,
};

pub const TouchEvent = struct {
    kind: TouchKind,
    x: u16,
    y: u16,
    timestamp_ms: u32 = 0,

    pub fn clamped(self: TouchEvent) TouchEvent {
        return .{
            .kind = self.kind,
            .x = @min(self.x, fb.width - 1),
            .y = @min(self.y, fb.height - 1),
            .timestamp_ms = self.timestamp_ms,
        };
    }
};

pub const RotaryEvent = union(enum) {
    rotate: i16, // +N clockwise detents, -N counter-clockwise detents
    click,
    long_press,
};

pub const InputEvent = union(enum) {
    touch: TouchEvent,
    rotary: RotaryEvent,
};

/// Debounced quadrature + push-button decoder for an optional side rotary knob.
pub const RotaryDecoder = struct {
    pub const long_press_ms: u32 = 700;

    prev_ab: u2 = 0,
    accum_steps: i8 = 0,
    btn_down: bool = false,
    btn_down_ms: u32 = 0,
    long_emitted: bool = false,

    /// Feed raw A/B quadrature pin levels; returns detent delta (-1, 0, +1).
    pub fn sampleQuadrature(self: *RotaryDecoder, pin_a: bool, pin_b: bool) i16 {
        const cur: u2 = (@as(u2, @intFromBool(pin_a)) << 1) | @as(u2, @intFromBool(pin_b));
        const transition: u4 = (@as(u4, self.prev_ab) << 2) | cur;
        self.prev_ab = cur;
        const delta: i8 = switch (transition) {
            0b0001, 0b0111, 0b1110, 0b1000 => 1,
            0b0010, 0b1011, 0b1101, 0b0100 => -1,
            else => 0,
        };
        self.accum_steps += delta;
        if (self.accum_steps >= 4) {
            self.accum_steps = 0;
            return 1;
        }
        if (self.accum_steps <= -4) {
            self.accum_steps = 0;
            return -1;
        }
        return 0;
    }

    /// Feed push-button active-high state and current millisecond tick.
    pub fn sampleButton(self: *RotaryDecoder, pressed: bool, now_ms: u32) ?RotaryEvent {
        if (pressed and !self.btn_down) {
            self.btn_down = true;
            self.btn_down_ms = now_ms;
            self.long_emitted = false;
            return null;
        }
        if (pressed and self.btn_down and !self.long_emitted) {
            if (now_ms -% self.btn_down_ms >= long_press_ms) {
                self.long_emitted = true;
                return .long_press;
            }
            return null;
        }
        if (!pressed and self.btn_down) {
            self.btn_down = false;
            if (!self.long_emitted) return .click;
            return null;
        }
        return null;
    }
};

/// Wrap-around focus index helper for rotary navigation across `count` items.
pub fn advanceFocus(current: usize, delta: i16, count: usize) usize {
    if (count == 0) return 0;
    const c_i64: i64 = @intCast(count);
    const cur_i64: i64 = @intCast(current % count);
    const next = @mod(cur_i64 + @as(i64, delta), c_i64);
    return @intCast(next);
}

// ============================================================================
// Unit tests
// ============================================================================

test "RotaryDecoder decodes 4-step quadrature detents and click vs long-press" {
    var dec: RotaryDecoder = .{};
    // Full clockwise detent: 00 -> 01 -> 11 -> 10 -> 00
    try std.testing.expectEqual(@as(i16, 0), dec.sampleQuadrature(false, true));
    try std.testing.expectEqual(@as(i16, 0), dec.sampleQuadrature(true, true));
    try std.testing.expectEqual(@as(i16, 0), dec.sampleQuadrature(true, false));
    try std.testing.expectEqual(@as(i16, 1), dec.sampleQuadrature(false, false));

    // Short click
    try std.testing.expect(dec.sampleButton(true, 100) == null);
    try std.testing.expectEqual(RotaryEvent.click, dec.sampleButton(false, 220).?);

    // Long press
    try std.testing.expect(dec.sampleButton(true, 500) == null);
    try std.testing.expectEqual(RotaryEvent.long_press, dec.sampleButton(true, 1250).?);
    try std.testing.expect(dec.sampleButton(false, 1300) == null);
}

test "advanceFocus wraps cleanly in both directions" {
    try std.testing.expectEqual(@as(usize, 0), advanceFocus(3, 1, 4));
    try std.testing.expectEqual(@as(usize, 3), advanceFocus(0, -1, 4));
    try std.testing.expectEqual(@as(usize, 1), advanceFocus(2, -5, 4));
}
