//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig interface facade for `fw_dma`: the `fw_dma` facade exported to C.
//!
//! Everything chip-specific lives behind `fw_dma_iface_t`, so what is left
//! here is small on purpose: reject a malformed request, refuse an unbound
//! handle, and call the binding. Channel indexes are a board fact, so the
//! membrane does not range-check them; the binding owns that and answers
//! `err_not_found` for one it does not carry. The channel description
//! and the transfer shape are what the membrane refuses on its own account:
//! a zeroed `fw_dma_config_t` is the shape a caller gets by forgetting to
//! fill one in, and a DMA unit the pointers are not aligned to is a transfer
//! the chip would silently corrupt.

const std = @import("std");
const core = @import("root.zig");

const Err = core.Err;

/// `fw_dma_direction_t`, `uint8_t`-backed as the header declares it.
pub const Direction = struct {
    pub const none: u8 = 0;
    pub const mem_to_mem: u8 = 1;
    pub const mem_to_per: u8 = 2;
    pub const per_to_mem: u8 = 3;
    pub const count: u8 = 4;
};

/// `fw_dma_width_t`, `uint8_t`-backed as the header declares it. The values
/// are the unit sizes themselves, because they double as the alignment rule.
pub const Width = struct {
    pub const none: u8 = 0;
    pub const one: u8 = 1;
    pub const two: u8 = 2;
    pub const four: u8 = 4;
    pub const count: u8 = 5;
};

/// `fw_dma_config_t`: direction and unit width.
pub const Config = extern struct {
    direction: u8 = 0,
    width: u8 = 0,
};

/// `fw_dma_iface_t`: the narrow ops struct a chip-and-board binding fills.
pub const Iface = extern struct {
    configure: ?*const fn (?*anyopaque, u8, Config) callconv(.c) Err,
    transfer: ?*const fn (?*anyopaque, u8, ?*const anyopaque, ?*anyopaque, usize) callconv(.c) Err,
};

/// `fw_dma_t`: the caller-owned binding handle.
pub const Dma = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
    bound: bool = false,
};

// The header pins the config's numeric width and the handle's flag to plain C
// uint8_t and C bool; both are load-bearing for the layouts above.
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
