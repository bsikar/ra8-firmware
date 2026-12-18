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

// --- tests ---

const dma = @This();

const FakeHal = struct {
    starts: u32 = 0,
    triggers: u32 = 0,
    waits: u32 = 0,
    stops: u32 = 0,
    total_units: usize = 0,
    last_chan: u8 = 0xFF,
    last_cfg: dma.HalConfig = .{},
    first_cfg: dma.HalConfig = .{},

    start_rc: u16 = Err.ok,
    trigger_rc: u16 = Err.ok,
    wait_rc: u16 = Err.ok,
    stop_rc: u16 = Err.ok,

    pub fn startBlock(self: *FakeHal, channel: u8, cfg: *const dma.HalConfig) u16 {
        self.starts += 1;
        self.last_chan = channel;
        self.last_cfg = cfg.*;
        if (self.starts == 1) self.first_cfg = cfg.*;
        if (self.start_rc != Err.ok) return self.start_rc;
        self.total_units += cfg.count;
        return Err.ok;
    }

    pub fn softwareTrigger(self: *FakeHal, channel: u8) u16 {
        self.triggers += 1;
        self.last_chan = channel;
        return self.trigger_rc;
    }

    pub fn waitIdle(self: *FakeHal, channel: u8, _: u32) u16 {
        self.waits += 1;
        self.last_chan = channel;
        return self.wait_rc;
    }

    pub fn stop(self: *FakeHal, channel: u8) u16 {
        self.stops += 1;
        self.last_chan = channel;
        return self.stop_rc;
    }
};

test "plan mapping translates directions to address increments and widths to DMAC sizes" {
    const m2m = dma.buildPlan(.{ .direction = dma.Direction.mem_to_mem, .width = dma.Width.four }).?;
    try std.testing.expect(m2m.src_inc and m2m.dst_inc);
    try std.testing.expectEqual(dma.HalWidth.word, m2m.hal_width);
    try std.testing.expectEqual(@as(u8, 4), m2m.unit_bytes);

    const m2p = dma.buildPlan(.{ .direction = dma.Direction.mem_to_per, .width = dma.Width.two }).?;
    try std.testing.expect(m2p.src_inc and !m2p.dst_inc);
    try std.testing.expectEqual(dma.HalWidth.half, m2p.hal_width);

    const p2m = dma.buildPlan(.{ .direction = dma.Direction.per_to_mem, .width = dma.Width.one }).?;
    try std.testing.expect(!p2m.src_inc and p2m.dst_inc);
    try std.testing.expectEqual(dma.HalWidth.byte, p2m.hal_width);
}

test "plan mapping rejects invalid directions and non-power-of-two widths" {
    try std.testing.expect(dma.buildPlan(.{ .direction = dma.Direction.none, .width = dma.Width.one }) == null);
    try std.testing.expect(dma.buildPlan(.{ .direction = 4, .width = dma.Width.one }) == null);
    try std.testing.expect(dma.buildPlan(.{ .direction = dma.Direction.mem_to_mem, .width = dma.Width.none }) == null);
    try std.testing.expect(dma.buildPlan(.{ .direction = dma.Direction.mem_to_mem, .width = 3 }) == null);
    try std.testing.expect(dma.buildPlan(.{ .direction = dma.Direction.mem_to_mem, .width = 8 }) == null);
}

test "configure enforces eight DMAC0 channels" {
    var state: dma.State = .{};

    try std.testing.expectEqual(Err.not_found, state.configure(8, .{ .direction = dma.Direction.mem_to_mem, .width = dma.Width.one }));
    try std.testing.expectEqual(Err.invalid_arg, state.configure(0, .{ .direction = dma.Direction.none, .width = dma.Width.one }));
    try std.testing.expectEqual(Err.ok, state.configure(7, .{ .direction = dma.Direction.mem_to_mem, .width = dma.Width.four }));
}

test "transfer validates channel state, pointers, length multiple, and alignment" {
    var state: dma.State = .{};
    var hal: FakeHal = .{};
    var src_words: [4]u32 align(4) = .{ 1, 2, 3, 4 };
    var dst_words: [4]u32 align(4) = .{ 0, 0, 0, 0 };
    const src_bytes: [*]const u8 = @ptrCast(&src_words);
    const dst_bytes: [*]u8 = @ptrCast(&dst_words);

    try std.testing.expectEqual(Err.not_found, state.transfer(&hal, 8, &src_words, &dst_words, 16));
    try std.testing.expectEqual(Err.invalid_state, state.transfer(&hal, 0, &src_words, &dst_words, 16));

    try std.testing.expectEqual(Err.ok, state.configure(0, .{ .direction = dma.Direction.mem_to_mem, .width = dma.Width.four }));

    // Zero length succeeds without touching DMAC.
    try std.testing.expectEqual(Err.ok, state.transfer(&hal, 0, null, null, 0));
    try std.testing.expectEqual(@as(u32, 0), hal.starts);

    // Null pointers with nonzero length are rejected.
    try std.testing.expectEqual(Err.invalid_arg, state.transfer(&hal, 0, null, &dst_words, 4));
    try std.testing.expectEqual(Err.invalid_arg, state.transfer(&hal, 0, &src_words, null, 4));

    // Length not a multiple of 4 bytes is rejected.
    try std.testing.expectEqual(Err.invalid_arg, state.transfer(&hal, 0, &src_words, &dst_words, 6));

    // Unaligned src or dst for 4-byte width is rejected.
    try std.testing.expectEqual(Err.invalid_arg, state.transfer(&hal, 0, src_bytes + 1, &dst_words, 4));
    try std.testing.expectEqual(Err.invalid_arg, state.transfer(&hal, 0, &src_words, dst_bytes + 2, 4));
    try std.testing.expectEqual(@as(u32, 0), hal.starts);
}

test "single-block transfer starts, triggers, waits, and stops cleanly" {
    var state: dma.State = .{};
    var hal: FakeHal = .{};
    var src: [8]u32 align(4) = @splat(0xAA55_1234);
    var dst: [8]u32 align(4) = @splat(0);

    try std.testing.expectEqual(Err.ok, state.configure(2, .{ .direction = dma.Direction.mem_to_mem, .width = dma.Width.four }));
    try std.testing.expectEqual(Err.ok, state.transfer(&hal, 2, &src, &dst, @sizeOf(@TypeOf(src))));

    try std.testing.expectEqual(@as(u32, 1), hal.starts);
    try std.testing.expectEqual(@as(u32, 1), hal.triggers);
    try std.testing.expectEqual(@as(u32, 1), hal.waits);
    try std.testing.expectEqual(@as(u32, 1), hal.stops);
    try std.testing.expectEqual(@as(u16, 8), hal.last_cfg.count);
    try std.testing.expectEqual(@as(u16, 1), hal.last_cfg.block_count);
    try std.testing.expectEqual(dma.hal_mode_block, hal.last_cfg.mode);
}

test "large transfer splits across 1023-unit blocks and advances only incrementing sides" {
    var state: dma.State = .{};
    var hal: FakeHal = .{};
    var src: [2500]u8 = @splat(0x5A);
    var periph_reg: u8 = 0;

    try std.testing.expectEqual(Err.ok, state.configure(1, .{ .direction = dma.Direction.mem_to_per, .width = dma.Width.one }));
    try std.testing.expectEqual(Err.ok, state.transfer(&hal, 1, &src, &periph_reg, src.len));

    // 2500 = 1023 + 1023 + 454 -> 3 blocks.
    try std.testing.expectEqual(@as(u32, 3), hal.starts);
    try std.testing.expectEqual(@as(u32, 3), hal.stops);
    try std.testing.expectEqual(@as(usize, 2500), hal.total_units);
    try std.testing.expectEqual(@as(u16, 1023), hal.first_cfg.count);
    try std.testing.expectEqual(@as(u16, 454), hal.last_cfg.count);
    // Destination (peripheral register) stayed fixed across chunks while source advanced.
    try std.testing.expectEqual(hal.first_cfg.dst, hal.last_cfg.dst);
    try std.testing.expectEqual(hal.first_cfg.src +% 2046, hal.last_cfg.src);
}

test "trigger error still stops DMAC channel to avoid leaking MSTP" {
    var state: dma.State = .{};
    var hal: FakeHal = .{ .trigger_rc = 0x204 };
    var src: [4]u8 = @splat(1);
    var dst: [4]u8 = @splat(0);

    try std.testing.expectEqual(Err.ok, state.configure(0, .{ .direction = dma.Direction.mem_to_mem, .width = dma.Width.one }));
    try std.testing.expectEqual(@as(u16, 0x204), state.transfer(&hal, 0, &src, &dst, 4));
    try std.testing.expectEqual(@as(u32, 1), hal.starts);
    try std.testing.expectEqual(@as(u32, 1), hal.stops);
    try std.testing.expectEqual(@as(u32, 0), hal.waits);
}

test "wait timeout still stops DMAC channel and returns wait error" {
    var state: dma.State = .{};
    var hal: FakeHal = .{ .wait_rc = 0x203 };
    var src: [4]u8 = @splat(1);
    var dst: [4]u8 = @splat(0);

    try std.testing.expectEqual(Err.ok, state.configure(3, .{ .direction = dma.Direction.mem_to_mem, .width = dma.Width.one }));
    try std.testing.expectEqual(@as(u16, 0x203), state.transfer(&hal, 3, &src, &dst, 4));
    try std.testing.expectEqual(@as(u32, 1), hal.stops);
}

test "reset clears configured channel and rejects double reset or bad channel" {
    var state: dma.State = .{};

    try std.testing.expectEqual(Err.not_found, state.reset(8));
    try std.testing.expectEqual(Err.invalid_state, state.reset(5));
    try std.testing.expectEqual(Err.ok, state.configure(5, .{ .direction = dma.Direction.mem_to_mem, .width = dma.Width.two }));
    try std.testing.expectEqual(Err.ok, state.reset(5));
    try std.testing.expectEqual(Err.invalid_state, state.reset(5));
}
