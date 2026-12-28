//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_touch (RA8FW-790). The GT911 is
//! reached through the injected ra8_i2c_bus_ops_t seam.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("hal_common.zig");
const t = @import("internal/touch.zig");

const tag = "TOUCH";
const ok = common.ok;

const EventFn = *const fn (?*anyopaque) callconv(.c) void;
const BusOps = @import("fw_if").i2c_bus_ops.BusOps;

/// ra8_touch_cfg_t.
const Cfg = extern struct { bus: BusOps, target_7b: u8, irq_pin: u8, max_points: u8 };

/// ra8_icu_irq_cfg_t.
const IcuCfg = extern struct { sense: u8, filter_div: u8, filter_en: bool };

comptime {
    const p = @sizeOf(usize);
    if (@offsetOf(Cfg, "target_7b") != 4 * p) @compileError("Cfg.target_7b");
    if (@offsetOf(Cfg, "max_points") != 4 * p + 2) @compileError("Cfg.max_points");
}

inline fn ra8_icu_configure_irq_pin(_p0: u8, _p1: *const IcuCfg) u16 {
    const target = @import("icu.zig").ra8_icu_configure_irq_pin;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}

const State = struct {
    cb: ?EventFn = null,
    ctx: ?*anyopaque = null,
    bus: BusOps = .{ .write = null, .read = null, .transfer = null, .ctx = null },
    target_7b: u8 = 0,
    max_points: u8 = 0,
    irq_pin: u8 = 0,
    opened: bool = false,
};

pub const state_slot = common.SharedVar(State, "__ra8_hal_touch_state", .{});

/// The live bus: register reads go through transfer, writes through write.
const Bus = struct {
    pub fn read(_: Bus, reg: u16, buf: []u8) u16 {
        const transfer_fn = state_slot.ptr().*.bus.transfer orelse return common.err_null_ptr;
        const n = std.math.cast(u32, buf.len) orelse return common.err_invalid_size;
        const r = t.packReg(reg);
        return transfer_fn(state_slot.ptr().*.bus.ctx, state_slot.ptr().*.target_7b, &r, r.len, buf.ptr, n);
    }
    pub fn writeByte(_: Bus, reg: u16, value: u8) u16 {
        const write_fn = state_slot.ptr().*.bus.write orelse return common.err_null_ptr;
        const r = t.packReg(reg);
        const payload = [_]u8{ r[0], r[1], value };
        return write_fn(state_slot.ptr().*.bus.ctx, state_slot.ptr().*.target_7b, &payload, payload.len, true);
    }
};

/// RA8_RETURN_ON_ERROR: the message, then "Error" with the code.
fn failed(err: u16, msg: [:0]const u8) bool {
    if (err == ok) return false;
    common.logError(tag, msg);
    common.logErrorVal(tag, "Error", err);
    return true;
}

fn validate(cfg: *const Cfg) u16 {
    if (cfg.bus.write == null or cfg.bus.transfer == null) return common.err_invalid_arg;
    if (!t.validAddr(cfg.target_7b)) return common.err_invalid_arg;
    return ok;
}

/// Pins at or above 32 (the unset sentinel included) mean polling only.
fn attachIrqPin(pin: u8) u16 {
    if (pin >= t.irq_pin_count) return ok;
    const icu = IcuCfg{ .sense = 0, .filter_div = 0, .filter_en = false };
    return ra8_icu_configure_irq_pin(pin, &icu);
}

fn finalise(cfg: *const Cfg) u16 {
    const bus = Bus{};
    const pid = t.checkProductId(bus);
    if (pid != ok) return pid;
    _ = bus.writeByte(t.reg_status, t.cmd_clear_status);
    return attachIrqPin(cfg.irq_pin);
}

pub fn ra8_touch_open(cfg: ?*const Cfg) u16 {
    const c = cfg orelse return common.nullPtr(tag, "ra8_touch_open: cfg");
    if (state_slot.ptr().*.opened) return common.err_invalid_state;
    const v_err = validate(c);
    if (failed(v_err, "ra8_touch_open: cfg validation")) return v_err;
    state_slot.ptr().*.bus = c.bus;
    state_slot.ptr().*.target_7b = c.target_7b;
    state_slot.ptr().*.irq_pin = c.irq_pin;
    state_slot.ptr().*.max_points = t.clampCap(c.max_points);
    const fin = finalise(c);
    if (failed(fin, "ra8_touch_open: finalise")) {
        state_slot.ptr().* = .{};
        return fin;
    }
    state_slot.ptr().*.cb = null;
    state_slot.ptr().*.ctx = null;
    state_slot.ptr().*.opened = true;
    common.logInfo(tag, "ra8_touch_open");
    return ok;
}

pub fn ra8_touch_close() u16 {
    if (!state_slot.ptr().*.opened) return common.err_not_initialized;
    state_slot.ptr().*.cb = null;
    state_slot.ptr().*.ctx = null;
    state_slot.ptr().*.opened = false;
    return ok;
}

pub fn ra8_touch_attach_handler(fn_ptr: ?EventFn, ctx: ?*anyopaque) u16 {
    if (!state_slot.ptr().*.opened) return common.err_not_initialized;
    state_slot.ptr().*.cb = fn_ptr;
    state_slot.ptr().*.ctx = ctx;
    return ok;
}

pub fn ra8_touch_dispatch_irq() void {
    const f = state_slot.ptr().*.cb;
    const ctx = state_slot.ptr().*.ctx;
    if (f) |call| call(ctx);
}

pub fn ra8_touch_read(out_points: ?[*]t.Point, max_count: u8, got_count: ?*u8) u16 {
    const out = out_points orelse return common.nullPtr(tag, "ra8_touch_read: out_points");
    const got = got_count orelse return common.nullPtr(tag, "ra8_touch_read: got_count");
    if (max_count == 0) {
        got.* = 0;
        return common.err_invalid_arg;
    }
    if (!state_slot.ptr().*.opened) {
        got.* = 0;
        return common.err_not_initialized;
    }
    return t.readFrame(Bus{}, out, max_count, state_slot.ptr().*.max_points, got);
}

/// The GT911 is factory-calibrated.
pub fn ra8_touch_calibrate() u16 {
    return ok;
}

/// The C kept this under UNIT_TEST; only hosted builds carry it.
pub fn testDecode(raw: ?[*]const u8, n_points: u8, out_points: ?[*]t.Point, max_count: u8, got_count: ?*u8) u16 {
    const r = raw orelse return common.nullPtr(tag, "test_decode: raw");
    const out = out_points orelse return common.nullPtr(tag, "test_decode: out_points");
    const got = got_count orelse return common.nullPtr(tag, "test_decode: got_count");
    if (max_count == 0) {
        got.* = 0;
        return common.err_invalid_arg;
    }
    t.decodeBlock(r, n_points, out, max_count, got);
    return ok;
}
