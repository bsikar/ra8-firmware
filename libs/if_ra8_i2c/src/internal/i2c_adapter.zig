//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure configuration translation, state tracking, and HAL dispatch for the
//! RA8 IIC (RIIC) controller adapter.

const std = @import("std");
const Err = @import("err").Err;

pub const channel_count: u8 = 3;
pub const clock_id_pclkb: u8 = 4;
pub const max_addr_7bit: u8 = 0x7F;

pub const Speed = struct {
    pub const none: u8 = 0;
    pub const std: u8 = 1;
    pub const fast: u8 = 2;
    pub const fast_plus: u8 = 3;
};

pub const BusHz = struct {
    pub const std: u32 = 100_000;
    pub const fast: u32 = 400_000;
    pub const fast_plus: u32 = 1_000_000;
};

/// `fw_i2c_config_t`.
pub const Config = extern struct {
    speed: u8,
};

/// `ra8_i2c_cfg_t`.
pub const HalConfig = extern struct {
    bus_hz: u32,
    pclkb_hz: u32,
};

comptime {
    std.debug.assert(@sizeOf(Config) == 1);
    std.debug.assert(@sizeOf(HalConfig) == 8);
}

pub fn translateSpeed(speed: u8) ?u32 {
    return switch (speed) {
        Speed.std => BusHz.std,
        Speed.fast => BusHz.fast,
        Speed.fast_plus => BusHz.fast_plus,
        else => null,
    };
}

pub const State = struct {
    open: [channel_count]bool = @splat(false),

    pub fn configure(self: *State, ops: anytype, bus: u8, cfg: Config) u16 {
        if (bus >= channel_count) return Err.not_found;
        const bus_hz = translateSpeed(cfg.speed) orelse return Err.invalid_arg;

        var pclkb_hz: u32 = 0;
        const clk_err = ops.getClockHz(clock_id_pclkb, &pclkb_hz);
        if (clk_err != Err.ok) return clk_err;
        if (pclkb_hz == 0) return Err.invalid_arg;

        if (self.open[bus]) {
            const deinit_err = ops.deinit(bus);
            if (deinit_err != Err.ok) return deinit_err;
            self.open[bus] = false;
        }

        const hal_cfg: HalConfig = .{ .bus_hz = bus_hz, .pclkb_hz = pclkb_hz };
        const init_err = ops.init(bus, &hal_cfg);
        if (init_err != Err.ok) return init_err;

        self.open[bus] = true;
        return Err.ok;
    }

    pub fn write(
        self: *const State,
        ops: anytype,
        bus: u8,
        target: u8,
        bytes: ?[*]const u8,
        len: usize,
    ) u16 {
        if (bus >= channel_count) return Err.not_found;
        if (target > max_addr_7bit) return Err.invalid_arg;
        if (!self.open[bus]) return Err.invalid_state;
        if (len == 0) return Err.ok;
        const buf = bytes orelse return Err.invalid_arg;
        if (len > std.math.maxInt(u32)) return Err.invalid_size;
        return ops.write(bus, target, buf, @intCast(len), true);
    }

    pub fn read(
        self: *const State,
        ops: anytype,
        bus: u8,
        target: u8,
        out: ?[*]u8,
        len: usize,
    ) u16 {
        if (bus >= channel_count) return Err.not_found;
        if (target > max_addr_7bit) return Err.invalid_arg;
        if (!self.open[bus]) return Err.invalid_state;
        if (len == 0) return Err.ok;
        const buf = out orelse return Err.invalid_arg;
        if (len > std.math.maxInt(u32)) return Err.invalid_size;
        return ops.read(bus, target, buf, @intCast(len));
    }

    pub fn close(self: *State, ops: anytype, bus: u8) u16 {
        if (bus >= channel_count) return Err.not_found;
        if (!self.open[bus]) return Err.invalid_state;

        const rc = ops.deinit(bus);
        if (rc != Err.ok) return rc;
        self.open[bus] = false;
        return Err.ok;
    }
};
