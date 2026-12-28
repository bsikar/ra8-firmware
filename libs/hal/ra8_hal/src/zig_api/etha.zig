//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` Ethernet Switch ETHA ports.

const hal_common = @import("../hal_common.zig");
const cbs = @import("../internal/etha_cbs.zig");
const cfg = @import("../internal/etha_cfg.zig");
const irq = @import("../internal/etha_irq.zig");
const life = @import("../internal/etha_life.zig");
const st = @import("../internal/etha_stats.zig");
const tas = @import("../internal/etha_tas.zig");

pub const tc_count = cfg.tc_count;

pub const Config = life.Config;
pub const Status = irq.Status;
pub const Stats = extern struct {
    switch_min_frame_err: u16 = 0,
    tag_filter_err: u16 = 0,
    frame_size_err: u16 = 0,
    queue_overflow_err: u16 = 0,
    queue_security_err: u16 = 0,
};
pub const RingCfg = extern struct { num_tx: u16, num_rx: u16, buffer_size: u16 };
pub const PortStats = st.Stats;
pub const PhyOpen = st.PhyOpen;
pub const VlanTag = cfg.VlanTag;
pub const CbsParam = cbs.Param;
pub const TasEntry = tas.Entry;
pub const TasQueue = tas.Queue;
pub const TasQueues = tas.Queues;
pub const EventFn = *const fn (ctx: ?*anyopaque, port: u8, s0: u32, s1: u32, s2: u32) callconv(.c) void;

pub inline fn ra8_etha_init(_p0: u8, _p1: ?*const Config) u16 {
    const target = @import("../etha_life.zig").ra8_etha_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_etha_deinit(_p0: u8) u16 {
    const target = @import("../etha_life.zig").ra8_etha_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_etha_get_status(_p0: u8, _p1: ?*Status) u16 {
    const target = @import("../etha_irq.zig").ra8_etha_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_etha_clear_status(_p0: u8, _p1: u8, _p2: u32) u16 {
    const target = @import("../etha_irq.zig").ra8_etha_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_etha_enable_irq(_p0: u8, _p1: u8, _p2: u32) u16 {
    const target = @import("../etha_irq.zig").ra8_etha_enable_irq;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_etha_disable_irq(_p0: u8, _p1: u8, _p2: u32) u16 {
    const target = @import("../etha_irq.zig").ra8_etha_disable_irq;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_etha_attach_handler(_p0: u8, _p1: ?EventFn, _p2: ?*anyopaque) u16 {
    const target = @import("../etha_irq.zig").ra8_etha_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_etha_dispatch(_p0: u8) void {
    const target = @import("../etha_irq.zig").ra8_etha_dispatch;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0));
}
pub inline fn ra8_etha_enter_stop(_p0: u8) u16 {
    const target = @import("../etha_life.zig").ra8_etha_enter_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_etha_exit_stop(_p0: u8) u16 {
    const target = @import("../etha_life.zig").ra8_etha_exit_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_etha_reset(_p0: u8) u16 {
    const target = @import("../etha_life.zig").ra8_etha_reset;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_etha_set_mode(_p0: u8, _p1: u8) u16 {
    const target = @import("../etha_life.zig").ra8_etha_set_mode;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
const cfg_unit = @import("../etha_cfg.zig");
pub const ra8_etha_set_queue_arb = cfg_unit.ra8_etha_set_queue_arb;
pub const ra8_etha_set_queue_depth = cfg_unit.ra8_etha_set_queue_depth;
pub const ra8_etha_get_queue_level = cfg_unit.ra8_etha_get_queue_level;
pub const ra8_etha_set_preemption = cfg_unit.ra8_etha_set_preemption;
pub const ra8_etha_set_max_frame_size = cfg_unit.ra8_etha_set_max_frame_size;
pub const ra8_etha_set_ipv_remap = cfg_unit.ra8_etha_set_ipv_remap;
pub const ra8_etha_set_vlan_mode = cfg_unit.ra8_etha_set_vlan_mode;
pub const ra8_etha_set_vlan_tag = cfg_unit.ra8_etha_set_vlan_tag;
pub const ra8_etha_set_rx_tag_filter = cfg_unit.ra8_etha_set_rx_tag_filter;
pub const ra8_etha_configure_cut_through = cfg_unit.ra8_etha_configure_cut_through;
pub inline fn ra8_etha_configure_cbs(port: u8, tc: u8, enable: u8, param: ?*const CbsParam) u16 {
    return @import("../direct.zig").ra8_etha_configure_cbs(port, tc, enable, param);
}
pub inline fn ra8_etha_get_cbs_state(port: u8, tc: u8, enabled: ?*u8, gate_open: ?*u8, oper_param: ?*CbsParam) u16 {
    return @import("../direct.zig").ra8_etha_get_cbs_state(port, tc, enabled, gate_open, oper_param);
}
pub inline fn ra8_etha_set_tas_schedule(port: u8, queues: ?*const TasQueues, initial_gate_states: u8, cycle_time_ns: u32, start_time: u64) u16 {
    return @import("../direct.zig").ra8_etha_set_tas_schedule(port, queues, initial_gate_states, cycle_time_ns, start_time);
}
pub inline fn ra8_etha_tas_ram_reset(port: u8) u16 {
    return @import("../direct.zig").ra8_etha_tas_ram_reset(port);
}
pub inline fn ra8_etha_read_tas_entry(port: u8, address: u8, out: ?*TasEntry) u16 {
    return @import("../direct.zig").ra8_etha_read_tas_entry(port, address, out);
}
pub inline fn ra8_etha_enable_tas(port: u8, enable: u8) u16 {
    return @import("../direct.zig").ra8_etha_enable_tas(port, enable);
}
pub inline fn ra8_etha_read_stats(port: u8, out: ?*Stats) u16 {
    return @import("../direct.zig").ra8_etha_read_stats(port, out);
}
pub inline fn ra8_etha_clear_stats(port: u8) u16 {
    return @import("../direct.zig").ra8_etha_clear_stats(port);
}
pub inline fn ra8_etha_descriptor_ring_init(_p0: u8, _p1: u16, _p2: u16, _p3: u16) u16 {
    const target = @import("../etha_stats.zig").ra8_etha_descriptor_ring_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_etha_descriptor_ring_init_cfg(_p0: u8, _p1: ?*const RingCfg) u16 {
    const target = @import("../etha_stats.zig").ra8_etha_descriptor_ring_init_cfg;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_etha_get_stats(_p0: u8, _p1: ?*PortStats) u16 {
    const target = @import("../etha_stats.zig").ra8_etha_get_stats;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_etha_account_traffic(_p0: u8, _p1: u32, _p2: u32, _p3: u32, _p4: u32, _p5: u32) u16 {
    const target = @import("../etha_stats.zig").ra8_etha_account_traffic;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
}
pub inline fn ra8_etha_open(_p0: u8, _p1: ?*const PhyOpen, _p2: ?*anyopaque) u16 {
    const target = @import("../etha_stats.zig").ra8_etha_open;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
