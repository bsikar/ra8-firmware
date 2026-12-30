//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_lvd_api (RA8FW-797). The logic is in
//! internal/lvd.zig. This file exports g_lvd_map and the lvd internal *
//! helpers that lvd_runtime.zig and lvd_events.zig link against.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const prcr = @import("internal/prcr.zig");
const lvd = @import("internal/lvd.zig");
const lvd_events = @import("internal/lvd_events.zig");

const tag = "LVD";
const ok = lvd.codes.ok;

/// Bounded nop count guaranteeing >= 50 us at max 1 GHz CPUCLK0 (>= 2.5x the
/// 20 us max td(E-A) comparator stabilization time in HUM Table 69.118 p 4248).
const stabilize_nops: u32 = 50_000;

const Hw = struct {
    pub const read8 = common.AbsMmio.read8;
    pub const write8 = common.AbsMmio.write8;
    /// HUM Ch 8.2.4 "PVDmCR0" p 305 & Table 69.118 p 4248: wait td(E-A) after
    /// enabling PVDE before asserting CMPE, without depending on unmasked IRQs.
    pub fn waitStabilize(_: Hw) void {
        if (comptime builtin.cpu.arch != .thumb) return;
        asm volatile ("dsb 0xF" ::: .{ .memory = true });
        var i: u32 = 0;
        while (i < stabilize_nops) : (i += 1) {
            asm volatile ("nop");
        }
        asm volatile ("dsb 0xF" ::: .{ .memory = true });
    }
};

const hw = Hw{};

pub const ra8_lvd_map: [4]lvd_events.Map = lvd.map;

/// RA8_RETURN_ON_ERROR: the message, then the code.
fn failed(rc: u16, msg: [:0]const u8) bool {
    if (rc == ok) return false;
    common.logError(tag, msg);
    common.logErrorVal(tag, "Error", rc);
    return true;
}

fn mapOf(channel: u8, msg: [:0]const u8) ?lvd_events.Map {
    const idx = lvd.channelIdx(channel) orelse {
        _ = failed(lvd.codes.invalid_arg, msg);
        return null;
    };
    return lvd.map[idx];
}

pub fn ra8_lvd_channel_init(channel: u8, cfg: ?*const lvd.Cfg) u16 {
    const c = cfg orelse {
        common.logError(tag, "cfg must not be nullptr");
        return lvd.codes.null_ptr;
    };
    const m = mapOf(channel, "lvd_init: bad channel") orelse return lvd.codes.invalid_arg;
    const rc = lvd.validate(m, c.*);
    if (failed(rc, "lvd_init: bad cfg")) return rc;
    {
        const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
        defer window.close();
        lvd.programCmpcr(hw, m, c.*);
        lvd.programCr0Chain(hw, m, c.*);
    }
    common.logInfoVal(tag, "lvd_init ch", channel);
    return ok;
}

pub fn ra8_lvd_channel_deinit(channel: u8) u16 {
    const m = mapOf(channel, "lvd_deinit: bad channel") orelse return lvd.codes.invalid_arg;
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
    defer window.close();
    lvd.deinit(hw, m);
    return ok;
}

pub fn ra8_lvd_set_threshold(channel: u8, threshold: u8) u16 {
    const m = mapOf(channel, "lvd_set_threshold: bad channel") orelse return lvd.codes.invalid_arg;
    if (!lvd.thresholdOk(threshold)) {
        _ = failed(lvd.codes.invalid_arg, "lvd_set_threshold: bad threshold");
        return lvd.codes.invalid_arg;
    }
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
    defer window.close();
    lvd.setThreshold(hw, m, threshold);
    return ok;
}

pub fn ra8_lvd_set_irq_edge(channel: u8, edge: u8) u16 {
    const m = mapOf(channel, "lvd_set_irq_edge: bad channel") orelse return lvd.codes.invalid_arg;
    if (!lvd.edgeOk(edge)) {
        _ = failed(lvd.codes.invalid_arg, "lvd_set_irq_edge: bad edge");
        return lvd.codes.invalid_arg;
    }
    if (!m.has_irq) return lvd.codes.not_supported;
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
    defer window.close();
    lvd.setEdge(hw, m, edge);
    return ok;
}

pub fn ra8_lvd_set_irq_kind(channel: u8, kind: u8) u16 {
    const m = mapOf(channel, "lvd_set_irq_kind: bad channel") orelse return lvd.codes.invalid_arg;
    if (!m.has_irq) return lvd.codes.not_supported;
    const window = prcr.open(@ptrFromInt(prcr.addr), prcr.unlock_pvd);
    defer window.close();
    lvd.setKind(hw, m, kind);
    return ok;
}
