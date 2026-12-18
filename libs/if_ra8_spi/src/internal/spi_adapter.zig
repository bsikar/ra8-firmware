//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure configuration translation, state tracking, and HAL dispatch for the
//! RA8 SPI_B adapter.

const std = @import("std");
const Err = @import("err").Err;

pub const channel_count: u8 = 2;
pub const clock_id_pclka: u8 = 3;
pub const hal_width_8bit: u8 = 7;

pub const Mode = struct {
    pub const none: u8 = 0;
    pub const mode_0: u8 = 1;
    pub const mode_1: u8 = 2;
    pub const mode_2: u8 = 3;
    pub const mode_3: u8 = 4;
};

/// `fw_spi_config_t`.
pub const Config = extern struct {
    clock_hz: u32,
    mode: u8,
};

/// `ra8_spi_cfg_t`.
pub const HalConfig = extern struct {
    baud_hz: u32,
    pclka_hz: u32,
    mode: u8,
    lsb_first: bool,
    loopback: bool,
};

comptime {
    std.debug.assert(@sizeOf(Config) == 8);
    std.debug.assert(@sizeOf(HalConfig) == 12);
    std.debug.assert(@offsetOf(HalConfig, "mode") == 8);
}

pub fn translateConfig(cfg: Config, pclka_hz: u32) ?HalConfig {
    if (cfg.clock_hz == 0 or pclka_hz == 0) return null;
    const hal_mode: u8 = switch (cfg.mode) {
        Mode.mode_0 => 0,
        Mode.mode_1 => 1,
        Mode.mode_2 => 2,
        Mode.mode_3 => 3,
        else => return null,
    };
    return .{
        .baud_hz = cfg.clock_hz,
        .pclka_hz = pclka_hz,
        .mode = hal_mode,
        .lsb_first = false,
        .loopback = false,
    };
}

pub const State = struct {
    open: [channel_count]bool = @splat(false),

    pub fn configure(self: *State, ops: anytype, channel: u8, cfg: Config) u16 {
        if (channel >= channel_count) return Err.not_found;
        if (translateConfig(cfg, 1) == null) return Err.invalid_arg;

        var pclka_hz: u32 = 0;
        const clk_err = ops.getClockHz(clock_id_pclka, &pclka_hz);
        if (clk_err != Err.ok) return clk_err;
        const hal_cfg = translateConfig(cfg, pclka_hz) orelse return Err.invalid_arg;

        if (self.open[channel]) {
            const deinit_err = ops.deinit(channel);
            if (deinit_err != Err.ok) return deinit_err;
            self.open[channel] = false;
        }

        const init_err = ops.init(channel, &hal_cfg);
        if (init_err != Err.ok) return init_err;

        self.open[channel] = true;
        return Err.ok;
    }

    pub fn write(self: *const State, ops: anytype, channel: u8, bytes: ?[*]const u8, len: usize) u16 {
        if (channel >= channel_count) return Err.not_found;
        if (!self.open[channel]) return Err.invalid_state;
        if (len == 0) return Err.ok;
        const buf = bytes orelse return Err.invalid_arg;

        var offset: usize = 0;
        while (offset < len) {
            const remaining = len - offset;
            const chunk: u32 = @intCast(@min(remaining, std.math.maxInt(u32)));
            const rc = ops.write(channel, buf + offset, chunk, hal_width_8bit);
            if (rc != Err.ok) return rc;
            offset += chunk;
        }
        return Err.ok;
    }

    pub fn exchange(
        self: *const State,
        ops: anytype,
        channel: u8,
        tx: ?[*]const u8,
        rx: ?[*]u8,
        len: usize,
    ) u16 {
        if (channel >= channel_count) return Err.not_found;
        if (!self.open[channel]) return Err.invalid_state;
        if (len == 0) return Err.ok;
        const tx_buf = tx orelse return Err.invalid_arg;
        const rx_buf = rx orelse return Err.invalid_arg;

        var offset: usize = 0;
        while (offset < len) {
            const remaining = len - offset;
            const chunk: u32 = @intCast(@min(remaining, std.math.maxInt(u32)));
            const rc = ops.writeRead(channel, tx_buf + offset, rx_buf + offset, chunk, hal_width_8bit);
            if (rc != Err.ok) return rc;
            offset += chunk;
        }
        return Err.ok;
    }

    pub fn close(self: *State, ops: anytype, channel: u8) u16 {
        if (channel >= channel_count) return Err.not_found;
        if (!self.open[channel]) return Err.invalid_state;

        const rc = ops.deinit(channel);
        if (rc != Err.ok) return rc;
        self.open[channel] = false;
        return Err.ok;
    }
};

// --- tests ---

const spi = @This();

const FakeHal = struct {
    pclka_hz: u32 = 125_000_000,
    clk_rc: u16 = Err.ok,
    init_rc: u16 = Err.ok,
    deinit_rc: u16 = Err.ok,
    write_rc: u16 = Err.ok,
    xfer_rc: u16 = Err.ok,

    inits: u32 = 0,
    deinits: u32 = 0,
    last_channel: u8 = 0xFF,
    last_width: u8 = 0,
    last_cfg: spi.HalConfig = .{ .baud_hz = 0, .pclka_hz = 0, .mode = 0, .lsb_first = false, .loopback = false },

    tx_buf: [64]u8 = @splat(0),
    tx_len: usize = 0,
    xor_mask: u8 = 0xFF,

    pub fn getClockHz(self: *FakeHal, id: u8, out_hz: *u32) u16 {
        if (self.clk_rc != Err.ok) return self.clk_rc;
        if (id != spi.clock_id_pclka) return Err.invalid_arg;
        out_hz.* = self.pclka_hz;
        return Err.ok;
    }

    pub fn init(self: *FakeHal, channel: u8, cfg: *const spi.HalConfig) u16 {
        self.inits += 1;
        self.last_channel = channel;
        self.last_cfg = cfg.*;
        return self.init_rc;
    }

    pub fn deinit(self: *FakeHal, channel: u8) u16 {
        self.deinits += 1;
        self.last_channel = channel;
        return self.deinit_rc;
    }

    pub fn write(self: *FakeHal, channel: u8, tx: [*]const u8, len: u32, width: u8) u16 {
        self.last_channel = channel;
        self.last_width = width;
        if (self.write_rc != Err.ok) return self.write_rc;
        @memcpy(self.tx_buf[self.tx_len .. self.tx_len + len], tx[0..len]);
        self.tx_len += len;
        return Err.ok;
    }

    pub fn writeRead(self: *FakeHal, channel: u8, tx: [*]const u8, rx: [*]u8, len: u32, width: u8) u16 {
        self.last_channel = channel;
        self.last_width = width;
        if (self.xfer_rc != Err.ok) return self.xfer_rc;
        for (0..len) |i| {
            rx[i] = tx[i] ^ self.xor_mask;
        }
        return Err.ok;
    }
};

const cfg_10mhz_m0: spi.Config = .{
    .clock_hz = 10_000_000,
    .mode = spi.Mode.mode_0,
};

test "config translation maps neutral modes 1..4 to SPI_B modes 0..3" {
    const cases = [_]struct { neutral: u8, hal: u8 }{
        .{ .neutral = spi.Mode.mode_0, .hal = 0 },
        .{ .neutral = spi.Mode.mode_1, .hal = 1 },
        .{ .neutral = spi.Mode.mode_2, .hal = 2 },
        .{ .neutral = spi.Mode.mode_3, .hal = 3 },
    };
    for (cases) |c| {
        const translated = spi.translateConfig(.{ .clock_hz = 1_000_000, .mode = c.neutral }, 125_000_000).?;
        try std.testing.expectEqual(c.hal, translated.mode);
        try std.testing.expectEqual(@as(u32, 1_000_000), translated.baud_hz);
        try std.testing.expectEqual(@as(u32, 125_000_000), translated.pclka_hz);
        try std.testing.expect(!translated.lsb_first);
        try std.testing.expect(!translated.loopback);
    }
}

test "config translation rejects zero clock, zero pclka, and invalid modes" {
    try std.testing.expect(spi.translateConfig(.{ .clock_hz = 0, .mode = spi.Mode.mode_0 }, 125_000_000) == null);
    try std.testing.expect(spi.translateConfig(cfg_10mhz_m0, 0) == null);
    try std.testing.expect(spi.translateConfig(.{ .clock_hz = 1_000_000, .mode = spi.Mode.none }, 125_000_000) == null);
    try std.testing.expect(spi.translateConfig(.{ .clock_hz = 1_000_000, .mode = 5 }, 125_000_000) == null);
}

test "configure enforces two SPI_B channels and reconfigures cleanly" {
    var state: spi.State = .{};
    var hal: FakeHal = .{};

    try std.testing.expectEqual(Err.not_found, state.configure(&hal, 2, cfg_10mhz_m0));
    try std.testing.expectEqual(Err.ok, state.configure(&hal, 0, cfg_10mhz_m0));
    try std.testing.expectEqual(@as(u32, 1), hal.inits);
    try std.testing.expectEqual(@as(u32, 0), hal.deinits);

    try std.testing.expectEqual(
        Err.ok,
        state.configure(&hal, 0, .{ .clock_hz = 25_000_000, .mode = spi.Mode.mode_3 }),
    );
    try std.testing.expectEqual(@as(u32, 1), hal.deinits);
    try std.testing.expectEqual(@as(u32, 2), hal.inits);
    try std.testing.expectEqual(@as(u8, 3), hal.last_cfg.mode);
}

test "write requires open channel and forwards 8-bit frames" {
    var state: spi.State = .{};
    var hal: FakeHal = .{};
    const payload = [_]u8{ 0x9F, 0x00, 0x00 };

    try std.testing.expectEqual(Err.not_found, state.write(&hal, 2, &payload, payload.len));
    try std.testing.expectEqual(Err.invalid_state, state.write(&hal, 1, &payload, payload.len));

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 1, cfg_10mhz_m0));
    try std.testing.expectEqual(Err.ok, state.write(&hal, 1, null, 0));
    try std.testing.expectEqual(Err.invalid_arg, state.write(&hal, 1, null, 1));

    try std.testing.expectEqual(Err.ok, state.write(&hal, 1, &payload, payload.len));
    try std.testing.expectEqual(spi.hal_width_8bit, hal.last_width);
    try std.testing.expectEqualSlices(u8, &payload, hal.tx_buf[0..hal.tx_len]);
}

test "exchange shifts full-duplex frames and validates pointers" {
    var state: spi.State = .{};
    var hal: FakeHal = .{};
    const tx = [_]u8{ 0xA5, 0x5A, 0x0F, 0xF0 };
    var rx: [4]u8 = @splat(0);

    try std.testing.expectEqual(Err.not_found, state.exchange(&hal, 2, &tx, &rx, tx.len));
    try std.testing.expectEqual(Err.invalid_state, state.exchange(&hal, 0, &tx, &rx, tx.len));

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 0, cfg_10mhz_m0));
    try std.testing.expectEqual(Err.ok, state.exchange(&hal, 0, null, null, 0));
    try std.testing.expectEqual(Err.invalid_arg, state.exchange(&hal, 0, null, &rx, 1));
    try std.testing.expectEqual(Err.invalid_arg, state.exchange(&hal, 0, &tx, null, 1));

    try std.testing.expectEqual(Err.ok, state.exchange(&hal, 0, &tx, &rx, tx.len));
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x5A, 0xA5, 0xF0, 0x0F }, &rx);
}

test "exchange propagates HAL transfer errors" {
    var state: spi.State = .{};
    var hal: FakeHal = .{};
    const tx = [_]u8{0x01};
    var rx = [_]u8{0x00};

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 0, cfg_10mhz_m0));
    hal.xfer_rc = 0x203;
    try std.testing.expectEqual(@as(u16, 0x203), state.exchange(&hal, 0, &tx, &rx, 1));
}

test "close tears down open channel and rejects double close" {
    var state: spi.State = .{};
    var hal: FakeHal = .{};

    try std.testing.expectEqual(Err.not_found, state.close(&hal, 2));
    try std.testing.expectEqual(Err.invalid_state, state.close(&hal, 0));

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 0, cfg_10mhz_m0));
    try std.testing.expectEqual(Err.ok, state.close(&hal, 0));
    try std.testing.expectEqual(@as(u32, 1), hal.deinits);
    try std.testing.expectEqual(Err.invalid_state, state.close(&hal, 0));
}

test "configure propagates CGC error without initializing SPI" {
    var state: spi.State = .{};
    var hal: FakeHal = .{ .clk_rc = 0x201 };

    try std.testing.expectEqual(@as(u16, 0x201), state.configure(&hal, 0, cfg_10mhz_m0));
    try std.testing.expectEqual(@as(u32, 0), hal.inits);
}
