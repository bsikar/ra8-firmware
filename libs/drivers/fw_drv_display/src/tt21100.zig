//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Parade TT21100 (`TT21100-56LQI44`) capacitive touch controller I2C driver
//! (`0x24` on `I2C_SENS` / `IIC0_A`, behind `PCA9306DCUR` and 2x `SN74AXC1T45DBVR`
//! `I_off`-rated 1.8V level translators).
//!
//! Enforces strict 1.8V `I_off` power-rail enable/reset sequencing, decodes
//! multi-touch HID-over-I2C frames (up to 10 contacts, zero heap), performs
//! palm rejection and panel-bounds validation, and provides a bounded IRQ handler.

const std = @import("std");
const bus = @import("bus.zig");
const mock_bus = @import("mock_bus.zig");

/// 7-bit I2C address of Parade TT21100 on `I2C_SENS` (behind `U304 PCA9306DCUR`).
pub const default_addr: u7 = 0x24;

/// Maximum simultaneous touch contacts decoded per frame.
pub const max_contacts: usize = 10;

/// Parade TT21100 HID-over-I2C report IDs.
pub const report_id_touch: u8 = 0x01;
pub const report_id_button: u8 = 0x03;

/// Fixed packet framing dimensions.
pub const touch_header_len: usize = 7;
pub const touch_record_len: usize = 10;
pub const max_packet_len: usize = touch_header_len + (max_contacts * touch_record_len);

/// Default ED060KHE panel coordinate bounds.
pub const default_panel_width: u16 = 1072;
pub const default_panel_height: u16 = 1448;

/// Contact classification reported by TT21100 firmware.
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

/// Contact lifecycle event ID.
pub const EventId = enum(u2) {
    no_event = 0,
    touchdown = 1,
    move = 2,
    liftoff = 3,
};

/// Action taken when a decoded touch point exceeds `(panel_width, panel_height)`.
pub const BoundsPolicy = enum {
    /// Drop the out-of-bounds contact and increment `out_of_bounds_dropped`.
    reject,
    /// Clamp `(x, y)` into `[0, panel_width - 1] × [0, panel_height - 1]`.
    clamp,
};

/// Single decoded multi-touch contact.
pub const Contact = struct {
    track_id: u5,
    touch_type: TouchType,
    event_id: EventId,
    tip_down: bool,
    x: u16,
    y: u16,
    pressure: u8,
    major_axis: u8,
    minor_axis: u8,
    orientation: i8,
};

/// Decoded multi-touch frame from TT21100.
pub const TouchFrame = struct {
    timestamp: u16 = 0,
    scan_time: u8 = 0,
    palm_detected: bool = false,
    out_of_bounds_dropped: u8 = 0,
    count: u8 = 0,
    contacts: [max_contacts]Contact = undefined,

    pub fn slice(self: *const TouchFrame) []const Contact {
        return self.contacts[0..self.count];
    }
};

/// TT21100 driver configuration.
pub const Config = struct {
    addr: u7 = default_addr,
    panel_width: u16 = default_panel_width,
    panel_height: u16 = default_panel_height,
    bounds_policy: BoundsPolicy = .reject,
    /// Contacts with `major_axis >= palm_major_threshold` trigger palm rejection (`0` disables size check).
    palm_major_threshold: u8 = 64,
    /// Drop all contacts in a frame whenever palm is detected.
    suppress_contacts_on_palm: bool = true,
    swap_xy: bool = false,
    invert_x: bool = false,
    invert_y: bool = false,
    /// `VDD_TOUCH_1V8` + `VDDA_TP` + `PCA9306` settle delay before releasing `XRES_N`.
    rail_settle_ms: u32 = 15,
    /// Minimum `XRES_N` active-low hold time during hard reset.
    reset_hold_ms: u32 = 5,
    /// Controller POST boot time after releasing `XRES_N` before first I2C transaction.
    boot_settle_ms: u32 = 50,
    /// Bounded packet drain per `handleIrq` invocation.
    max_drain_packets: usize = 8,
};

/// Packet decode errors.
pub const DecodeError = error{
    InvalidConfig,
    MalformedPacket,
    UnsupportedReportId,
};

/// Full driver error set.
pub const Error = error{
    RailDisabled,
} || DecodeError || bus.I2cError || bus.GpioError;

/// Decode a raw TT21100 multi-touch report packet (`report_id == 0x01`).
pub fn decodeTouchPacket(pkt: []const u8, cfg: Config) DecodeError!TouchFrame {
    if (cfg.panel_width == 0 or cfg.panel_height == 0) return error.InvalidConfig;
    if (pkt.len < touch_header_len) return error.MalformedPacket;

    const pkt_len = std.mem.readInt(u16, pkt[0..2], .little);
    if (pkt_len < touch_header_len or pkt_len > pkt.len) return error.MalformedPacket;
    if (pkt[2] != report_id_touch) return error.UnsupportedReportId;

    const record_flags = pkt[5];
    const raw_count: usize = record_flags & 0x1F;
    const hw_palm = (record_flags & 0x20) != 0;

    const expected_len: usize = touch_header_len + raw_count * touch_record_len;
    if (raw_count > max_contacts or pkt_len < expected_len) {
        return error.MalformedPacket;
    }

    var frame = TouchFrame{
        .timestamp = std.mem.readInt(u16, pkt[3..5], .little),
        .scan_time = pkt[6],
        .palm_detected = hw_palm,
    };

    var i: usize = 0;
    while (i < raw_count) : (i += 1) {
        const rec = pkt[touch_header_len + i * touch_record_len ..][0..touch_record_len];
        const major = rec[7];
        if (cfg.palm_major_threshold > 0 and major >= cfg.palm_major_threshold) {
            frame.palm_detected = true;
        }

        const raw_x = std.mem.readInt(u16, rec[2..4], .little);
        const raw_y = std.mem.readInt(u16, rec[4..6], .little);
        var x = if (cfg.swap_xy) raw_y else raw_x;
        var y = if (cfg.swap_xy) raw_x else raw_y;

        if (x >= cfg.panel_width or y >= cfg.panel_height) {
            switch (cfg.bounds_policy) {
                .reject => {
                    frame.out_of_bounds_dropped += 1;
                    continue;
                },
                .clamp => {
                    x = @min(x, cfg.panel_width - 1);
                    y = @min(y, cfg.panel_height - 1);
                },
            }
        }

        if (cfg.invert_x) x = (cfg.panel_width - 1) - x;
        if (cfg.invert_y) y = (cfg.panel_height - 1) - y;

        frame.contacts[frame.count] = .{
            .touch_type = @fromBackingInt(@intCast(@as(u3, @truncate(rec[0] & 0x07)))),
            .tip_down = (rec[1] & 0x80) != 0,
            .event_id = @fromBackingInt(@intCast(@as(u2, @truncate((rec[1] >> 5) & 0x03)))),
            .track_id = @truncate(rec[1] & 0x1F),
            .x = x,
            .y = y,
            .pressure = rec[6],
            .major_axis = major,
            .minor_axis = rec[8],
            .orientation = @bitCast(rec[9]),
        };
        frame.count += 1;
    }

    if (frame.palm_detected and cfg.suppress_contacts_on_palm) {
        frame.count = 0;
    }

    return frame;
}

/// Parade TT21100 capacitive touch controller driver.
pub const Driver = struct {
    i2c: bus.I2cBus,
    pwr_en: bus.GpioPin,
    xres_n: bus.GpioPin,
    int_n: bus.GpioPin,
    clock: bus.Clock,
    config: Config = .{},

    powered: bool = false,
    irq_pending: bool = false,
    frames_decoded: u32 = 0,
    malformed_packets: u32 = 0,

    /// Power up the 1.8V/3.3V touch rails and `PCA9306`/`SN74AXC1T45` `I_off`
    /// translators in strict anti-back-power sequence:
    /// `XRES_N LOW -> TP_PWR_EN HIGH -> rail settle -> XRES_N HIGH -> boot settle`.
    pub fn powerOn(self: *Driver) Error!void {
        if (self.config.panel_width == 0 or self.config.panel_height == 0) return error.InvalidConfig;
        if (self.powered) return;

        // Hold reset low BEFORE enabling rails so 1.8V side starts cleanly in reset.
        try self.xres_n.setLow();
        try self.pwr_en.setHigh();
        self.clock.delayMs(self.config.rail_settle_ms);

        // Release reset and wait controller POST before first I2C transfer.
        try self.xres_n.setHigh();
        self.clock.delayMs(self.config.boot_settle_ms);
        self.powered = true;
        self.irq_pending = false;

        // Drain up to 4 initial boot sentinel packets if INT_N is asserted.
        var drain: usize = 0;
        while (drain < 4 and try self.isIrqAsserted()) : (drain += 1) {
            _ = self.readEvent() catch break;
        }
    }

    /// Power down touch rails in strict `I_off`-safe reverse sequence:
    /// `XRES_N LOW -> 1ms -> TP_PWR_EN LOW` (isolators enter Hi-Z).
    pub fn powerOff(self: *Driver) Error!void {
        try self.xres_n.setLow();
        self.clock.delayMs(1);
        try self.pwr_en.setLow();
        self.powered = false;
        self.irq_pending = false;
    }

    /// Pulse `XRES_N` while rails remain enabled.
    pub fn hardReset(self: *Driver) Error!void {
        if (!self.powered) return error.RailDisabled;
        try self.xres_n.setLow();
        self.clock.delayMs(self.config.reset_hold_ms);
        try self.xres_n.setHigh();
        self.clock.delayMs(self.config.boot_settle_ms);
        self.irq_pending = false;
    }

    /// ISR-safe edge notification latching a pending touch interrupt for deferred service.
    pub fn onIrqEdge(self: *Driver) void {
        self.irq_pending = true;
    }

    /// Return `true` when active-low `TP_INT_N` is currently asserted.
    pub fn isIrqAsserted(self: *const Driver) Error!bool {
        if (!self.powered) return false;
        return !(try self.int_n.read());
    }

    /// Read and decode one pending HID-over-I2C report from `0x24`.
    /// Returns `null` for empty/sentinel (`len == 0` or `len == 2`) or button reports.
    pub fn readEvent(self: *Driver) Error!?TouchFrame {
        if (!self.powered) return error.RailDisabled;

        var buf: [max_packet_len]u8 = @splat(0);
        try self.i2c.read(self.config.addr, &buf);

        const pkt_len = std.mem.readInt(u16, buf[0..2], .little);
        if (pkt_len == 0 or pkt_len == 2) return null;
        if (pkt_len > max_packet_len or pkt_len < 3) {
            self.malformed_packets += 1;
            return error.MalformedPacket;
        }

        if (buf[2] == report_id_button) return null;
        const frame = decodeTouchPacket(buf[0..pkt_len], self.config) catch |err| {
            self.malformed_packets += 1;
            return err;
        };
        self.frames_decoded += 1;
        return frame;
    }

    /// Service pending touch IRQ(s), draining up to `min(out_frames.len, max_drain_packets)`.
    pub fn handleIrq(self: *Driver, out_frames: []TouchFrame) Error!usize {
        if (!self.powered) return error.RailDisabled;
        if (out_frames.len == 0) return 0;

        var produced: usize = 0;
        var attempts: usize = 0;
        const limit = @min(out_frames.len, self.config.max_drain_packets);

        while (attempts < self.config.max_drain_packets and produced < limit) : (attempts += 1) {
            const asserted = try self.isIrqAsserted();
            if (!asserted and !self.irq_pending) break;
            self.irq_pending = false;

            if (try self.readEvent()) |frame| {
                out_frames[produced] = frame;
                produced += 1;
            }
        }
        return produced;
    }
};

fn buildTouchPacket(
    buf: *[max_packet_len]u8,
    timestamp: u16,
    palm: bool,
    contacts: []const struct {
        track_id: u5,
        event: EventId,
        tip: bool,
        x: u16,
        y: u16,
        pressure: u8,
        major: u8,
    },
) []const u8 {
    @memset(buf, 0);
    const total_len: u16 = @intCast(touch_header_len + contacts.len * touch_record_len);
    std.mem.writeInt(u16, buf[0..2], total_len, .little);
    buf[2] = report_id_touch;
    std.mem.writeInt(u16, buf[3..5], timestamp, .little);
    buf[5] = @as(u8, @intCast(contacts.len)) | (if (palm) @as(u8, 0x20) else 0);
    buf[6] = 1;
    for (contacts, 0..) |c, idx| {
        const rec = buf[touch_header_len + idx * touch_record_len ..][0..touch_record_len];
        rec[0] = @backingInt(TouchType.standard_finger);
        rec[1] = (if (c.tip) @as(u8, 0x80) else 0) |
            (@as(u8, @backingInt(c.event)) << 5) |
            @as(u8, c.track_id);
        std.mem.writeInt(u16, rec[2..4], c.x, .little);
        std.mem.writeInt(u16, rec[4..6], c.y, .little);
        rec[6] = c.pressure;
        rec[7] = c.major;
        rec[8] = c.major / 2;
        rec[9] = 0;
    }
    return buf[0..total_len];
}

test "tt21100 enforces 1.8V I_off rail sequencing and blocks I2C while powered off" {
    var log = mock_bus.EventLog{};
    var clk = mock_bus.MockClock{ .log = &log };
    var pwr_en = mock_bus.MockGpio{ .id = 10, .state = false, .log = &log, .clock = &clk };
    var xres_n = mock_bus.MockGpio{ .id = 11, .state = true, .log = &log, .clock = &clk };
    var int_n = mock_bus.MockGpio{ .id = 12, .state = true, .log = &log, .clock = &clk };
    var i2c = mock_bus.MockI2c{ .log = &log, .clock = &clk };

    const dev = i2c.addDevice(default_addr);
    dev.power_gate = &pwr_en;
    dev.int_n_pin = &int_n;
    // Queue boot sentinel packet (len=0x0002) that must be drained cleanly.
    dev.enqueuePacket(&.{ 0x02, 0x00 });

    var drv = Driver{
        .i2c = i2c.interface(),
        .pwr_en = pwr_en.interface(),
        .xres_n = xres_n.interface(),
        .int_n = int_n.interface(),
        .clock = clk.interface(),
    };

    // Accessing touch before powerOn must return RailDisabled without touching I2C.
    try std.testing.expectError(error.RailDisabled, drv.readEvent());
    try std.testing.expectEqual(@as(usize, 0), i2c.tx_count);

    try drv.powerOn();
    try std.testing.expect(drv.powered);
    try std.testing.expectEqual(@as(usize, 0), dev.rx_count);

    // Verify exact order: XRES_N LOW -> TP_PWR_EN HIGH -> XRES_N HIGH -> I2C read.
    const idx_rst_lo = log.findGpioWrite(0, 11, false).?;
    const idx_pwr_hi = log.findGpioWrite(idx_rst_lo, 10, true).?;
    const idx_rst_hi = log.findGpioWrite(idx_pwr_hi, 11, true).?;
    try std.testing.expect(idx_rst_lo < idx_pwr_hi);
    try std.testing.expect(idx_pwr_hi < idx_rst_hi);
    try std.testing.expect(clk.now_ms >= 65);

    // Power-off must assert XRES_N LOW before TP_PWR_EN LOW.
    log.clear();
    try drv.powerOff();
    try std.testing.expect(!drv.powered);
    const off_rst = log.findGpioWrite(0, 11, false).?;
    const off_pwr = log.findGpioWrite(off_rst, 10, false).?;
    try std.testing.expect(off_rst < off_pwr);
    try std.testing.expectError(error.RailDisabled, drv.readEvent());
}

test "tt21100 decodes multi-touch IRQ frames, palm rejection, bounds validation, and malformed packets" {
    var clk = mock_bus.MockClock{};
    var pwr_en = mock_bus.MockGpio{ .id = 10, .state = false, .clock = &clk };
    var xres_n = mock_bus.MockGpio{ .id = 11, .state = false, .clock = &clk };
    var int_n = mock_bus.MockGpio{ .id = 12, .state = true, .clock = &clk };
    var i2c = mock_bus.MockI2c{ .clock = &clk };
    const dev = i2c.addDevice(default_addr);
    dev.power_gate = &pwr_en;
    dev.int_n_pin = &int_n;

    var drv = Driver{
        .i2c = i2c.interface(),
        .pwr_en = pwr_en.interface(),
        .xres_n = xres_n.interface(),
        .int_n = int_n.interface(),
        .clock = clk.interface(),
        .config = .{ .bounds_policy = .reject, .palm_major_threshold = 50 },
    };
    try drv.powerOn();

    // Frame 1: 2 valid fingers + 1 out-of-bounds contact (dropped).
    var pkt1: [max_packet_len]u8 = undefined;
    dev.enqueuePacket(buildTouchPacket(&pkt1, 0x1234, false, &.{
        .{ .track_id = 1, .event = .touchdown, .tip = true, .x = 120, .y = 340, .pressure = 42, .major = 12 },
        .{ .track_id = 2, .event = .move, .tip = true, .x = 900, .y = 1400, .pressure = 60, .major = 14 },
        .{ .track_id = 3, .event = .touchdown, .tip = true, .x = 1200, .y = 100, .pressure = 30, .major = 10 },
    }));

    // Frame 2: Palm-sized contact (major_axis=80 >= 50) suppresses frame contacts.
    var pkt2: [max_packet_len]u8 = undefined;
    dev.enqueuePacket(buildTouchPacket(&pkt2, 0x1235, false, &.{
        .{ .track_id = 4, .event = .touchdown, .tip = true, .x = 500, .y = 500, .pressure = 90, .major = 80 },
    }));

    drv.onIrqEdge();
    var out: [4]TouchFrame = undefined;
    const count = try drv.handleIrq(&out);
    try std.testing.expectEqual(@as(usize, 2), count);

    try std.testing.expectEqual(@as(u8, 2), out[0].count);
    try std.testing.expectEqual(@as(u8, 1), out[0].out_of_bounds_dropped);
    try std.testing.expect(!out[0].palm_detected);
    try std.testing.expectEqual(@as(u16, 120), out[0].contacts[0].x);
    try std.testing.expectEqual(@as(u16, 1400), out[0].contacts[1].y);

    try std.testing.expect(out[1].palm_detected);
    try std.testing.expectEqual(@as(u8, 0), out[1].count);

    // Clamp bounds policy keeps out-of-bounds points clamped to max panel edges.
    const clamped = try decodeTouchPacket(buildTouchPacket(&pkt1, 0x10, false, &.{
        .{ .track_id = 5, .event = .move, .tip = true, .x = 2000, .y = 3000, .pressure = 20, .major = 10 },
    }), .{ .bounds_policy = .clamp });
    try std.testing.expectEqual(@as(u8, 1), clamped.count);
    try std.testing.expectEqual(@as(u16, default_panel_width - 1), clamped.contacts[0].x);
    try std.testing.expectEqual(@as(u16, default_panel_height - 1), clamped.contacts[0].y);

    // Truncated packet must fail cleanly with MalformedPacket.
    try std.testing.expectError(error.MalformedPacket, decodeTouchPacket(&.{ 0x11, 0x00, 0x01, 0, 0, 0x02, 0 }, .{}));
}

test "tt21100 handles coordinate transforms, hardware palm bit, button skip, and hardReset" {
    var pkt: [max_packet_len]u8 = undefined;
    const raw = buildTouchPacket(&pkt, 0x42, false, &.{
        .{ .track_id = 0, .event = .touchdown, .tip = true, .x = 100, .y = 200, .pressure = 50, .major = 10 },
    });
    const xf = try decodeTouchPacket(raw, .{
        .panel_width = 1072,
        .panel_height = 1448,
        .invert_x = true,
        .invert_y = true,
    });
    try std.testing.expectEqual(@as(u16, 971), xf.contacts[0].x);
    try std.testing.expectEqual(@as(u16, 1247), xf.contacts[0].y);

    // Hardware palm flag in header suppresses all contacts when suppress_contacts_on_palm is true.
    const palm_raw = buildTouchPacket(&pkt, 0x43, true, &.{
        .{ .track_id = 1, .event = .touchdown, .tip = true, .x = 50, .y = 50, .pressure = 10, .major = 5 },
    });
    const palm_frame = try decodeTouchPacket(palm_raw, .{});
    try std.testing.expect(palm_frame.palm_detected);
    try std.testing.expectEqual(@as(u8, 0), palm_frame.count);

    // More than max_contacts (11) must be rejected as MalformedPacket.
    var bad_hdr = [_]u8{ 0x07, 0x00, report_id_touch, 0, 0, 11, 0 };
    try std.testing.expectError(error.MalformedPacket, decodeTouchPacket(&bad_hdr, .{}));

    // Button report (0x03) returns null cleanly; hardReset requires rail powered.
    var clk = mock_bus.MockClock{};
    var pwr_en = mock_bus.MockGpio{ .id = 10, .state = false, .clock = &clk };
    var xres_n = mock_bus.MockGpio{ .id = 11, .state = false, .clock = &clk };
    var int_n = mock_bus.MockGpio{ .id = 12, .state = true, .clock = &clk };
    var i2c = mock_bus.MockI2c{ .clock = &clk };
    const dev = i2c.addDevice(default_addr);
    dev.power_gate = &pwr_en;
    dev.int_n_pin = &int_n;

    var drv = Driver{
        .i2c = i2c.interface(),
        .pwr_en = pwr_en.interface(),
        .xres_n = xres_n.interface(),
        .int_n = int_n.interface(),
        .clock = clk.interface(),
    };
    try std.testing.expectError(error.RailDisabled, drv.hardReset());
    try drv.powerOn();
    dev.enqueuePacket(&.{ 0x05, 0x00, report_id_button, 0x01, 0x00 });
    try std.testing.expectEqual(@as(?TouchFrame, null), try drv.readEvent());
    try drv.hardReset();
    try std.testing.expect(xres_n.state);
}
