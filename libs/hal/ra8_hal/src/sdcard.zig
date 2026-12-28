//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for SD card (RA8FW-791). The SDHI driver lives in sdhi.zig
//! and is reached through externs.

const common = @import("hal_common.zig");
const sd = @import("internal/sdcard.zig");

const tag = "SDCARD";
const ok = common.ok;
const bus_width_4bit: u8 = 4;

/// ra8_sdcard_cfg_t.
const Cfg = extern struct { instance: u8, bus_width: u8 };

comptime {
    if (@sizeOf(Cfg) != 2) @compileError("Cfg size");
}

inline fn ra8_sdhi_init(_p0: u8) u16 {
    const target = @import("sdhi.zig").ra8_sdhi_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_sdhi_deinit(_p0: u8) u16 {
    const target = @import("sdhi.zig").ra8_sdhi_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_sdhi_send_command(_p0: u8, _p1: u32, _p2: u32, _p3: *[4]u32) u16 {
    const target = @import("sdhi.zig").ra8_sdhi_send_command;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}
inline fn ra8_sdhi_set_clock(_p0: u8, _p1: u32) u16 {
    const target = @import("sdhi.zig").ra8_sdhi_set_clock;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_sdhi_set_bus_width_4bit(_p0: u8, _p1: u16) u16 {
    const target = @import("sdhi.zig").ra8_sdhi_set_bus_width_4bit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1)));
}
inline fn ra8_sdhi_read_block(_p0: u8, _p1: u32, _p2: [*]u8, _p3: u32) u16 {
    const target = @import("sdhi.zig").ra8_sdhi_read_block;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}
inline fn ra8_sdhi_write_block(_p0: u8, _p1: u32, _p2: [*]const u8, _p3: u32) u16 {
    const target = @import("sdhi.zig").ra8_sdhi_write_block;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2), common.coerceArg(P[3].?, _p3)));
}

const State = struct {
    capacity_blocks: u32 = 0,
    rca: u16 = 0,
    kind: u8 = sd.type_unknown,
    instance: u8 = 0,
    initialized: bool = false,
};

pub const state_slot = common.SharedVar(State, "__ra8_hal_sdcard_state", .{});

/// RA8_RETURN_ON_ERROR: the message, then "Error" with the code.
fn logFailed(err: u16, msg: [:0]const u8) bool {
    if (err == ok) return false;
    common.logError(tag, msg);
    common.logErrorVal(tag, "Error", err);
    return true;
}

const Host = struct {
    instance: u8,
    pub fn send(h: Host, cmd: u32, arg: u32, rsp: *[4]u32) u16 {
        return ra8_sdhi_send_command(h.instance, cmd, arg, rsp);
    }
    pub fn failed(_: Host, err: u16, msg: [:0]const u8) bool {
        return logFailed(err, msg);
    }
};

const Online = struct { rca: u16 = 0, blocks: u32 = 0, high_capacity: bool = false };

/// SDHI bring-up, identify, ACMD41, publish and select. Any card-side
/// failure releases the SDHI again.
fn cardOnline(instance: u8, out: *Online) u16 {
    const hw = ra8_sdhi_init(instance);
    if (logFailed(hw, "sdhi_init")) return hw;
    const host = Host{ .instance = instance };
    const id = sd.identify(host);
    if (id != ok) return release(instance, id);
    var ocr: u32 = 0;
    const e41 = sd.acmd41(host, &ocr);
    if (e41 != ok) return release(instance, e41);
    out.high_capacity = ocr & sd.ocr_ccs != 0;
    const pub_err = sd.publishAndSelect(host, &out.rca, &out.blocks);
    if (pub_err != ok) return release(instance, pub_err);
    return ok;
}

fn release(instance: u8, err: u16) u16 {
    _ = ra8_sdhi_deinit(instance);
    return err;
}

/// Best effort: a failed 4-bit switch stays on the 1-bit bus.
fn negotiateWidth(instance: u8, width: u8, rca: u16) void {
    if (width != bus_width_4bit) return;
    const we = ra8_sdhi_set_bus_width_4bit(instance, rca);
    if (we != ok) common.logInfoVal(tag, "4-bit negotiation failed; staying 1-bit", we);
}

pub fn ra8_sdcard_init(cfg: ?*const Cfg) u16 {
    const c = cfg orelse return common.nullPtr(tag, "cfg");
    if (state_slot.ptr().*.initialized) return common.err_invalid_state;
    var on = Online{};
    const on_err = cardOnline(c.instance, &on);
    if (on_err != ok) return on_err;
    negotiateWidth(c.instance, c.bus_width, on.rca);
    const clk = ra8_sdhi_set_clock(c.instance, sd.default_clk_div);
    if (logFailed(clk, "set_clock")) return clk;
    state_slot.ptr().* = .{
        .capacity_blocks = on.blocks,
        .rca = on.rca,
        .kind = sd.classify(on.high_capacity, on.blocks),
        .instance = c.instance,
        .initialized = true,
    };
    common.logInfoVal(tag, "sdcard init blocks", on.blocks);
    return ok;
}

fn checkRange(lba: u32, count: u32) u16 {
    if (count == 0) return common.err_invalid_arg;
    if (!state_slot.ptr().*.initialized) return common.err_invalid_state;
    if (!sd.rangeValid(lba, count, state_slot.ptr().*.capacity_blocks)) return common.err_out_of_range;
    return ok;
}

pub fn ra8_sdcard_read_blocks(lba: u32, buf: ?[*]u8, count: u32) u16 {
    const b = buf orelse return common.nullPtr(tag, "buf");
    const err = checkRange(lba, count);
    if (err != ok) return err;
    return ra8_sdhi_read_block(state_slot.ptr().*.instance, sd.cardAddress(state_slot.ptr().*.kind, lba), b, count);
}

pub fn ra8_sdcard_write_blocks(lba: u32, buf: ?[*]const u8, count: u32) u16 {
    const b = buf orelse return common.nullPtr(tag, "buf");
    const err = checkRange(lba, count);
    if (err != ok) return err;
    return ra8_sdhi_write_block(state_slot.ptr().*.instance, sd.cardAddress(state_slot.ptr().*.kind, lba), b, count);
}

pub fn ra8_sdcard_get_capacity(out_blocks: ?*u32) u16 {
    const out = out_blocks orelse return common.nullPtr(tag, "out_blocks");
    if (!state_slot.ptr().*.initialized) return common.err_invalid_state;
    out.* = state_slot.ptr().*.capacity_blocks;
    return ok;
}

pub fn ra8_sdcard_get_type(out_type: ?*u8) u16 {
    const out = out_type orelse return common.nullPtr(tag, "out_type");
    if (!state_slot.ptr().*.initialized) return common.err_invalid_state;
    out.* = state_slot.ptr().*.kind;
    return ok;
}

/// State clears before the SDHI release; a release failure (MSTP timeout)
/// reports invalid_state, as the C did.
pub fn ra8_sdcard_deinit() u16 {
    if (!state_slot.ptr().*.initialized) return ok;
    const inst = state_slot.ptr().*.instance;
    state_slot.ptr().* = .{};
    if (ra8_sdhi_deinit(inst) != ok) return common.err_invalid_state;
    return ok;
}
