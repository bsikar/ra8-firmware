//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the ETHA lifecycle and mode entry points (RA8FW-817). Defines
//! the per-port slots shared with etha_stats/etha_irq and the bench
//! diag array; the register sequences are in internal/etha_life.zig.

const std = @import("std");
const builtin = @import("builtin");
const common = @import("hal_common.zig");
const life = @import("internal/etha_life.zig");
const stats = @import("internal/etha_stats.zig");

const tag = "ETHA";
const port_bases = [_]usize{ 0x403C_A000, 0x403C_C000 };
/// `Ra8Mstp` k_ra8_mstp_eswm: (k_ra8_mstp_reg_c << 8) | 30.
const mstp_eswm: u16 = (2 << 8) | 30;
const wait_ms: u32 = 500;
const wait_inner: u32 = 200_000;

/// `ra8_etha_slot_t`.
const Slot = extern struct { cb: ?*const anyopaque = null, ctx: ?*anyopaque = null, stats: stats.Stats = .{} };

/// Per-port handler and counter slots; etha_stats and etha_irq
/// reach them by this name.
pub const ra8_etha_slots_slot = common.SharedVar([port_bases.len]Slot, "__ra8_hal_etha_life_ra8_etha_slots", .{ .{}, .{} });
/// Last EAMS.OPS seen by the mode poll, per port. Bench-only (JLink memprobe).
pub const ra8_etha_diag_last_eams_slot = common.SharedVar([port_bases.len]u32, "__ra8_hal_etha_life_ra8_etha_diag_last_eams", .{ 0, 0 });

comptime {
    if (@sizeOf(life.Config) != 16) @compileError("ra8_etha_config_t is 16 bytes");
    // Two pointers then the 28-byte counters, padded to pointer alignment:
    // 36 bytes on the M85, 48 on a 64-bit host (RA8FW-1030).
    if (@sizeOf(Slot) != std.mem.alignForward(usize, 2 * @sizeOf(usize) + 28, @alignOf(usize))) @compileError("ra8_etha_slot_t layout");
    if (@offsetOf(Slot, "stats") != 2 * @sizeOf(usize)) @compileError("ra8_etha_slot_t layout");
}

const Mmio = common.OffsetMmio;

fn fail(code: u16, msg: [:0]const u8) u16 {
    common.logError(tag, msg);
    return code;
}

fn regs(p: u8) Mmio {
    return .{ .base = port_bases[p] };
}

fn portOk(p: u8) bool {
    return p < port_bases.len;
}

pub fn ra8_etha_init(p: u8, cfg: ?*const life.Config) u16 {
    const c = cfg orelse return fail(common.err_null_ptr, "etha_init: cfg must not be nullptr");
    if (!portOk(p)) return fail(common.err_invalid_arg, "etha_init: port out of range");
    const err = common.ra8_mstp_enable(mstp_eswm);
    if (err != common.ok) {
        common.logError(tag, "etha_init: mstp enable");
        common.logErrorVal(tag, "Error", err);
        return err;
    }
    life.init(regs(p), c);
    ra8_etha_slots_slot.ptr().*[p] = .{};
    common.logInfo(tag, "etha_init");
    return common.ok;
}

pub fn ra8_etha_deinit(p: u8) u16 {
    if (!portOk(p)) return fail(common.err_invalid_arg, "etha_deinit: port out of range");
    life.deinit(regs(p));
    ra8_etha_slots_slot.ptr().*[p] = .{};
    return common.ok;
}

pub fn ra8_etha_enter_stop(p: u8) u16 {
    if (!portOk(p)) return fail(common.err_invalid_arg, "etha_enter_stop: port out of range");
    regs(p).write32(life.off_eamc, life.opc_disable);
    return common.ok;
}

pub fn ra8_etha_exit_stop(p: u8) u16 {
    if (!portOk(p)) return fail(common.err_invalid_arg, "etha_exit_stop: port out of range");
    regs(p).write32(life.off_eamc, life.opc_operation);
    return common.ok;
}

pub fn ra8_etha_reset(p: u8) u16 {
    if (!portOk(p)) return fail(common.err_invalid_arg, "etha_reset: port out of range");
    life.reset(regs(p));
    return common.ok;
}

pub fn ra8_etha_set_mode(p: u8, mode: u8) u16 {
    if (!portOk(p) or mode > life.mask_opc) return fail(common.err_invalid_arg, "etha_set_mode: bad arg");
    regs(p).write32(life.off_eamc, mode & life.mask_opc);
    if (!life.waits(mode)) return common.ok;
    return waitMode(p, mode & life.mask_ops);
}

fn waitMode(p: u8, target: u32) u16 {
    const eams: *volatile u32 = @ptrFromInt(port_bases[p] + life.off_eams);
    var ms: u32 = 0;
    while (ms < wait_ms) : (ms += 1) {
        var i: u32 = 0;
        while (i < wait_inner) : (i += 1) {
            const ops = eams.* & life.mask_ops;
            ra8_etha_diag_last_eams_slot.ptr().*[p & 1] = ops;
            const cond = ops == target;
            if (common.waitEval(eams, i, cond)) return common.ok;
        }
    }
    return fail(common.err_hw_timeout, "etha_set_mode: EAMS.OPS never reached requested mode");
}
