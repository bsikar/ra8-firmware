//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` Ethernet Switch ETHA ports.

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

pub extern fn ra8_etha_init(port: u8, config: ?*const Config) callconv(.c) u16;
pub extern fn ra8_etha_deinit(port: u8) callconv(.c) u16;
pub extern fn ra8_etha_get_status(port: u8, out: ?*Status) callconv(.c) u16;
pub extern fn ra8_etha_clear_status(port: u8, block: u8, mask: u32) callconv(.c) u16;
pub extern fn ra8_etha_enable_irq(port: u8, block: u8, mask: u32) callconv(.c) u16;
pub extern fn ra8_etha_disable_irq(port: u8, block: u8, mask: u32) callconv(.c) u16;
pub extern fn ra8_etha_attach_handler(port: u8, cb: ?EventFn, ctx: ?*anyopaque) callconv(.c) u16;
pub extern fn ra8_etha_dispatch(port: u8) callconv(.c) void;
pub extern fn ra8_etha_enter_stop(port: u8) callconv(.c) u16;
pub extern fn ra8_etha_exit_stop(port: u8) callconv(.c) u16;
pub extern fn ra8_etha_reset(port: u8) callconv(.c) u16;
pub extern fn ra8_etha_set_mode(port: u8, mode: u8) callconv(.c) u16;
const cfg_unit = @import("../etha_cfg.zig");
pub fn ra8_etha_set_queue_arb(port: u8, tc: u8, arb: u8) callconv(.c) u16 {
    return cfg_unit.ra8_etha_set_queue_arb(port, tc, arb);
}
pub fn ra8_etha_set_queue_depth(port: u8, tc: u8, depth: u16) callconv(.c) u16 {
    return cfg_unit.ra8_etha_set_queue_depth(port, tc, depth);
}
pub fn ra8_etha_get_queue_level(port: u8, tc: u8, cur_level: ?*u16, peak: ?*u16) callconv(.c) u16 {
    return cfg_unit.ra8_etha_get_queue_level(port, tc, cur_level, peak);
}
pub fn ra8_etha_set_preemption(port: u8, preempt: u8, cut_thru: u8, afs: u8) callconv(.c) u16 {
    return cfg_unit.ra8_etha_set_preemption(port, preempt, cut_thru, afs);
}
pub fn ra8_etha_set_max_frame_size(port: u8, tc: u8, max_bytes: u16) callconv(.c) u16 {
    return cfg_unit.ra8_etha_set_max_frame_size(port, tc, max_bytes);
}
pub fn ra8_etha_set_ipv_remap(port: u8, map: ?*const [tc_count]u8) callconv(.c) u16 {
    return cfg_unit.ra8_etha_set_ipv_remap(port, map);
}
pub fn ra8_etha_set_vlan_mode(port: u8, vim: u8, vem: u8) callconv(.c) u16 {
    return cfg_unit.ra8_etha_set_vlan_mode(port, vim, vem);
}
pub fn ra8_etha_set_vlan_tag(port: u8, c_tag: ?*const VlanTag, s_tag: ?*const VlanTag) callconv(.c) u16 {
    return cfg_unit.ra8_etha_set_vlan_tag(port, c_tag, s_tag);
}
pub fn ra8_etha_set_rx_tag_filter(port: u8, mask: u32) callconv(.c) u16 {
    return cfg_unit.ra8_etha_set_rx_tag_filter(port, mask);
}
pub fn ra8_etha_configure_cut_through(port: u8, qd: u16, dqd: u8) callconv(.c) u16 {
    return cfg_unit.ra8_etha_configure_cut_through(port, qd, dqd);
}
pub extern fn ra8_etha_configure_cbs(port: u8, tc: u8, enable: u8, param: ?*const CbsParam) callconv(.c) u16;
pub extern fn ra8_etha_get_cbs_state(port: u8, tc: u8, enabled: ?*u8, gate_open: ?*u8, oper_param: ?*CbsParam) callconv(.c) u16;
pub extern fn ra8_etha_set_tas_schedule(port: u8, queues: ?*const TasQueues, initial_gate_states: u8, cycle_time_ns: u32, start_time: u64) callconv(.c) u16;
pub extern fn ra8_etha_tas_ram_reset(port: u8) callconv(.c) u16;
pub extern fn ra8_etha_read_tas_entry(port: u8, address: u8, out: ?*TasEntry) callconv(.c) u16;
pub extern fn ra8_etha_enable_tas(port: u8, enable: u8) callconv(.c) u16;
pub extern fn ra8_etha_read_stats(port: u8, out: ?*Stats) callconv(.c) u16;
pub extern fn ra8_etha_clear_stats(port: u8) callconv(.c) u16;
pub extern fn ra8_etha_descriptor_ring_init(port: u8, num_tx: u16, num_rx: u16, buffer_size: u16) callconv(.c) u16;
pub extern fn ra8_etha_descriptor_ring_init_cfg(port: u8, cfg_in: ?*const RingCfg) callconv(.c) u16;
pub extern fn ra8_etha_get_stats(port: u8, out: ?*PortStats) callconv(.c) u16;
pub extern fn ra8_etha_account_traffic(port: u8, tx_ok: u32, tx_err: u32, rx_ok: u32, rx_err: u32, rx_drop: u32) callconv(.c) u16;
pub extern fn ra8_etha_open(port: u8, phy: ?*const PhyOpen, out_link: ?*anyopaque) callconv(.c) u16;
