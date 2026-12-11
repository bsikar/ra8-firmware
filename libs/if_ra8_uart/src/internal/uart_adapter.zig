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
