//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure configuration validation, alignment/chunking math, and HAL dispatch
//! for the RA8 DMAC0 adapter.

const std = @import("std");
const Err = @import("err").Err;

pub const channel_count: u8 = 8;
pub const max_block_units: usize = 1023;
pub const poll_limit: u32 = 200_000;

pub const Direction = struct {
    pub const none: u8 = 0;
    pub const mem_to_mem: u8 = 1;
    pub const mem_to_per: u8 = 2;
    pub const per_to_mem: u8 = 3;
};

pub const Width = struct {
    pub const none: u8 = 0;
    pub const one: u8 = 1;
    pub const two: u8 = 2;
    pub const four: u8 = 4;
};

pub const HalWidth = struct {
    pub const byte: u8 = 0;
    pub const half: u8 = 1;
    pub const word: u8 = 2;
};

pub const hal_mode_block: u8 = 2;
pub const hal_repeat_area_none: u8 = 2;

/// `fw_dma_config_t`.
pub const Config = extern struct {
    direction: u8,
    width: u8,
};

/// `ra8_dmac_config_t` (mirrors `libs/ra8_hal/inc/ra8_dmac.h`).
pub const HalConfig = extern struct {
    src: u32 = 0,
    dst: u32 = 0,
    count: u16 = 0,
    width: u8 = 0,
    src_inc: bool = false,
    dst_inc: bool = false,
    mode: u8 = 0,
    block_count: u16 = 0,
    repeat_area: u8 = 0,
    irq_each: bool = false,
    enable_dtie: bool = false,
};

comptime {
    std.debug.assert(@sizeOf(Config) == 2);
    std.debug.assert(@sizeOf(HalConfig) == 20);
    std.debug.assert(@offsetOf(HalConfig, "block_count") == 14);
}

pub const ChannelPlan = struct {
    configured: bool = false,
    unit_bytes: u8 = 1,
    hal_width: u8 = HalWidth.byte,
    src_inc: bool = false,
    dst_inc: bool = false,
};

pub fn buildPlan(cfg: Config) ?ChannelPlan {
    const inc: struct { src: bool, dst: bool } = switch (cfg.direction) {
        Direction.mem_to_mem => .{ .src = true, .dst = true },
        Direction.mem_to_per => .{ .src = true, .dst = false },
        Direction.per_to_mem => .{ .src = false, .dst = true },
        else => return null,
    };
    const hal_width: u8 = switch (cfg.width) {
        Width.one => HalWidth.byte,
        Width.two => HalWidth.half,
        Width.four => HalWidth.word,
        else => return null,
    };
    return .{
        .configured = true,
        .unit_bytes = cfg.width,
        .hal_width = hal_width,
        .src_inc = inc.src,
        .dst_inc = inc.dst,
    };
}

pub const State = struct {
    channels: [channel_count]ChannelPlan = @splat(.{}),

    pub fn configure(self: *State, chan: u8, cfg: Config) u16 {
        if (chan >= channel_count) return Err.not_found;
        const plan = buildPlan(cfg) orelse return Err.invalid_arg;
        self.channels[chan] = plan;
        return Err.ok;
    }

    pub fn transfer(
        self: *const State,
        ops: anytype,
        chan: u8,
        src: ?*const anyopaque,
        dst: ?*anyopaque,
        len: usize,
    ) u16 {
        if (chan >= channel_count) return Err.not_found;
        const plan = self.channels[chan];
        if (!plan.configured) return Err.invalid_state;
        if (len == 0) return Err.ok;

        const src_ptr = src orelse return Err.invalid_arg;
        const dst_ptr = dst orelse return Err.invalid_arg;
        const unit: usize = plan.unit_bytes;

        const src_base = @intFromPtr(src_ptr);
        const dst_base = @intFromPtr(dst_ptr);
        if ((len % unit) != 0 or (src_base % unit) != 0 or (dst_base % unit) != 0) {
            return Err.invalid_arg;
        }

        var remaining_units = len / unit;
        var src_addr = src_base;
        var dst_addr = dst_base;

        while (remaining_units > 0) {
            const chunk_units = @min(remaining_units, max_block_units);
            const hal_cfg: HalConfig = .{
                .src = @truncate(src_addr),
                .dst = @truncate(dst_addr),
                .count = @intCast(chunk_units),
                .width = plan.hal_width,
                .src_inc = plan.src_inc,
                .dst_inc = plan.dst_inc,
                .mode = hal_mode_block,
                .block_count = 1,
                .repeat_area = hal_repeat_area_none,
                .irq_each = false,
                .enable_dtie = false,
            };

            const start_err = ops.startBlock(chan, &hal_cfg);
            if (start_err != Err.ok) return start_err;

            const trig_err = ops.softwareTrigger(chan);
            if (trig_err != Err.ok) {
                _ = ops.stop(chan);
                return trig_err;
            }

            const wait_err = ops.waitIdle(chan, poll_limit);
            const stop_err = ops.stop(chan);
            if (wait_err != Err.ok) return wait_err;
            if (stop_err != Err.ok) return stop_err;

            const chunk_bytes = chunk_units * unit;
            if (plan.src_inc) src_addr += chunk_bytes;
            if (plan.dst_inc) dst_addr += chunk_bytes;
            remaining_units -= chunk_units;
        }

        return Err.ok;
    }

    pub fn reset(self: *State, chan: u8) u16 {
        if (chan >= channel_count) return Err.not_found;
        if (!self.channels[chan].configured) return Err.invalid_state;
        self.channels[chan] = .{};
        return Err.ok;
    }
};
