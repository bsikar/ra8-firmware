//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DMA channel allocator (RA8FW-741). Pure: MSTP, the DMAC
//! channel start/stop and logging come in through an `ops` value. The
//! channel table and the initialized flag live in `State`.
//! HUM Ch 11.2.6 "MSTPCRA": DMAC0 and DTC0 share MSTPA22.

const mmio_bus = @import("mmio_bus.zig");
pub const ok: u16 = 0;
pub const no_mem: u16 = 0x102;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;
pub const not_initialized: u16 = 0x10F;
pub const hw_init_failed: u16 = 0x201;
pub const hw_error: u16 = 0x204;
pub const null_ptr: u16 = 0x504;

pub const channel_count: u8 = 8;
pub const channel_none: u8 = 0xFF;
/// DMAC0/DTC0 MSTP ID: register A (0), bit 22.
pub const mstp_dmac0_dtc0: u16 = 22;
pub const width_word: u8 = 2;

pub const CompleteFn = *const fn (ctx: ?*anyopaque) void;

/// Mirror of `ra8_dma_request_t`.
pub const Request = extern struct {
    src_addr: usize = 0,
    dst_addr: usize = 0,
    count: u16 = 0,
    width: u8 = 0,
    src_inc: bool = false,
    dst_inc: bool = false,
    trigger: u16 = 0,
    on_complete: ?CompleteFn = null,
    ctx: ?*anyopaque = null,
};

/// Mirror of `ra8_dmac_config_t`.
pub const Config = extern struct {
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
    if (@sizeOf(Config) != 20 or @offsetOf(Config, "block_count") != 14) @compileError("Config must match ra8_dmac_config_t");
    if (@offsetOf(Request, "trigger") != 2 * @sizeOf(usize) + 6) @compileError("Request must match ra8_dma_request_t");
    if (@sizeOf(Request) != 4 * @sizeOf(usize) + 8) @compileError("Request must match ra8_dma_request_t");
}

const Channel = struct {
    on_complete: ?CompleteFn = null,
    ctx: ?*anyopaque = null,
    in_use: bool = false,
};

pub fn validate(req: *const Request) u16 {
    if (req.count == 0) return invalid_arg;
    if (req.width > width_word) return invalid_arg;
    return ok;
}

/// Pack request fields into the DMAC channel config; arm DTIE whenever a
/// completion callback is requested so the transfer-end interrupt fires
/// (RA8FW-2212).
pub fn pack(req: *const Request) Config {
    return .{
        .src = @truncate(req.src_addr),
        .dst = @truncate(req.dst_addr),
        .count = req.count,
        .width = req.width,
        .src_inc = req.src_inc,
        .dst_inc = req.dst_inc,
        .enable_dtie = req.on_complete != null,
    };
}

pub const State = struct {
    channels: [channel_count]Channel = @splat(.{}),
    requests: [channel_count]Request = @splat(.{}),
    initialized: bool = false,

    pub fn init(self: *State, ops: anytype) u16 {
        ops.logInfo("ra8_dma_init");
        const err = ops.mstpEnable(mstp_dmac0_dtc0);
        if (err != ok) {
            ops.fail("mstp enable failed", err);
            return hw_init_failed;
        }
        for (&self.channels) |*ch| ch.* = .{};
        self.initialized = true;
        return ok;
    }

    /// Stops every in-use channel (ignoring stop errors) before dropping
    /// the MSTP reference, so no pending transfer can wedge the block.
    pub fn deinit(self: *State, ops: anytype) u16 {
        for (&self.channels, 0..) |*ch, i| {
            if (!ch.in_use) continue;
            _ = ops.dmacStop(@intCast(i));
            ch.* = .{};
        }
        const err = ops.mstpDisable(mstp_dmac0_dtc0);
        if (err != ok) {
            ops.fail("mstp disable failed", err);
            return hw_error;
        }
        self.initialized = false;
        return ok;
    }

    fn findFree(self: *const State) u8 {
        for (self.channels, 0..) |ch, i| {
            if (!ch.in_use) return @intCast(i);
        }
        return channel_none;
    }

    pub fn request(self: *State, ops: anytype, req: ?*const Request, out: ?*u8) u16 {
        const r = req orelse return ops.nullPtr("request must not be NULL");
        const o = out orelse return ops.nullPtr("out_channel must not be NULL");
        if (!self.initialized) return not_initialized;
        const verr = validate(r);
        if (verr != ok) return verr;
        const ch = self.findFree();
        if (ch == channel_none) {
            ops.logError("no free channel");
            return no_mem;
        }
        const cfg = pack(r);
        // Publish callback/in_use state before arming DMAC hardware so a fast
        // completion ISR can never race ahead of callback registration.
        self.channels[ch] = .{ .on_complete = r.on_complete, .ctx = r.ctx, .in_use = true };
        self.requests[ch] = r.*;
        const OpsT = switch (@typeInfo(@TypeOf(ops))) {
            .pointer => |p| p.child,
            else => @TypeOf(ops),
        };
        if (@hasDecl(OpsT, "dsb")) ops.dsb();
        const derr = if (@hasDecl(OpsT, "dmacStartTriggered"))
            ops.dmacStartTriggered(ch, &cfg, r.trigger)
        else
            ops.dmacStart(ch, &cfg);
        if (derr != ok) {
            self.channels[ch] = .{};
            self.requests[ch] = .{};
            ops.fail("dmac_start failed", derr);
            return hw_error;
        }
        o.* = ch;
        return ok;
    }

    /// ra8_dmac_stop drops one MSTP reference; init holds the root one.
    pub fn release(self: *State, ops: anytype, channel: u8) u16 {
        if (channel >= channel_count) return invalid_arg;
        if (!self.channels[channel].in_use) return invalid_state;
        const err = ops.dmacStop(channel);
        if (err != ok) {
            ops.fail("dmac_stop failed", err);
            return hw_error;
        }
        self.channels[channel] = .{};
        return ok;
    }

    pub fn peek(self: *const State, channel: u8) ?*const Request {
        if (channel >= channel_count) return null;
        if (!self.channels[channel].in_use) return null;
        return &self.requests[channel];
    }

    pub fn isBusy(self: *const State, ops: anytype, channel: u8, out: ?*bool) u16 {
        const o = out orelse return ops.nullPtr("out_busy must not be NULL");
        if (channel >= channel_count) return invalid_arg;
        o.* = self.channels[channel].in_use;
        return ok;
    }

    pub fn dispatch(self: *const State, channel: u8) void {
        if (channel >= channel_count) return;
        const ch = self.channels[channel];
        if (!ch.in_use) return;
        if (ch.on_complete) |cb| cb(ch.ctx);
    }
};

const std = @import("std");
const dma = @This();

const Ops = struct {
    mstp_err: u16 = 0,
    start_err: u16 = 0,
    stop_err: u16 = 0,
    enabled: usize = 0,
    disabled: usize = 0,
    started: usize = 0,
    stopped: usize = 0,
    last_cfg: dma.Config = .{},
    errors: usize = 0,
    fail_err: u16 = 0,

    pub fn mstpEnable(self: *Ops, id: u16) u16 {
        std.debug.assert(id == dma.mstp_dmac0_dtc0);
        self.enabled += 1;
        return self.mstp_err;
    }
    pub fn mstpDisable(self: *Ops, id: u16) u16 {
        std.debug.assert(id == dma.mstp_dmac0_dtc0);
        self.disabled += 1;
        return self.mstp_err;
    }
    pub fn dmacStart(self: *Ops, channel: u8, cfg: *const dma.Config) u16 {
        std.debug.assert(channel < dma.channel_count);
        self.started += 1;
        self.last_cfg = cfg.*;
        return self.start_err;
    }
    pub fn dmacStop(self: *Ops, _: u8) u16 {
        self.stopped += 1;
        return self.stop_err;
    }
    pub fn nullPtr(self: *Ops, _: [:0]const u8) u16 {
        self.errors += 1;
        return dma.null_ptr;
    }
    pub fn logError(self: *Ops, _: [:0]const u8) void {
        self.errors += 1;
    }
    pub const logInfo = mmio_bus.NoopOps.logInfo;
    pub fn fail(self: *Ops, _: [:0]const u8, err: u16) void {
        self.errors += 1;
        self.fail_err = err;
    }
};

var hits: u32 = 0;
fn onDone(ctx: ?*anyopaque) void {
    const raw = ctx orelse return;
    const p: *u32 = @ptrCast(@alignCast(raw));
    p.* += 1;
}

const word_req = dma.Request{ .src_addr = 0x2000_0000, .dst_addr = 0x4000_1000, .count = 16, .width = dma.width_word, .src_inc = true, .on_complete = &onDone, .ctx = &hits };

fn ready(ops: *Ops) !dma.State {
    var s: dma.State = .{};
    try std.testing.expectEqual(dma.ok, s.init(ops));
    return s;
}

test "a request before init is refused and nulls are logged" {
    var ops: Ops = .{};
    var s: dma.State = .{};
    var ch: u8 = 0;
    try std.testing.expectEqual(dma.not_initialized, s.request(&ops, &word_req, &ch));
    try std.testing.expectEqual(dma.null_ptr, s.request(&ops, null, &ch));
    try std.testing.expectEqual(dma.null_ptr, s.request(&ops, &word_req, null));
    try std.testing.expectEqual(@as(usize, 2), ops.errors);
    try std.testing.expectEqual(@as(usize, 0), ops.started);
}

test "init failing at MSTP reports hw_init_failed" {
    var ops: Ops = .{ .mstp_err = 0x201 };
    var s: dma.State = .{};
    try std.testing.expectEqual(dma.hw_init_failed, s.init(&ops));
    try std.testing.expect(!s.initialized);
    try std.testing.expectEqual(@as(u16, 0x201), ops.fail_err);
}

test "requests take channels in order and pack the DMAC config" {
    var ops: Ops = .{};
    var s = try ready(&ops);
    var ch: u8 = 0xAA;
    try std.testing.expectEqual(dma.ok, s.request(&ops, &word_req, &ch));
    try std.testing.expectEqual(@as(u8, 0), ch);
    try std.testing.expectEqual(@as(u32, 0x2000_0000), ops.last_cfg.src);
    try std.testing.expectEqual(@as(u32, 0x4000_1000), ops.last_cfg.dst);
    try std.testing.expectEqual(@as(u16, 16), ops.last_cfg.count);
    try std.testing.expectEqual(dma.width_word, ops.last_cfg.width);
    try std.testing.expect(ops.last_cfg.src_inc and !ops.last_cfg.dst_inc);
    try std.testing.expectEqual(@as(u8, 0), ops.last_cfg.mode);
    const peeked = s.peek(0) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u16, 16), peeked.count);
    try std.testing.expectEqual(dma.ok, s.request(&ops, &word_req, &ch));
    try std.testing.expectEqual(@as(u8, 1), ch);
}

test "zero count and a too-wide element are invalid" {
    var ops: Ops = .{};
    var s = try ready(&ops);
    var ch: u8 = 0;
    var r = word_req;
    r.count = 0;
    try std.testing.expectEqual(dma.invalid_arg, s.request(&ops, &r, &ch));
    r = word_req;
    r.width = 3;
    try std.testing.expectEqual(dma.invalid_arg, s.request(&ops, &r, &ch));
    try std.testing.expectEqual(@as(usize, 0), ops.started);
}

test "eight channels, then no_mem; a failed start keeps the channel free" {
    var ops: Ops = .{};
    var s = try ready(&ops);
    var ch: u8 = 0;
    ops.start_err = 0x204;
    try std.testing.expectEqual(dma.hw_error, s.request(&ops, &word_req, &ch));
    try std.testing.expectEqual(@as(?*const dma.Request, null), s.peek(0));
    ops.start_err = 0;
    for (0..dma.channel_count) |_| try std.testing.expectEqual(dma.ok, s.request(&ops, &word_req, &ch));
    try std.testing.expectEqual(dma.no_mem, s.request(&ops, &word_req, &ch));
}

test "release frees a channel, refuses a free or bad one, and maps stop errors" {
    var ops: Ops = .{};
    var s = try ready(&ops);
    var ch: u8 = 0;
    try std.testing.expectEqual(dma.ok, s.request(&ops, &word_req, &ch));
    try std.testing.expectEqual(dma.invalid_arg, s.release(&ops, dma.channel_count));
    try std.testing.expectEqual(dma.invalid_state, s.release(&ops, 1));
    ops.stop_err = 0x203;
    try std.testing.expectEqual(dma.hw_error, s.release(&ops, ch));
    var busy = false;
    try std.testing.expectEqual(dma.ok, s.isBusy(&ops, ch, &busy));
    try std.testing.expect(busy);
    ops.stop_err = 0;
    try std.testing.expectEqual(dma.ok, s.release(&ops, ch));
    try std.testing.expectEqual(dma.ok, s.isBusy(&ops, ch, &busy));
    try std.testing.expect(!busy);
    try std.testing.expectEqual(dma.invalid_arg, s.isBusy(&ops, dma.channel_count, &busy));
    try std.testing.expectEqual(dma.null_ptr, s.isBusy(&ops, 0, null));
}

test "dispatch runs the stored callback; deinit stops live channels" {
    var ops: Ops = .{};
    var s = try ready(&ops);
    var ch: u8 = 0;
    hits = 0;
    try std.testing.expectEqual(dma.ok, s.request(&ops, &word_req, &ch));
    s.dispatch(ch);
    s.dispatch(5);
    s.dispatch(dma.channel_count);
    try std.testing.expectEqual(@as(u32, 1), hits);
    ops.stop_err = 0x204;
    try std.testing.expectEqual(dma.ok, s.deinit(&ops));
    try std.testing.expectEqual(@as(usize, 1), ops.stopped);
    try std.testing.expect(!s.initialized);
    try std.testing.expectEqual(@as(?*const dma.Request, null), s.peek(ch));
    s.initialized = true;
    ops.mstp_err = 0x204;
    try std.testing.expectEqual(dma.hw_error, s.deinit(&ops));
    try std.testing.expect(s.initialized);
}

test "fast DMA completion during dmacStart sees registered callback and dsb ordering" {
    const FastOps = struct {
        state: *dma.State,
        dsb_calls: usize = 0,
        dsb_before_start: bool = false,
        start_err: u16 = 0,
        fire_immediately: bool = true,

        pub fn mstpEnable(_: *@This(), _: u16) u16 {
            return dma.ok;
        }
        pub fn dsb(self: *@This()) void {
            self.dsb_calls += 1;
        }
        pub fn dmacStart(self: *@This(), channel: u8, _: *const dma.Config) u16 {
            self.dsb_before_start = self.dsb_calls > 0;
            if (self.start_err != dma.ok) return self.start_err;
            if (self.fire_immediately) self.state.dispatch(channel);
            return dma.ok;
        }
        pub fn nullPtr(_: *@This(), _: [:0]const u8) u16 {
            return dma.null_ptr;
        }
        pub fn logError(_: *@This(), _: [:0]const u8) void {}
        pub const logInfo = mmio_bus.NoopOps.logInfo;
        pub fn fail(_: *@This(), _: [:0]const u8, _: u16) void {}
    };

    var s: dma.State = .{};
    var ops: FastOps = .{ .state = &s };
    try std.testing.expectEqual(dma.ok, s.init(&ops));

    var ch: u8 = 0xFF;
    hits = 0;
    try std.testing.expectEqual(dma.ok, s.request(&ops, &word_req, &ch));
    try std.testing.expect(ops.dsb_before_start);
    try std.testing.expectEqual(@as(u8, 0), ch);
    try std.testing.expectEqual(@as(u32, 1), hits);

    // Failed dmacStart must roll back both channel state and request metadata.
    ops.fire_immediately = false;
    ops.start_err = 0x204;
    try std.testing.expectEqual(dma.hw_error, s.request(&ops, &word_req, &ch));
    try std.testing.expectEqual(@as(?*const dma.Request, null), s.peek(1));
    s.dispatch(1);
    try std.testing.expectEqual(@as(u32, 1), hits);
}

test "pack sets enable_dtie iff on_complete is non-null (RA8FW-2212)" {
    const no_cb = dma.Request{ .src_addr = 0x2000_0000, .dst_addr = 0x2000_0100, .count = 4 };
    try std.testing.expect(!dma.pack(&no_cb).enable_dtie);
    const dummy = struct {
        fn cb(_: ?*anyopaque) void {}
    }.cb;
    const with_cb = dma.Request{
        .src_addr = 0x2000_0000,
        .dst_addr = 0x2000_0100,
        .count = 4,
        .trigger = 0x42,
        .on_complete = dummy,
    };
    try std.testing.expect(dma.pack(&with_cb).enable_dtie);
}
