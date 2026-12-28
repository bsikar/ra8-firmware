//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the ra8_eth_gptp_* driver (RA8FW-589). The configured flag
//! lives here; the sequences are in internal/eth_gptp.zig.

const common = @import("hal_common.zig");
const gptp = @import("internal/eth_gptp.zig");

const tag = "ETHGPT";

/// `ra8_eth_gptp_cfg_t`.
const Cfg = extern struct { clk_hz: u32 };

pub const state_slot = common.SharedVar(gptp.State, "__ra8_hal_eth_gptp_state", .{});

const Mmio = common.FixedMmio(gptp.base_addr);

const C = struct {
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub const logError = common.Log(tag).logError;
    pub const logInfo = common.Log(tag).logInfo;
    pub fn fail(_: C, msg: [:0]const u8, err: u16) void {
        common.logError(tag, msg);
        common.logErrorVal(tag, "Error", err);
    }
};

pub fn ra8_eth_gptp_tiv_from_hz(clk_hz: u32, out: ?*u32) u16 {
    const o = out orelse return common.nullPtr(tag, "out_tiv must not be nullptr");
    o.* = gptp.tivFromHz(clk_hz) catch |e| return gptp.tivCode(e);
    return common.ok;
}

pub fn ra8_eth_gptp_init(cfg: ?*const Cfg) u16 {
    const c = cfg orelse return common.nullPtr(tag, "cfg must not be nullptr");
    return state_slot.ptr().*.init(Mmio{}, C{}, c.clk_hz);
}

pub fn ra8_eth_gptp_deinit() u16 {
    return state_slot.ptr().*.deinit(Mmio{}, C{});
}

pub fn ra8_eth_gptp_ip_version(out: ?*u32) u16 {
    const o = out orelse return common.nullPtr(tag, "out_version must not be nullptr");
    return state_slot.ptr().*.ipVersion(Mmio{}, C{}, o);
}

pub fn ra8_eth_gptp_timer_enable(timer: u8) u16 {
    return state_slot.ptr().*.enable(Mmio{}, C{}, timer);
}

pub fn ra8_eth_gptp_timer_disable(timer: u8) u16 {
    return state_slot.ptr().*.disable(Mmio{}, C{}, timer);
}

pub fn ra8_eth_gptp_timer_is_enabled(timer: u8, out: ?*bool) u16 {
    const o = out orelse return common.nullPtr(tag, "out_enabled must not be nullptr");
    return state_slot.ptr().*.isEnabled(Mmio{}, C{}, timer, o);
}

pub fn ra8_eth_gptp_set_increment(timer: u8, tiv: u32) u16 {
    return state_slot.ptr().*.setIncrement(Mmio{}, C{}, timer, tiv);
}

pub fn ra8_eth_gptp_get_increment(timer: u8, out: ?*u32) u16 {
    const o = out orelse return common.nullPtr(tag, "out_tiv must not be nullptr");
    return state_slot.ptr().*.getIncrement(Mmio{}, C{}, timer, o);
}

pub fn ra8_eth_gptp_set_offset(timer: u8, sec: u64, nsec: u32) u16 {
    return state_slot.ptr().*.setOffset(Mmio{}, C{}, timer, sec, nsec);
}

pub fn ra8_eth_gptp_get_time(timer: u8, out_sec: ?*u64, out_nsec: ?*u32) u16 {
    const s = out_sec orelse return common.nullPtr(tag, "out_sec must not be nullptr");
    const n = out_nsec orelse return common.nullPtr(tag, "out_nsec must not be nullptr");
    var t: gptp.Time = undefined;
    const r = state_slot.ptr().*.time(Mmio{}, C{}, timer, &t);
    if (r == common.ok) {
        s.* = t.sec;
        n.* = t.nsec;
    }
    return r;
}

pub fn ra8_eth_gptp_get_avtp_ns(timer: u8, out: ?*u64) u16 {
    const o = out orelse return common.nullPtr(tag, "out_ns must not be nullptr");
    return state_slot.ptr().*.avtpNs(Mmio{}, C{}, timer, o);
}

pub fn ra8_eth_gptp_enter_stop() u16 {
    return state_slot.ptr().*.enterStop(Mmio{}, C{});
}

pub fn ra8_eth_gptp_exit_stop() u16 {
    return state_slot.ptr().*.exitStop(C{});
}
