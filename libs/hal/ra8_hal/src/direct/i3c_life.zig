//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for I3C init/deinit, attach_handler and dispatch (RA8FW-819).
//! Defines `s_i3c_chan`, which the other i3c_*.zig units read through
//! ra8_i3c_internal. Register sequences are in internal/i3c_life.zig.

const common = @import("../hal_common.zig");
const ctl = @import("../internal/i3c_ctl.zig");
const life = @import("../internal/i3c_life.zig");

const tag = "I3C";
/// `Ra8Mstp` k_ra8_mstp_i3c: (k_ra8_mstp_reg_b << 8) | 4.
const mstp_i3c: u16 = (1 << 8) | 4;
/// `k_ra8_i3c_mode_i2c`; any other mode takes the native path, as the C did.
const mode_i2c: u8 = 1;
/// `k_ra8_i3c_i2c_channel_count`.
const channel_count = 1;

/// `ra8_i3c_cfg_t`.
pub const Cfg = extern struct { mode: u8, bus_hz: u32, pclka_hz: u32 };
/// `ra8_i3c_i2c_cfg_t`.
const I2cCfg = extern struct { bus_hz: u32, pclka_hz: u32 };
/// `ra8_i3c_chan_state_t`.
const Chan = extern struct { initialized: bool = false, mode: u8 = 0 };
/// `ra8_i3c_event_fn_t`.
const EventFn = *const fn (ctx: ?*anyopaque, status: u32) callconv(.c) void;

/// Per-channel mode and init flag; the other I3C units and the C tests read it by this name.
inline fn ra8_i3c_chan_ptr() *[channel_count]Chan {
    return @ptrCast(@alignCast(@import("../i3c_life.zig").ra8_i3c_chan_slot.ptr()));
}
pub const handler_fn_slot = common.SharedVar(?EventFn, "__ra8_hal_direct_i3c_life_handler_fn", null);
pub const handler_ctx_slot = common.SharedVar(?*anyopaque, "__ra8_hal_direct_i3c_life_handler_ctx", null);

inline fn ra8_i3c_i2c_init(_p0: u8, _p1: *const I2cCfg) u16 {
    const target = @import("../i3c_i2c.zig").ra8_i3c_i2c_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_i3c_i2c_deinit(_p0: u8) u16 {
    const target = @import("../i3c_i2c.zig").ra8_i3c_i2c_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
const ra8_i3c_i2c_get_errors = @import("i3c_i2c_control.zig").ra8_i3c_i2c_get_errors;
const ra8_i3c_i2c_clear_errors = @import("i3c_i2c_control.zig").ra8_i3c_i2c_clear_errors;

comptime {
    if (@sizeOf(Cfg) != 12) @compileError("ra8_i3c_cfg_t is 12 bytes");
    if (@sizeOf(Chan) != 2) @compileError("ra8_i3c_chan_state_t is 2 bytes");
}

const Mmio = common.FixedMmio(ctl.base);

pub fn ra8_i3c_init(channel: u8, cfg: ?*const Cfg) u16 {
    const c = cfg orelse {
        common.logError(tag, "i3c_init: cfg");
        return common.err_null_ptr;
    };
    if (channel >= channel_count) return common.err_invalid_arg;
    if (c.mode == mode_i2c) {
        const e = ra8_i3c_i2c_init(channel, &.{ .bus_hz = c.bus_hz, .pclka_hz = c.pclka_hz });
        if (e != common.ok) return e;
    } else {
        const e = common.ra8_mstp_enable(mstp_i3c);
        if (e != common.ok) {
            common.logError(tag, "i3c_init: mstp enable");
            common.logErrorVal(tag, "Error", e);
            return e;
        }
        life.nativeInit(Mmio{});
    }
    ra8_i3c_chan_ptr().*[channel] = .{ .initialized = true, .mode = c.mode };
    common.logInfo(tag, "i3c_init");
    return common.ok;
}

pub fn ra8_i3c_deinit(channel: u8) u16 {
    if (channel >= channel_count) return common.err_invalid_arg;
    var err: u16 = undefined;
    if (ra8_i3c_chan_ptr().*[channel].mode == mode_i2c) {
        err = ra8_i3c_i2c_deinit(channel);
    } else {
        life.nativeDeinit(Mmio{});
        handler_fn_slot.ptr().* = null;
        handler_ctx_slot.ptr().* = null;
        err = common.ra8_mstp_disable(mstp_i3c);
    }
    ra8_i3c_chan_ptr().*[channel].initialized = false;
    return err;
}

pub fn ra8_i3c_attach_handler(channel: u8, f: ?EventFn, ctx: ?*anyopaque) u16 {
    if (channel >= channel_count) return common.err_invalid_arg;
    handler_fn_slot.ptr().* = f;
    handler_ctx_slot.ptr().* = ctx;
    return common.ok;
}

/// ISR-safe: snapshots the handler, then surfaces either the IIC_B error
/// mask (I2C-compat) or the latched INST flags (native).
pub fn ra8_i3c_dispatch(channel: u8) void {
    if (channel >= channel_count) return;
    const f = handler_fn_slot.ptr().*;
    const ctx = handler_ctx_slot.ptr().*;
    var mask: u32 = undefined;
    if (ra8_i3c_chan_ptr().*[channel].mode == mode_i2c) {
        var m: u8 = 0;
        _ = ra8_i3c_i2c_get_errors(channel, &m);
        _ = ra8_i3c_i2c_clear_errors(channel);
        mask = m;
    } else {
        mask = life.takeStatus(Mmio{});
    }
    if (f) |call| call(ctx, mask);
}
