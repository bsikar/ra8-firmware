//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Parade TT21100 (`0x24`) 10-contact capacitive multi-touch I2C driver
//! matching Rev 1.1 hardware (`TP_PWR_EN`, `TP_XRES_N`, `TP_INT_N`,
//! `1072x1448` Carta 1300) and `bsikar/ra8-dap-ereader/emu/ics/tt21100.zig` wire
//! format. Includes bounded HID packet decoding, contact ID lifecycle tracking,
//! palm rejection, and gesture recognition (tap, double-tap, long-press,
//! pinch-zoom, and edge-swipes for QuickShade/back/page-turn).

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const default_addr: u7 = 0x24;
pub const touch_report_id: u8 = 0x01;
pub const report_id_touch: u8 = touch_report_id;
pub const report_id_button: u8 = 0x03;
pub const max_contacts: usize = 10;
pub const default_panel_width: u16 = 1072;
pub const default_panel_height: u16 = 1448;
pub const header_bytes: usize = 7;
pub const record_bytes: usize = 10;
pub const max_report_bytes: usize = header_bytes + max_contacts * record_bytes;

pub const Error = bus.BusError || bus.GpioError || error{
    PoweredOff,
    MalformedReport,
    UnsupportedReportId,
};

pub const TouchType = enum(u3) {
    standard_finger = 0,
    gloved_finger = 1,
    stylus = 2,
    proximity = 3,
    hover = 4,
    reserved5 = 5,
    reserved6 = 6,
    reserved7 = 7,
};

pub const EventId = enum(u2) {
    no_event = 0,
    touchdown = 1,
    move = 2,
    liftoff = 3,
};

pub const BoundsPolicy = enum {
    clamp,
    reject,
};

pub const DecodeConfig = struct {
    panel_width: u16 = default_panel_width,
    panel_height: u16 = default_panel_height,
    bounds_policy: BoundsPolicy = .clamp,
    palm_major_threshold: u8 = 0,
    suppress_contacts_on_palm: bool = false,
    swap_xy: bool = false,
    invert_x: bool = false,
    invert_y: bool = false,
};

pub const Contact = struct {
    id: u8 = 0,
    touch_type: TouchType = .standard_finger,
    event_id: EventId = .no_event,
    tip_down: bool = true,
    x: u16 = 0,
    y: u16 = 0,
    pressure: u8 = 0,
    major: u8 = 0,
    minor: u8 = 0,
    orientation: u8 = 0,
};

pub const TouchFrame = struct {
    timestamp: u16 = 0,
    scan_time: u8 = 0,
    count: u8 = 0,
    out_of_bounds_dropped: u8 = 0,
    contacts: [max_contacts]Contact = @splat(.{}),
    palm_rejected: bool = false,

    pub fn activeSlice(self: *const TouchFrame) []const Contact {
        return self.contacts[0..self.count];
    }

    pub fn slice(self: *const TouchFrame) []const Contact {
        return self.activeSlice();
    }
};

pub const ContactPhase = enum(u8) {
    down,
    move,
    up,
    cancelled,
};

pub const TrackedContact = struct {
    active: bool = false,
    id: u8 = 0,
    start_x: u16 = 0,
    start_y: u16 = 0,
    x: u16 = 0,
    y: u16 = 0,
    pressure: u8 = 0,
    down_ms: u64 = 0,
    phase: ContactPhase = .up,
};

pub const GestureKind = enum(u8) {
    none,
    tap,
    double_tap,
    long_press,
    pinch_zoom,
    edge_swipe_top,
    edge_swipe_bottom,
    edge_swipe_left,
    edge_swipe_right,
    swipe_left,
    swipe_right,
    swipe_up,
    swipe_down,
    palm_suppressed,
};

pub const GestureEvent = struct {
    kind: GestureKind = .none,
    x: u16 = 0,
    y: u16 = 0,
    dx: i16 = 0,
    dy: i16 = 0,
    /// Pinch zoom scale in permille (`1000` = 1.0x, `>1000` zoom in, `<1000` zoom out).
    scale_permille: u16 = 1000,
};

pub const PalmConfig = struct {
    max_major: u8 = 40,
    max_minor: u8 = 40,
    max_pressure: u8 = 240,
    /// Simultaneous touches at or above this count trigger palm suppression.
    palm_contact_count: u8 = 4,
};

pub const GestureConfig = struct {
    panel_width: u16 = default_panel_width,
    panel_height: u16 = default_panel_height,
    tap_max_ms: u32 = 300,
    tap_max_move_px: u16 = 28,
    double_tap_window_ms: u32 = 380,
    double_tap_max_dist_px: u16 = 48,
    long_press_ms: u32 = 550,
    swipe_min_px: u16 = 70,
    edge_zone_px: u16 = 48,
    pinch_min_delta_px: u16 = 24,
    palm: PalmConfig = .{},
};

/// Serialize a TT21100 HID touch packet matching `bsikar/ra8-dap-ereader/emu/ics/tt21100.zig`.
pub fn encodeReport(contacts: []const Contact, timestamp: u16, out: []u8) Error!usize {
    if (out.len < header_bytes) return Error.MalformedReport;
    const count: usize = @min(contacts.len, max_contacts);
    const total: usize = header_bytes + count * record_bytes;
    if (out.len < total) return Error.MalformedReport;

    const total_u16: u16 = @intCast(total);
    out[0] = @truncate(total_u16 & 0xFF);
    out[1] = @truncate(total_u16 >> 8);
    out[2] = touch_report_id;
    out[3] = @truncate(timestamp & 0xFF);
    out[4] = @truncate(timestamp >> 8);
    out[5] = @as(u8, @intCast(count)) & 0x1F;
    out[6] = @intCast(count);

    var pos: usize = header_bytes;
    for (contacts[0..count]) |c| {
        out[pos + 0] = 0x00;
        out[pos + 1] = c.id & 0x1F;
        out[pos + 2] = @truncate(c.x & 0xFF);
        out[pos + 3] = @truncate(c.x >> 8);
        out[pos + 4] = @truncate(c.y & 0xFF);
        out[pos + 5] = @truncate(c.y >> 8);
        out[pos + 6] = c.pressure;
        out[pos + 7] = c.major;
        out[pos + 8] = c.minor;
        out[pos + 9] = c.orientation;
        pos += record_bytes;
    }
    return total;
}

/// Decode a bounded TT21100 HID touch report with configurable coordinate
/// transforms, bounds policy, hardware palm flag, and button-report filtering.
pub fn decodeReportWithConfig(raw: []const u8, cfg: DecodeConfig) Error!?TouchFrame {
    if (raw.len < 2) return Error.MalformedReport;
    const total_len: u16 = @as(u16, raw[0]) | (@as(u16, raw[1]) << 8);
    if (total_len == 0 or total_len == 2) return null;
    if (total_len < 3 or total_len > raw.len) return Error.MalformedReport;
    if (raw[2] == report_id_button) return null;
    if (total_len < header_bytes) return Error.MalformedReport;
    if (raw[2] != touch_report_id) return Error.UnsupportedReportId;

    const record_flags = raw[5];
    const hw_palm = (record_flags & 0x20) != 0;
    const flag_count: usize = record_flags & 0x1F;
    const declared_count: usize = if (flag_count != 0) flag_count else raw[6];
    if (declared_count > max_contacts) return Error.MalformedReport;
    if (header_bytes + declared_count * record_bytes > total_len) return Error.MalformedReport;

    var frame: TouchFrame = .{
        .timestamp = @as(u16, raw[3]) | (@as(u16, raw[4]) << 8),
        .scan_time = raw[6],
        .palm_rejected = hw_palm,
    };

    const max_x: u16 = if (cfg.panel_width > 0) cfg.panel_width - 1 else 0;
    const max_y: u16 = if (cfg.panel_height > 0) cfg.panel_height - 1 else 0;

    var pos: usize = header_bytes;
    for (0..declared_count) |_| {
        const rec = raw[pos .. pos + record_bytes];
        const major = rec[7];
        if (cfg.palm_major_threshold > 0 and major >= cfg.palm_major_threshold) {
            frame.palm_rejected = true;
        }
        const raw_x: u16 = @as(u16, rec[2]) | (@as(u16, rec[3]) << 8);
        const raw_y: u16 = @as(u16, rec[4]) | (@as(u16, rec[5]) << 8);
        var x = if (cfg.swap_xy) raw_y else raw_x;
        var y = if (cfg.swap_xy) raw_x else raw_y;

        if (x >= cfg.panel_width or y >= cfg.panel_height) {
            switch (cfg.bounds_policy) {
                .reject => {
                    frame.out_of_bounds_dropped += 1;
                    pos += record_bytes;
                    continue;
                },
                .clamp => {
                    x = @min(x, max_x);
                    y = @min(y, max_y);
                },
            }
        }
        if (cfg.invert_x and cfg.panel_width > 0) x = max_x - x;
        if (cfg.invert_y and cfg.panel_height > 0) y = max_y - y;

        frame.contacts[frame.count] = .{
            .id = rec[1] & 0x1F,
            .touch_type = @fromBackingInt(@as(u3, @truncate(rec[0] & 0x07))),
            .event_id = @fromBackingInt(@as(u2, @truncate((rec[1] >> 5) & 0x03))),
            .tip_down = (rec[1] & 0x80) != 0,
            .x = x,
            .y = y,
            .pressure = rec[6],
            .major = major,
            .minor = rec[8],
            .orientation = rec[9],
        };
        frame.count += 1;
        pos += record_bytes;
    }

    if (frame.palm_rejected and cfg.suppress_contacts_on_palm) {
        frame.count = 0;
    }
    return frame;
}

/// Decode a bounded TT21100 HID touch report with coordinate clamping and validation.
pub fn decodeReport(raw: []const u8, panel_w: u16, panel_h: u16) Error!?TouchFrame {
    return decodeReportWithConfig(raw, .{
        .panel_width = panel_w,
        .panel_height = panel_h,
        .bounds_policy = .clamp,
    });
}

fn absDiffU16(a: u16, b: u16) u16 {
    return if (a >= b) a - b else b - a;
}

fn isqrtU64(n: u64) u32 {
    if (n == 0) return 0;
    var x: u64 = n;
    var y: u64 = (x + 1) >> 1;
    while (y < x) {
        x = y;
        y = (x + n / x) >> 1;
    }
    return @intCast(x);
}

fn distancePx(x0: u16, y0: u16, x1: u16, y1: u16) u32 {
    const dx: u64 = absDiffU16(x0, x1);
    const dy: u64 = absDiffU16(y0, y1);
    return isqrtU64(dx * dx + dy * dy);
}

/// Stateful contact tracker, palm suppressor, and multi-touch gesture recognizer.
pub const GestureRecognizer = struct {
    cfg: GestureConfig = .{},
    slots: [max_contacts]TrackedContact = @splat(.{}),
    palm_latched: bool = false,
    single_active: bool = false,
    single_id: u8 = 0,
    single_start_x: u16 = 0,
    single_start_y: u16 = 0,
    single_last_x: u16 = 0,
    single_last_y: u16 = 0,
    single_start_ms: u64 = 0,
    single_max_move: u16 = 0,
    long_press_emitted: bool = false,
    had_multi_touch: bool = false,
    pinch_active: bool = false,
    pinch_start_dist: u32 = 0,
    last_tap_valid: bool = false,
    last_tap_ms: u64 = 0,
    last_tap_x: u16 = 0,
    last_tap_y: u16 = 0,

    pub fn init(cfg: GestureConfig) GestureRecognizer {
        return .{ .cfg = cfg };
    }

    pub fn activeContactCount(self: GestureRecognizer) usize {
        var n: usize = 0;
        for (self.slots) |s| {
            if (s.active) n += 1;
        }
        return n;
    }

    pub fn findContact(self: GestureRecognizer, id: u8) ?TrackedContact {
        for (self.slots) |s| {
            if (s.active and s.id == id) return s;
        }
        return null;
    }

    fn isPalmFrame(self: GestureRecognizer, frame: TouchFrame) bool {
        if (frame.count >= self.cfg.palm.palm_contact_count) return true;
        for (frame.activeSlice()) |c| {
            if (c.major >= self.cfg.palm.max_major or
                c.minor >= self.cfg.palm.max_minor or
                c.pressure >= self.cfg.palm.max_pressure)
            {
                return true;
            }
        }
        return false;
    }

    fn cancelAllTracking(self: *GestureRecognizer) void {
        for (&self.slots) |*s| {
            if (s.active) {
                s.active = false;
                s.phase = .cancelled;
            }
        }
        self.single_active = false;
        self.pinch_active = false;
        self.long_press_emitted = false;
    }

    /// Process a decoded `TouchFrame` at monotonic `now_ms` and return any recognized gesture.
    pub fn processFrame(self: *GestureRecognizer, frame: TouchFrame, now_ms: u64) GestureEvent {
        if (frame.count == 0) {
            if (self.palm_latched) {
                self.palm_latched = false;
                self.cancelAllTracking();
                return .{};
            }
            const ev = self.finishTouchUp(now_ms);
            for (&self.slots) |*s| {
                if (s.active) {
                    s.active = false;
                    s.phase = .up;
                }
            }
            self.single_active = false;
            self.pinch_active = false;
            self.had_multi_touch = false;
            self.long_press_emitted = false;
            return ev;
        }

        if (self.palm_latched or self.isPalmFrame(frame)) {
            const newly_suppressed = !self.palm_latched;
            self.palm_latched = true;
            self.cancelAllTracking();
            return if (newly_suppressed) .{ .kind = .palm_suppressed } else .{};
        }

        self.updateSlots(frame, now_ms);

        // Two-finger pinch-zoom detection.
        if (frame.count == 2) {
            self.had_multi_touch = true;
            self.single_active = false;
            const c0 = frame.contacts[0];
            const c1 = frame.contacts[1];
            const dist = distancePx(c0.x, c0.y, c1.x, c1.y);
            if (!self.pinch_active) {
                self.pinch_active = true;
                self.pinch_start_dist = @max(dist, 1);
                return .{};
            }
            const diff = if (dist >= self.pinch_start_dist) dist - self.pinch_start_dist else self.pinch_start_dist - dist;
            if (diff >= self.cfg.pinch_min_delta_px) {
                const scale_u64 = (@as(u64, dist) * 1000) / self.pinch_start_dist;
                const scale: u16 = @intCast(std.math.clamp(scale_u64, 250, 4000));
                const cx: u16 = @intCast((@as(u32, c0.x) + c1.x) / 2);
                const cy: u16 = @intCast((@as(u32, c0.y) + c1.y) / 2);
                const delta_i: i16 = @intCast(std.math.clamp(@as(i32, @intCast(dist)) - @as(i32, @intCast(self.pinch_start_dist)), -32000, 32000));
                self.pinch_start_dist = @max(dist, 1);
                return .{
                    .kind = .pinch_zoom,
                    .x = cx,
                    .y = cy,
                    .dx = delta_i,
                    .scale_permille = scale,
                };
            }
            return .{};
        }

        if (frame.count > 2) {
            self.had_multi_touch = true;
            self.single_active = false;
            self.pinch_active = false;
            return .{};
        }

        // Single-finger contact tracking.
        const c = frame.contacts[0];
        if (!self.single_active or self.single_id != c.id) {
            if (!self.had_multi_touch) {
                self.single_active = true;
                self.single_id = c.id;
                self.single_start_x = c.x;
                self.single_start_y = c.y;
                self.single_last_x = c.x;
                self.single_last_y = c.y;
                self.single_start_ms = now_ms;
                self.single_max_move = 0;
                self.long_press_emitted = false;
            }
            return .{};
        }

        self.single_last_x = c.x;
        self.single_last_y = c.y;
        const move_px: u16 = @intCast(@min(distancePx(self.single_start_x, self.single_start_y, c.x, c.y), 65535));
        if (move_px > self.single_max_move) self.single_max_move = move_px;

        if (!self.long_press_emitted and
            self.single_max_move <= self.cfg.tap_max_move_px and
            (now_ms -| self.single_start_ms >= self.cfg.long_press_ms))
        {
            self.long_press_emitted = true;
            return .{
                .kind = .long_press,
                .x = c.x,
                .y = c.y,
            };
        }
        return .{};
    }

    fn updateSlots(self: *GestureRecognizer, frame: TouchFrame, now_ms: u64) void {
        var seen: [max_contacts]bool = @splat(false);
        for (frame.activeSlice()) |c| {
            var matched = false;
            for (&self.slots, 0..) |*slot, idx| {
                if (slot.active and slot.id == c.id) {
                    slot.x = c.x;
                    slot.y = c.y;
                    slot.pressure = c.pressure;
                    slot.phase = .move;
                    seen[idx] = true;
                    matched = true;
                    break;
                }
            }
            if (!matched) {
                for (&self.slots, 0..) |*slot, idx| {
                    if (!slot.active) {
                        slot.* = .{
                            .active = true,
                            .id = c.id,
                            .start_x = c.x,
                            .start_y = c.y,
                            .x = c.x,
                            .y = c.y,
                            .pressure = c.pressure,
                            .down_ms = now_ms,
                            .phase = .down,
                        };
                        seen[idx] = true;
                        break;
                    }
                }
            }
        }
        for (&self.slots, 0..) |*slot, idx| {
            if (slot.active and !seen[idx]) {
                slot.active = false;
                slot.phase = .up;
            }
        }
    }

    fn finishTouchUp(self: *GestureRecognizer, now_ms: u64) GestureEvent {
        if (!self.single_active or self.had_multi_touch or self.long_press_emitted) return .{};

        const dx: i16 = @as(i16, @intCast(self.single_last_x)) - @as(i16, @intCast(self.single_start_x));
        const dy: i16 = @as(i16, @intCast(self.single_last_y)) - @as(i16, @intCast(self.single_start_y));
        const adx: u16 = absDiffU16(self.single_last_x, self.single_start_x);
        const ady: u16 = absDiffU16(self.single_last_y, self.single_start_y);
        const duration = now_ms -| self.single_start_ms;

        // Swipe & edge-swipe classification.
        if (adx >= self.cfg.swipe_min_px or ady >= self.cfg.swipe_min_px) {
            self.last_tap_valid = false;
            if (ady > adx) {
                if (dy > 0 and self.single_start_y <= self.cfg.edge_zone_px) {
                    return .{ .kind = .edge_swipe_top, .x = self.single_last_x, .y = self.single_last_y, .dx = dx, .dy = dy };
                }
                if (dy < 0 and self.single_start_y + self.cfg.edge_zone_px >= self.cfg.panel_height) {
                    return .{ .kind = .edge_swipe_bottom, .x = self.single_last_x, .y = self.single_last_y, .dx = dx, .dy = dy };
                }
                return .{ .kind = if (dy > 0) .swipe_down else .swipe_up, .x = self.single_last_x, .y = self.single_last_y, .dx = dx, .dy = dy };
            } else {
                if (dx > 0 and self.single_start_x <= self.cfg.edge_zone_px) {
                    return .{ .kind = .edge_swipe_left, .x = self.single_last_x, .y = self.single_last_y, .dx = dx, .dy = dy };
                }
                if (dx < 0 and self.single_start_x + self.cfg.edge_zone_px >= self.cfg.panel_width) {
                    return .{ .kind = .edge_swipe_right, .x = self.single_last_x, .y = self.single_last_y, .dx = dx, .dy = dy };
                }
                return .{ .kind = if (dx > 0) .swipe_right else .swipe_left, .x = self.single_last_x, .y = self.single_last_y, .dx = dx, .dy = dy };
            }
        }

        // Tap / Double-tap classification.
        if (duration <= self.cfg.tap_max_ms and self.single_max_move <= self.cfg.tap_max_move_px) {
            if (self.last_tap_valid and
                (now_ms -| self.last_tap_ms <= self.cfg.double_tap_window_ms) and
                distancePx(self.last_tap_x, self.last_tap_y, self.single_last_x, self.single_last_y) <= self.cfg.double_tap_max_dist_px)
            {
                self.last_tap_valid = false;
                return .{ .kind = .double_tap, .x = self.single_last_x, .y = self.single_last_y };
            }
            self.last_tap_valid = true;
            self.last_tap_ms = now_ms;
            self.last_tap_x = self.single_last_x;
            self.last_tap_y = self.single_last_y;
            return .{ .kind = .tap, .x = self.single_last_x, .y = self.single_last_y };
        }

        return .{};
    }
};

pub const Tt21100 = struct {
    i2c: bus.I2cBus,
    clock: bus.Clock,
    addr: u7 = default_addr,
    pwr_en: ?bus.GpioPin = null,
    xres_n: ?bus.GpioPin = null,
    int_n: ?bus.GpioPin = null,
    powered: bool = false,
    irq_pending: bool = false,
    gestures: GestureRecognizer = .{},

    pub fn init(
        i2c: bus.I2cBus,
        clock: bus.Clock,
        addr: u7,
        pwr_en: ?bus.GpioPin,
        xres_n: ?bus.GpioPin,
        int_n: ?bus.GpioPin,
        cfg: GestureConfig,
    ) Tt21100 {
        return .{
            .i2c = i2c,
            .clock = clock,
            .addr = addr,
            .pwr_en = pwr_en,
            .xres_n = xres_n,
            .int_n = int_n,
            .gestures = GestureRecognizer.init(cfg),
        };
    }

    /// Respect 1.8V `I_off` sequencing: hold `TP_XRES_N` LOW -> assert `TP_PWR_EN`
    /// -> settle 10 ms -> release `TP_XRES_N` HIGH -> wait 50 ms boot.
    pub fn powerOn(self: *Tt21100) Error!void {
        if (self.xres_n) |pin| try pin.write(.low);
        if (self.pwr_en) |pin| try pin.write(.high);
        self.clock.delayMs(10);
        if (self.xres_n) |pin| try pin.write(.high);
        self.clock.delayMs(50);
        self.powered = true;
    }

    /// Safe `I_off` shutdown: assert `TP_XRES_N` LOW before cutting `TP_PWR_EN`.
    pub fn powerOff(self: *Tt21100) Error!void {
        if (self.xres_n) |pin| try pin.write(.low);
        self.clock.delayMs(2);
        if (self.pwr_en) |pin| try pin.write(.low);
        self.powered = false;
        self.gestures.cancelAllTracking();
    }

    pub fn hasInterrupt(self: Tt21100) Error!bool {
        if (!self.powered) return false;
        const pin = self.int_n orelse return true;
        return pin.isLow();
    }

    /// Read and decode one bounded TT21100 HID report from I2C.
    pub fn readFrame(self: *Tt21100) Error!?TouchFrame {
        if (!self.powered) return Error.PoweredOff;
        var raw: [max_report_bytes]u8 = @splat(0);
        try self.i2c.read(self.addr, &raw);
        var frame = (try decodeReport(&raw, self.gestures.cfg.panel_width, self.gestures.cfg.panel_height)) orelse return null;
        if (self.gestures.isPalmFrame(frame)) frame.palm_rejected = true;
        return frame;
    }

    /// Pulse `TP_XRES_N` while rails remain powered.
    pub fn hardReset(self: *Tt21100) Error!void {
        if (!self.powered) return Error.PoweredOff;
        if (self.xres_n) |pin| try pin.write(.low);
        self.clock.delayMs(5);
        if (self.xres_n) |pin| try pin.write(.high);
        self.clock.delayMs(50);
        self.irq_pending = false;
        self.gestures.cancelAllTracking();
    }

    /// ISR-safe edge notification latching a pending touch interrupt for deferred service.
    pub fn onIrqEdge(self: *Tt21100) void {
        self.irq_pending = true;
    }

    /// Drain up to `min(out_frames.len, max_drain_packets)` pending IRQ frames.
    pub fn handleIrq(self: *Tt21100, out_frames: []TouchFrame) Error!usize {
        if (!self.powered) return Error.PoweredOff;
        if (out_frames.len == 0) return 0;

        var produced: usize = 0;
        var attempts: usize = 0;
        const max_drain: usize = 8;
        const limit = @min(out_frames.len, max_drain);

        while (attempts < max_drain and produced < limit) : (attempts += 1) {
            const asserted = try self.hasInterrupt();
            if (!asserted and !self.irq_pending) break;
            self.irq_pending = false;

            if (try self.readFrame()) |frame| {
                out_frames[produced] = frame;
                produced += 1;
            }
        }
        return produced;
    }

    /// Poll I2C when `TP_INT_N` is asserted (or unpinned) and advance gesture state.
    pub fn pollGesture(self: *Tt21100) Error!GestureEvent {
        if (!(try self.hasInterrupt())) return .{};
        const frame = (try self.readFrame()) orelse return .{};
        return self.gestures.processFrame(frame, self.clock.nowMs());
    }
};

/// Compatibility alias for consumers importing `tt21100.Driver`.
pub const Driver = Tt21100;

test "tt21100 encodes and decodes emulator-compatible 10-contact HID reports with bounds clamping" {
    const in_contacts = [_]Contact{
        .{ .id = 0, .x = 520, .y = 910, .pressure = 200, .major = 8, .minor = 8 },
        .{ .id = 3, .x = 2000, .y = 3000, .pressure = 180, .major = 9, .minor = 7 },
    };
    var pkt: [64]u8 = @splat(0);
    const n = try encodeReport(&in_contacts, 0x1234, &pkt);
    try std.testing.expectEqual(@as(usize, 27), n);

    const frame = (try decodeReport(pkt[0..n], default_panel_width, default_panel_height)).?;
    try std.testing.expectEqual(@as(u16, 0x1234), frame.timestamp);
    try std.testing.expectEqual(@as(u8, 2), frame.count);
    try std.testing.expectEqual(@as(u16, 520), frame.contacts[0].x);
    try std.testing.expectEqual(@as(u16, 910), frame.contacts[0].y);
    try std.testing.expectEqual(@as(u8, 3), frame.contacts[1].id);
    try std.testing.expectEqual(@as(u16, default_panel_width - 1), frame.contacts[1].x);
    try std.testing.expectEqual(@as(u16, default_panel_height - 1), frame.contacts[1].y);

    // Reject truncated and unknown report ID packets.
    try std.testing.expectError(Error.MalformedReport, decodeReport(&.{ 27, 0, 1, 0, 0, 2, 2 }, 1072, 1448));
    try std.testing.expectError(Error.UnsupportedReportId, decodeReport(&.{ 7, 0, 0x99, 0, 0, 0, 0 }, 1072, 1448));
}

test "tt21100 recognizes tap, double-tap, long-press, pinch-zoom, edge swipes, and rejects palms" {
    var g = GestureRecognizer.init(.{});

    // Tap + Double-tap.
    _ = g.processFrame(.{ .count = 1, .contacts = .{ .{ .id = 1, .x = 300, .y = 400, .major = 8, .minor = 8, .pressure = 100 }, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{} } }, 100);
    const ev_tap = g.processFrame(.{ .count = 0 }, 180);
    try std.testing.expectEqual(GestureKind.tap, ev_tap.kind);

    _ = g.processFrame(.{ .count = 1, .contacts = .{ .{ .id = 2, .x = 310, .y = 405, .major = 8, .minor = 8, .pressure = 100 }, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{} } }, 320);
    const ev_dtap = g.processFrame(.{ .count = 0 }, 390);
    try std.testing.expectEqual(GestureKind.double_tap, ev_dtap.kind);

    // Long press (stationary >= 550 ms).
    _ = g.processFrame(.{ .count = 1, .contacts = .{ .{ .id = 3, .x = 500, .y = 500, .major = 8, .minor = 8, .pressure = 100 }, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{} } }, 1000);
    const ev_lp = g.processFrame(.{ .count = 1, .contacts = .{ .{ .id = 3, .x = 504, .y = 502, .major = 8, .minor = 8, .pressure = 100 }, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{} } }, 1600);
    try std.testing.expectEqual(GestureKind.long_press, ev_lp.kind);
    _ = g.processFrame(.{ .count = 0 }, 1700);

    // Top edge swipe down -> QuickShade.
    _ = g.processFrame(.{ .count = 1, .contacts = .{ .{ .id = 4, .x = 500, .y = 12, .major = 8, .minor = 8, .pressure = 100 }, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{} } }, 2000);
    _ = g.processFrame(.{ .count = 1, .contacts = .{ .{ .id = 4, .x = 505, .y = 220, .major = 8, .minor = 8, .pressure = 100 }, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{} } }, 2120);
    const ev_edge = g.processFrame(.{ .count = 0 }, 2150);
    try std.testing.expectEqual(GestureKind.edge_swipe_top, ev_edge.kind);

    // Pinch zoom out -> scale > 1000 permille.
    _ = g.processFrame(.{
        .count = 2,
        .contacts = .{
            .{ .id = 0, .x = 400, .y = 600, .major = 8, .minor = 8, .pressure = 100 },
            .{ .id = 1, .x = 500, .y = 600, .major = 8, .minor = 8, .pressure = 100 },
            .{},
            .{},
            .{},
            .{},
            .{},
            .{},
            .{},
            .{},
        },
    }, 3000);
    const ev_pinch = g.processFrame(.{
        .count = 2,
        .contacts = .{
            .{ .id = 0, .x = 350, .y = 600, .major = 8, .minor = 8, .pressure = 100 },
            .{ .id = 1, .x = 550, .y = 600, .major = 8, .minor = 8, .pressure = 100 },
            .{},
            .{},
            .{},
            .{},
            .{},
            .{},
            .{},
            .{},
        },
    }, 3050);
    try std.testing.expectEqual(GestureKind.pinch_zoom, ev_pinch.kind);
    try std.testing.expectEqual(@as(u16, 2000), ev_pinch.scale_permille);
    _ = g.processFrame(.{ .count = 0 }, 3100);

    // Palm rejection (major >= 40) suppresses until full lift.
    const ev_palm = g.processFrame(.{ .count = 1, .contacts = .{ .{ .id = 5, .x = 600, .y = 700, .major = 55, .minor = 30, .pressure = 150 }, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{}, .{} } }, 4000);
    try std.testing.expectEqual(GestureKind.palm_suppressed, ev_palm.kind);
    try std.testing.expectEqual(GestureKind.none, g.processFrame(.{ .count = 0 }, 4050).kind);
}

test "tt21100 driver enforces powerOn/powerOff I_off sequence and polls mock I2C packets" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    dev.stream_mode = true;

    var pwr_en = mock.MockGpio{ .level = .low };
    var xres_n = mock.MockGpio{ .level = .low };
    var int_n = mock.MockGpio{ .level = .high };
    var clk = mock.MockClock{};

    var tp = Tt21100.init(m.interface(), clk.interface(), default_addr, pwr_en.interface(), xres_n.interface(), int_n.interface(), .{});
    try std.testing.expectError(Error.PoweredOff, tp.readFrame());

    try tp.powerOn();
    try std.testing.expectEqual(bus.GpioLevel.high, pwr_en.level);
    try std.testing.expectEqual(bus.GpioLevel.high, xres_n.level);
    try std.testing.expectEqual(@as(u64, 60), clk.total_delayed_ms);

    var pkt: [64]u8 = @splat(0);
    const n1 = try encodeReport(&.{.{ .id = 0, .x = 10, .y = 500, .pressure = 120, .major = 8, .minor = 8 }}, 1, &pkt);
    dev.setStreamPacket(pkt[0..n1]);
    int_n.level = .low;
    _ = try tp.pollGesture();

    clk.advance(80);
    const n2 = try encodeReport(&.{.{ .id = 0, .x = 160, .y = 505, .pressure = 120, .major = 8, .minor = 8 }}, 2, &pkt);
    dev.setStreamPacket(pkt[0..n2]);
    _ = try tp.pollGesture();

    clk.advance(20);
    const n3 = try encodeReport(&.{}, 3, &pkt);
    dev.setStreamPacket(pkt[0..n3]);
    const ev = try tp.pollGesture();
    try std.testing.expectEqual(GestureKind.edge_swipe_left, ev.kind);

    try tp.powerOff();
    try std.testing.expectEqual(bus.GpioLevel.low, xres_n.level);
    try std.testing.expectEqual(bus.GpioLevel.low, pwr_en.level);
}

test "tt21100 canonical decoder supports bounds reject, coordinate transforms, button skip, hw palm bit, and hardReset" {
    var pkt: [max_report_bytes]u8 = @splat(0);
    const n = try encodeReport(&.{
        .{ .id = 1, .x = 100, .y = 200, .pressure = 50, .major = 10, .minor = 8 },
        .{ .id = 2, .x = 2000, .y = 3000, .pressure = 40, .major = 8, .minor = 8 },
    }, 0x42, &pkt);

    const rejected = (try decodeReportWithConfig(pkt[0..n], .{
        .panel_width = 1072,
        .panel_height = 1448,
        .bounds_policy = .reject,
        .invert_x = true,
        .invert_y = true,
    })).?;
    try std.testing.expectEqual(@as(u8, 1), rejected.count);
    try std.testing.expectEqual(@as(u8, 1), rejected.out_of_bounds_dropped);
    try std.testing.expectEqual(@as(u16, 971), rejected.contacts[0].x);
    try std.testing.expectEqual(@as(u16, 1247), rejected.contacts[0].y);

    // Hardware palm flag bit (bit 5 of byte 5) suppresses contacts when configured.
    pkt[5] |= 0x20;
    const palm_frame = (try decodeReportWithConfig(pkt[0..n], .{
        .suppress_contacts_on_palm = true,
    })).?;
    try std.testing.expect(palm_frame.palm_rejected);
    try std.testing.expectEqual(@as(u8, 0), palm_frame.count);

    // Button report (0x03) returns null cleanly.
    try std.testing.expectEqual(@as(?TouchFrame, null), try decodeReport(&.{ 0x05, 0x00, report_id_button, 0x01, 0x00 }, 1072, 1448));

    // hardReset fails while powered off and succeeds once powered on.
    var m = mock.MockI2c{};
    _ = m.addDevice(default_addr);
    var pwr_en = mock.MockGpio{ .level = .low };
    var xres_n = mock.MockGpio{ .level = .low };
    var int_n = mock.MockGpio{ .level = .high };
    var clk = mock.MockClock{};
    var tp = Tt21100.init(m.interface(), clk.interface(), default_addr, pwr_en.interface(), xres_n.interface(), int_n.interface(), .{});
    try std.testing.expectError(Error.PoweredOff, tp.hardReset());
    try tp.powerOn();
    try tp.hardReset();
    try std.testing.expectEqual(bus.GpioLevel.high, xres_n.level);
}
