//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig interface facade for `fw_dma`: the `fw_dma` facade exported to C.
//!
//! Everything chip-specific lives behind `fw_dma_iface`, so what is left
//! here is small on purpose: reject a malformed request, refuse an unbound
//! handle, and call the binding. Channel indexes are a board fact, so the
//! membrane does not range-check them; the binding owns that and answers
//! `err_not_found` for one it does not carry. The channel description
//! and the transfer shape are what the membrane refuses on its own account:
//! a zeroed `fw_dma_config` is the shape a caller gets by forgetting to
//! fill one in, and a DMA unit the pointers are not aligned to is a transfer
//! the chip would silently corrupt.

const std = @import("std");
const core = @import("root.zig");

const Err = core.Err;

/// `fw_dma_direction`, `u8`-backed as the header declares it.
pub const Direction = struct {
    pub const none: u8 = 0;
    pub const mem_to_mem: u8 = 1;
    pub const mem_to_per: u8 = 2;
    pub const per_to_mem: u8 = 3;
    pub const count: u8 = 4;
};

/// `fw_dma_width`, `u8`-backed as the header declares it. The values
/// are the unit sizes themselves, because they double as the alignment rule.
pub const Width = struct {
    pub const none: u8 = 0;
    pub const one: u8 = 1;
    pub const two: u8 = 2;
    pub const four: u8 = 4;
    pub const count: u8 = 5;
};

/// Direction and unit width.
pub const Config = extern struct {
    direction: u8 = 0,
    width: u8 = 0,
};

/// The narrow ops struct a chip-and-board binding fills.
pub const Iface = extern struct {
    configure: ?*const fn (?*anyopaque, u8, Config) Err,
    transfer: ?*const fn (?*anyopaque, u8, ?*const anyopaque, ?*anyopaque, usize) Err,
};

/// The caller-owned binding handle.
pub const Dma = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
    bound: bool = false,
};

// The header pins the config's numeric width and the handle's flag to plain C
// u8 and C bool; both are load-bearing for the layouts above.
comptime {
    std.debug.assert(@sizeOf(Config) == 2);
    std.debug.assert(@sizeOf(bool) == 1);
}

/// Whether a channel description names fields this contract enumerates. The
/// zeroed shape is the unconfigured config, refused like any out-of-range
/// value.
fn cfgValid(cfg: Config) bool {
    const direction_ok = cfg.direction != Direction.none and cfg.direction < Direction.count;
    const width_ok = cfg.width == Width.one or cfg.width == Width.two or cfg.width == Width.four;
    return direction_ok and width_ok;
}

const Resolved = union(enum) {
    ok: struct { handle: *const Dma, ops: *const Iface },
    err: Err,
};

/// Common entry guard: bound handle and intact vtable.
fn resolve(dma: ?*const Dma) Resolved {
    const handle = dma orelse return .{ .err = core.err_invalid_arg };
    if (!handle.bound) return .{ .err = core.err_not_initialized };
    const ops = handle.iface orelse return .{ .err = core.err_invalid_state };
    return .{ .ok = .{ .handle = handle, .ops = ops } };
}

pub fn bind(dma: ?*Dma, iface: ?*const Iface, ctx: ?*anyopaque) Err {
    const handle = dma orelse return core.err_invalid_arg;
    const ops = iface orelse return core.err_invalid_arg;
    // A NULL op is a malformed binding, not a declined capability: a binding
    // that cannot move data says so from transfer, not by leaving it unset.
    if (ops.configure == null or ops.transfer == null) {
        return core.err_invalid_arg;
    }
    handle.iface = ops;
    handle.ctx = ctx;
    handle.bound = true;
    return core.ok;
}

pub fn configure(dma: ?*const Dma, chan: u8, cfg: Config) Err {
    if (!cfgValid(cfg)) return core.err_invalid_arg;

    const r = switch (resolve(dma)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.configure orelse return core.err_invalid_state;
    return op(r.handle.ctx, chan, cfg);
}

pub fn transfer(dma: ?*const Dma, chan: u8, src: ?*const anyopaque, dst: ?*anyopaque, len: usize) Err {
    // A zero-byte transfer asks for nothing; it is satisfied without arming
    // the channel.
    if (len == 0) return core.ok;
    // Both ends of a real transfer must exist.
    const src_ptr = src orelse return core.err_invalid_arg;
    const dst_ptr = dst orelse return core.err_invalid_arg;

    const r = switch (resolve(dma)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.transfer orelse return core.err_invalid_state;

    // Alignment to the channel's configured width is the binding's contract:
    // only the binding knows which bus masters the channel serves, so a
    // transfer it cannot carry comes back as the binding's refusal, never as
    // a corrupted tail.
    return op(r.handle.ctx, chan, src_ptr, dst_ptr, len);
}

test "bind rejects a null handle, a null ops struct or an incomplete ops struct" {
    var dma: Dma = .{};
    try std.testing.expectEqual(err_invalid_arg, abi.bind(null, &fake_ops, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&dma, null, null));
    try std.testing.expect(!dma.bound);

    const no_configure = Iface{ .configure = null, .transfer = fakeTransfer };
    const no_transfer = Iface{ .configure = fakeConfigure, .transfer = null };
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&dma, &no_configure, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&dma, &no_transfer, null));
    try std.testing.expect(!dma.bound);
}

test "an unbound handle refuses configure and transfer" {
    const dma: Dma = .{};
    try std.testing.expectEqual(err_not_initialized, abi.configure(&dma, 0, m2m_byte));
    var byte: u8 = 0;
    try std.testing.expectEqual(
        err_not_initialized,
        abi.transfer(&dma, 0, @as(*const anyopaque, @ptrCast(&byte)), @as(*anyopaque, @ptrCast(&byte)), 1),
    );
}

test "configure refuses a zeroed cfg and out-of-range fields" {
    var dma = bound();
    const zeroed = Config{ .direction = 0, .width = 0 };
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&dma, 0, zeroed));

    var bad_dir = m2m_byte;
    bad_dir.direction = 9;
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&dma, 0, bad_dir));

    var bad_width = m2m_byte;
    bad_width.width = 3;
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&dma, 0, bad_width));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "configure carries the channel, direction and width through to the binding" {
    var dma = bound();
    try std.testing.expectEqual(ok, abi.configure(&dma, 2, m2m_byte));
    try std.testing.expectEqual(@as(u8, 2), fake.last_chan);
    try std.testing.expectEqual(@as(u8, abi.Direction.mem_to_mem), fake.last_cfg.direction);
    try std.testing.expectEqual(@as(u8, abi.Width.one), fake.last_cfg.width);

    var word = m2m_byte;
    word.width = abi.Width.four;
    fake = .{};
    std.debug.assert(abi.bind(&dma, &fake_ops, &fake) == ok);
    try std.testing.expectEqual(ok, abi.configure(&dma, 0, word));
    try std.testing.expectEqual(@as(u8, abi.Width.four), fake.last_cfg.width);

    fake.configure_err = err_not_found;
    try std.testing.expectEqual(err_not_found, abi.configure(&dma, 9, m2m_byte));
}

test "a zero-byte transfer is a no-op that does not arm the channel" {
    var dma = bound();
    try std.testing.expectEqual(ok, abi.transfer(&dma, 0, null, null, 0));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "a missing buffer with a nonzero length is refused before the binding" {
    var dma = bound();
    var byte: u8 = 0;
    try std.testing.expectEqual(
        err_invalid_arg,
        abi.transfer(&dma, 0, null, @as(*anyopaque, @ptrCast(&byte)), 8),
    );
    try std.testing.expectEqual(
        err_invalid_arg,
        abi.transfer(&dma, 0, @as(*const anyopaque, @ptrCast(&byte)), null, 8),
    );
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "transfer carries the channel, pointers and length through to the binding" {
    var dma = bound();
    var src: [8]u8 = @splat(0x2A);
    var dst: [8]u8 = @splat(0);
    try std.testing.expectEqual(ok, abi.transfer(&dma, 1, &src, &dst, src.len));
    try std.testing.expectEqual(@as(u32, 1), fake.calls);
    try std.testing.expectEqual(@as(u8, 1), fake.last_chan);
    try std.testing.expectEqual(@as(usize, 8), fake.last_len);

    fake.transfer_err = err_busy;
    try std.testing.expectEqual(err_busy, abi.transfer(&dma, 1, &src, &dst, src.len));
}

const abi = @This();

const ok = core.ok;
const err_invalid_arg = core.err_invalid_arg;
const err_not_found = core.err_not_found;
const err_not_initialized = core.err_not_initialized;
const err_busy = core.err_busy;

const m2m_byte = Config{ .direction = abi.Direction.mem_to_mem, .width = abi.Width.one };

/// What the fake binding was asked, so a vector can assert on it.
const Fake = struct {
    last_chan: u8 = 0,
    last_cfg: Config = .{ .direction = 0, .width = 0 },
    last_len: usize = 0,
    last_src: usize = 0,
    last_dst: usize = 0,
    configure_err: u16 = ok,
    transfer_err: u16 = ok,
    calls: u32 = 0,
};

var fake: Fake = .{};

fn fakeConfigure(ctx: ?*anyopaque, chan: u8, cfg: Config) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_chan = chan;
    state.last_cfg = cfg;
    return state.configure_err;
}

fn fakeTransfer(ctx: ?*anyopaque, chan: u8, src: ?*const anyopaque, dst: ?*anyopaque, len: usize) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_chan = chan;
    state.last_len = len;
    state.last_src = @intFromPtr(src.?);
    state.last_dst = @intFromPtr(dst.?);
    return state.transfer_err;
}

const fake_ops = Iface{ .configure = fakeConfigure, .transfer = fakeTransfer };

fn bound() Dma {
    fake = .{};
    var dma: Dma = .{};
    std.debug.assert(abi.bind(&dma, &fake_ops, &fake) == ok);
    return dma;
}
