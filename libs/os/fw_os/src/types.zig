//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Core geometry, grayscale color, refresh mode, input event, and error types
//! shared across `fw_os`.

const std = @import("std");

/// Native E-Ink panel dimensions (1072x1448, 300 PPI 16-level grayscale).
pub const DISPLAY_WIDTH: u16 = 1072;
pub const DISPLAY_HEIGHT: u16 = 1448;

/// Persistent chrome heights in pixels.
pub const STATUS_BAR_HEIGHT: u16 = 40;
pub const MINI_PLAYER_HEIGHT: u16 = 64;

/// Static capacity bounds (zero heap allocation in steady state).
pub const MAX_APPS: usize = 16;
pub const MAX_DIRTY_RECTS: usize = 16;
pub const MAX_SUBSCRIBERS: usize = 16;
pub const BUS_QUEUE_CAPACITY: usize = 32;

/// 4-bit (16-level) grayscale shade: 0 = black, 15 = white.
pub const Gray = u4;
pub const BLACK: Gray = 0;
pub const DARK_GRAY: Gray = 4;
pub const MID_GRAY: Gray = 8;
pub const LIGHT_GRAY: Gray = 12;
pub const WHITE: Gray = 15;

pub const Error = error{
    AppTableFull,
    DuplicateAppId,
    AppNotFound,
    FwappSlotOccupied,
    InvalidOperation,
    DesktopModeLockedOut,
    BufferTooSmall,
    CorruptData,
    BusFull,
    SubscriberTableFull,
    NotSupported,
    BackendFailed,
};

/// Axis-aligned rectangle in display or viewport-local pixel coordinates.
pub const Rect = struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,

    pub fn init(x: u16, y: u16, w: u16, h: u16) Rect {
        return .{ .x = x, .y = y, .w = w, .h = h };
    }

    pub fn isEmpty(self: Rect) bool {
        return self.w == 0 or self.h == 0;
    }

    pub fn right(self: Rect) u32 {
        return @as(u32, self.x) + @as(u32, self.w);
    }

    pub fn bottom(self: Rect) u32 {
        return @as(u32, self.y) + @as(u32, self.h);
    }

    pub fn area(self: Rect) u32 {
        return @as(u32, self.w) * @as(u32, self.h);
    }

    pub fn contains(self: Rect, px: u16, py: u16) bool {
        if (self.isEmpty()) return false;
        const x32: u32 = px;
        const y32: u32 = py;
        return x32 >= self.x and x32 < self.right() and y32 >= self.y and y32 < self.bottom();
    }

    pub fn intersects(self: Rect, other: Rect) bool {
        if (self.isEmpty() or other.isEmpty()) return false;
        return self.x < other.right() and other.x < self.right() and
            self.y < other.bottom() and other.y < self.bottom();
    }

    /// True if `self` and `other` overlap or lie within `margin` pixels.
    pub fn intersectsExpanded(self: Rect, other: Rect, margin: u16) bool {
        if (self.isEmpty() or other.isEmpty()) return false;
        const ax0: i32 = @as(i32, self.x) - @as(i32, margin);
        const ay0: i32 = @as(i32, self.y) - @as(i32, margin);
        const ax1: i32 = @as(i32, @intCast(self.right())) + @as(i32, margin);
        const ay1: i32 = @as(i32, @intCast(self.bottom())) + @as(i32, margin);
        const bx0: i32 = other.x;
        const by0: i32 = other.y;
        const bx1: i32 = @intCast(other.right());
        const by1: i32 = @intCast(other.bottom());
        return ax0 < bx1 and bx0 < ax1 and ay0 < by1 and by0 < ay1;
    }

    pub fn unionWith(self: Rect, other: Rect) Rect {
        if (self.isEmpty()) return other;
        if (other.isEmpty()) return self;
        const x0: u16 = @min(self.x, other.x);
        const y0: u16 = @min(self.y, other.y);
        const x1: u32 = @max(self.right(), other.right());
        const y1: u32 = @max(self.bottom(), other.bottom());
        return .{
            .x = x0,
            .y = y0,
            .w = @intCast(@min(x1 - x0, std.math.maxInt(u16))),
            .h = @intCast(@min(y1 - y0, std.math.maxInt(u16))),
        };
    }

    pub fn intersect(self: Rect, other: Rect) Rect {
        if (!self.intersects(other)) return .{};
        const x0: u16 = @max(self.x, other.x);
        const y0: u16 = @max(self.y, other.y);
        const x1: u32 = @min(self.right(), other.right());
        const y1: u32 = @min(self.bottom(), other.bottom());
        if (x1 <= x0 or y1 <= y0) return .{};
        return .{
            .x = x0,
            .y = y0,
            .w = @intCast(x1 - x0),
            .h = @intCast(y1 - y0),
        };
    }

    pub fn clampTo(self: Rect, max_w: u16, max_h: u16) Rect {
        return self.intersect(.{ .x = 0, .y = 0, .w = max_w, .h = max_h });
    }
};

/// E-Ink waveform refresh mode, ordered by visual fidelity / latency.
pub const RefreshMode = enum(u8) {
    none = 0,
    a2 = 1,
    du = 2,
    gc4 = 3,
    gc16 = 4,

    pub fn merge(a: RefreshMode, b: RefreshMode) RefreshMode {
        return if (@backingInt(a) >= @backingInt(b)) a else b;
    }
};

pub const IconId = enum(u16) {
    none = 0,
    launcher = 1,
    reader = 2,
    music = 3,
    camera = 4,
    settings = 5,
    third_party = 6,
    folder = 7,
    book = 8,
    audio = 9,
    custom = 10,
};

pub const Button = enum(u8) {
    page_next = 0,
    page_prev = 1,
    volume_up = 2,
    volume_down = 3,
    home = 4,
    back = 5,
    power = 6,
    play_pause = 7,
    shutter = 8,
};

pub const TouchAction = enum(u8) {
    down = 0,
    move = 1,
    up = 2,
    cancel = 3,
    tap = 4,
    long_press = 5,
    swipe_left = 6,
    swipe_right = 7,
    swipe_up = 8,
    swipe_down = 9,
    pinch_in = 10,
    pinch_out = 11,
};

pub const TouchEvent = struct {
    action: TouchAction,
    x: u16,
    y: u16,
    dx: i16 = 0,
    dy: i16 = 0,
    scale_permille: u16 = 1000,
};

pub const ButtonEvent = struct {
    button: Button,
    pressed: bool,
    long_press: bool = false,
};

pub const MemoryPressure = enum(u8) {
    low = 0,
    critical = 1,
};

pub const FrontlightPreset = enum(u8) {
    off = 0,
    day = 1,
    night = 2,
    warm_read = 3,
    custom = 4,
};

pub const FrontlightState = struct {
    warm: u8 = 0,
    cool: u8 = 0,
    enabled: bool = false,
    preset: FrontlightPreset = .off,

    pub fn eql(self: FrontlightState, other: FrontlightState) bool {
        return self.warm == other.warm and
            self.cool == other.cool and
            self.enabled == other.enabled and
            self.preset == other.preset;
    }
};
