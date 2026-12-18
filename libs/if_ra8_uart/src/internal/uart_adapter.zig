//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure configuration translation, state tracking, and HAL dispatch for the
//! RA8 SCI_B UART adapter.

const std = @import("std");
const Err = @import("err").Err;

pub const channel_count: u8 = 10;
pub const clock_id_pclka: u8 = 3;

pub const DataBits = struct {
    pub const none: u8 = 0;
    pub const seven: u8 = 1;
    pub const eight: u8 = 2;
};

pub const Parity = struct {
    pub const none: u8 = 0;
    pub const even: u8 = 1;
    pub const odd: u8 = 2;
    pub const count: u8 = 3;
};

pub const StopBits = struct {
    pub const none: u8 = 0;
    pub const one: u8 = 1;
    pub const two: u8 = 2;
};

pub const HalDataBits = struct {
    pub const seven: u8 = 7;
    pub const eight: u8 = 8;
};

pub const HalStopBits = struct {
    pub const one: u8 = 0;
    pub const two: u8 = 1;
};

/// `fw_uart_config_t`.
pub const Config = extern struct {
    baud: u32,
    data_bits: u8,
    parity: u8,
    stop_bits: u8,
};

/// `ra8_sci_cfg_t`.
pub const HalConfig = extern struct {
    baud: u32,
    data_bits: u8,
    parity: u8,
    stop_bits: u8,
    pclk_hz: u32,
};

comptime {
    std.debug.assert(@sizeOf(Config) == 8);
    std.debug.assert(@sizeOf(HalConfig) == 12);
    std.debug.assert(@offsetOf(HalConfig, "pclk_hz") == 8);
}

pub fn translateConfig(cfg: Config, pclk_hz: u32) ?HalConfig {
    if (cfg.baud == 0 or pclk_hz == 0) return null;
    const data_bits: u8 = switch (cfg.data_bits) {
        DataBits.seven => HalDataBits.seven,
        DataBits.eight => HalDataBits.eight,
        else => return null,
    };
    if (cfg.parity >= Parity.count) return null;
    const stop_bits: u8 = switch (cfg.stop_bits) {
        StopBits.one => HalStopBits.one,
        StopBits.two => HalStopBits.two,
        else => return null,
    };
    return .{
        .baud = cfg.baud,
        .data_bits = data_bits,
        .parity = cfg.parity,
        .stop_bits = stop_bits,
        .pclk_hz = pclk_hz,
    };
}

pub const State = struct {
    open: [channel_count]bool = @splat(false),

    pub fn configure(self: *State, ops: anytype, channel: u8, cfg: Config) u16 {
        if (channel >= channel_count) return Err.not_found;
        // Validate neutral fields before touching clock or peripheral state.
        if (translateConfig(cfg, 1) == null) return Err.invalid_arg;

        var pclk_hz: u32 = 0;
        const clk_err = ops.getClockHz(clock_id_pclka, &pclk_hz);
        if (clk_err != Err.ok) return clk_err;
        const hal_cfg = translateConfig(cfg, pclk_hz) orelse return Err.invalid_arg;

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
            const rc = ops.writePolling(channel, buf + offset, chunk);
            if (rc != Err.ok) return rc;
            offset += chunk;
        }
        return Err.ok;
    }

    pub fn read(
        self: *const State,
        ops: anytype,
        channel: u8,
        out: ?[*]u8,
        len: usize,
        out_count: ?*usize,
    ) u16 {
        const count_ptr = out_count orelse return Err.invalid_arg;
        count_ptr.* = 0;
        if (channel >= channel_count) return Err.not_found;
        if (!self.open[channel]) return Err.invalid_state;
        if (len == 0) return Err.ok;
        const buf = out orelse return Err.invalid_arg;

        var count: usize = 0;
        while (count < len) {
            var byte: u8 = 0;
            const rc = ops.getcPolling(channel, &byte);
            if (rc == Err.hw_timeout) break;
            if (rc != Err.ok) return rc;
            buf[count] = byte;
            count += 1;
        }
        count_ptr.* = count;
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

const uart = @This();

const FakeHal = struct {
    pclka_hz: u32 = 125_000_000,
    clk_rc: u16 = Err.ok,
    init_rc: u16 = Err.ok,
    deinit_rc: u16 = Err.ok,
    write_rc: u16 = Err.ok,
    getc_rc: u16 = Err.ok,

    inits: u32 = 0,
    deinits: u32 = 0,
    last_channel: u8 = 0xFF,
    last_cfg: uart.HalConfig = .{ .baud = 0, .data_bits = 0, .parity = 0, .stop_bits = 0, .pclk_hz = 0 },

    tx_buf: [64]u8 = @splat(0),
    tx_len: usize = 0,

    rx_queue: [64]u8 = @splat(0),
    rx_head: usize = 0,
    rx_tail: usize = 0,

    pub fn pushRx(self: *FakeHal, bytes: []const u8) void {
        for (bytes) |b| {
            self.rx_queue[self.rx_tail] = b;
            self.rx_tail += 1;
        }
    }

    pub fn getClockHz(self: *FakeHal, id: u8, out_hz: *u32) u16 {
        if (self.clk_rc != Err.ok) return self.clk_rc;
        if (id != uart.clock_id_pclka) return Err.invalid_arg;
        out_hz.* = self.pclka_hz;
        return Err.ok;
    }

    pub fn init(self: *FakeHal, channel: u8, cfg: *const uart.HalConfig) u16 {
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

    pub fn writePolling(self: *FakeHal, channel: u8, data: [*]const u8, len: u32) u16 {
        self.last_channel = channel;
        if (self.write_rc != Err.ok) return self.write_rc;
        @memcpy(self.tx_buf[self.tx_len .. self.tx_len + len], data[0..len]);
        self.tx_len += len;
        return Err.ok;
    }

    pub fn getcPolling(self: *FakeHal, channel: u8, out_byte: *u8) u16 {
        self.last_channel = channel;
        if (self.getc_rc != Err.ok) return self.getc_rc;
        if (self.rx_head >= self.rx_tail) return Err.hw_timeout;
        out_byte.* = self.rx_queue[self.rx_head];
        self.rx_head += 1;
        return Err.ok;
    }
};

const cfg_115200_8n1: uart.Config = .{
    .baud = 115_200,
    .data_bits = uart.DataBits.eight,
    .parity = uart.Parity.none,
    .stop_bits = uart.StopBits.one,
};

test "config translation maps 7/8 data bits, parity, and 1/2 stop bits" {
    const c8n1 = uart.translateConfig(cfg_115200_8n1, 125_000_000).?;
    try std.testing.expectEqual(@as(u32, 115_200), c8n1.baud);
    try std.testing.expectEqual(uart.HalDataBits.eight, c8n1.data_bits);
    try std.testing.expectEqual(uart.Parity.none, c8n1.parity);
    try std.testing.expectEqual(uart.HalStopBits.one, c8n1.stop_bits);
    try std.testing.expectEqual(@as(u32, 125_000_000), c8n1.pclk_hz);

    const c7o2 = uart.translateConfig(.{
        .baud = 9600,
        .data_bits = uart.DataBits.seven,
        .parity = uart.Parity.odd,
        .stop_bits = uart.StopBits.two,
    }, 60_000_000).?;
    try std.testing.expectEqual(uart.HalDataBits.seven, c7o2.data_bits);
    try std.testing.expectEqual(uart.Parity.odd, c7o2.parity);
    try std.testing.expectEqual(uart.HalStopBits.two, c7o2.stop_bits);
}

test "config translation rejects zero baud, zero pclk, and out-of-range enums" {
    try std.testing.expect(uart.translateConfig(.{
        .baud = 0,
        .data_bits = uart.DataBits.eight,
        .parity = uart.Parity.none,
        .stop_bits = uart.StopBits.one,
    }, 125_000_000) == null);
    try std.testing.expect(uart.translateConfig(cfg_115200_8n1, 0) == null);
    try std.testing.expect(uart.translateConfig(.{
        .baud = 115_200,
        .data_bits = uart.DataBits.none,
        .parity = uart.Parity.none,
        .stop_bits = uart.StopBits.one,
    }, 125_000_000) == null);
    try std.testing.expect(uart.translateConfig(.{
        .baud = 115_200,
        .data_bits = uart.DataBits.eight,
        .parity = uart.Parity.count,
        .stop_bits = uart.StopBits.one,
    }, 125_000_000) == null);
    try std.testing.expect(uart.translateConfig(.{
        .baud = 115_200,
        .data_bits = uart.DataBits.eight,
        .parity = uart.Parity.none,
        .stop_bits = uart.StopBits.none,
    }, 125_000_000) == null);
}

test "configure validates channel bounds and queries PCLKA" {
    var state: uart.State = .{};
    var hal: FakeHal = .{};

    try std.testing.expectEqual(Err.not_found, state.configure(&hal, 10, cfg_115200_8n1));
    try std.testing.expectEqual(Err.ok, state.configure(&hal, 3, cfg_115200_8n1));
    try std.testing.expectEqual(@as(u32, 1), hal.inits);
    try std.testing.expectEqual(@as(u8, 3), hal.last_channel);
    try std.testing.expectEqual(@as(u32, 125_000_000), hal.last_cfg.pclk_hz);
}

test "reconfiguring an open channel calls deinit first" {
    var state: uart.State = .{};
    var hal: FakeHal = .{};

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 1, cfg_115200_8n1));
    try std.testing.expectEqual(@as(u32, 0), hal.deinits);

    var faster = cfg_115200_8n1;
    faster.baud = 921_600;
    try std.testing.expectEqual(Err.ok, state.configure(&hal, 1, faster));
    try std.testing.expectEqual(@as(u32, 1), hal.deinits);
    try std.testing.expectEqual(@as(u32, 2), hal.inits);
    try std.testing.expectEqual(@as(u32, 921_600), hal.last_cfg.baud);
}

test "write requires open channel and forwards bytes to SCI polling TX" {
    var state: uart.State = .{};
    var hal: FakeHal = .{};
    const msg = "hello";

    try std.testing.expectEqual(Err.not_found, state.write(&hal, 10, msg.ptr, msg.len));
    try std.testing.expectEqual(Err.invalid_state, state.write(&hal, 0, msg.ptr, msg.len));

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 0, cfg_115200_8n1));
    try std.testing.expectEqual(Err.ok, state.write(&hal, 0, null, 0));
    try std.testing.expectEqual(Err.invalid_arg, state.write(&hal, 0, null, 1));

    try std.testing.expectEqual(Err.ok, state.write(&hal, 0, msg.ptr, msg.len));
    try std.testing.expectEqualStrings(msg, hal.tx_buf[0..hal.tx_len]);
}

test "read drains queued bytes and treats quiet line timeout as ok with zero count" {
    var state: uart.State = .{};
    var hal: FakeHal = .{};
    var buf: [8]u8 = @splat(0);
    var count: usize = 99;

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 2, cfg_115200_8n1));

    // Quiet line returns ok with 0 bytes.
    try std.testing.expectEqual(Err.ok, state.read(&hal, 2, &buf, buf.len, &count));
    try std.testing.expectEqual(@as(usize, 0), count);

    // Partial arrival stops at hw_timeout cleanly.
    hal.pushRx("AT\r");
    try std.testing.expectEqual(Err.ok, state.read(&hal, 2, &buf, buf.len, &count));
    try std.testing.expectEqual(@as(usize, 3), count);
    try std.testing.expectEqualStrings("AT\r", buf[0..count]);
}

test "read validates arguments, channel state, and propagates non-timeout HAL errors" {
    var state: uart.State = .{};
    var hal: FakeHal = .{};
    var buf: [4]u8 = @splat(0);
    var count: usize = 99;

    try std.testing.expectEqual(Err.invalid_arg, state.read(&hal, 0, &buf, buf.len, null));
    try std.testing.expectEqual(Err.not_found, state.read(&hal, 10, &buf, buf.len, &count));
    try std.testing.expectEqual(@as(usize, 0), count);
    try std.testing.expectEqual(Err.invalid_state, state.read(&hal, 0, &buf, buf.len, &count));

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 0, cfg_115200_8n1));
    try std.testing.expectEqual(Err.invalid_arg, state.read(&hal, 0, null, 2, &count));
    try std.testing.expectEqual(Err.ok, state.read(&hal, 0, null, 0, &count));

    hal.getc_rc = 0x403; // k_ra8_err_uart_error
    try std.testing.expectEqual(@as(u16, 0x403), state.read(&hal, 0, &buf, buf.len, &count));
}

test "close tears down open channel and rejects double close" {
    var state: uart.State = .{};
    var hal: FakeHal = .{};

    try std.testing.expectEqual(Err.not_found, state.close(&hal, 10));
    try std.testing.expectEqual(Err.invalid_state, state.close(&hal, 4));

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 4, cfg_115200_8n1));
    try std.testing.expectEqual(Err.ok, state.close(&hal, 4));
    try std.testing.expectEqual(@as(u32, 1), hal.deinits);
    try std.testing.expectEqual(Err.invalid_state, state.close(&hal, 4));
}

test "configure propagates CGC clock query failure without calling sci init" {
    var state: uart.State = .{};
    var hal: FakeHal = .{ .clk_rc = 0x201 };

    try std.testing.expectEqual(@as(u16, 0x201), state.configure(&hal, 0, cfg_115200_8n1));
    try std.testing.expectEqual(@as(u32, 0), hal.inits);
}
