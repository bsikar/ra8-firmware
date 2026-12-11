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
