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
pub const Stats = cbs.Counters;
pub const RingCfg = @import("../etha_stats.zig").RingCfg;
pub const PortStats = st.Stats;
pub const PhyOpen = st.PhyOpen;
pub const VlanTag = cfg.VlanTag;
pub const CbsParam = cbs.Param;
pub const TasEntry = tas.Entry;
pub const TasQueue = tas.Queue;
pub const TasQueues = tas.Queues;
pub const EventFn = *const fn (ctx: ?*anyopaque, port: u8, s0: u32, s1: u32, s2: u32) void;

pub const ra8_etha_init = @import("../etha_life.zig").ra8_etha_init;
pub const ra8_etha_deinit = @import("../etha_life.zig").ra8_etha_deinit;
pub const ra8_etha_get_status = @import("../etha_irq.zig").ra8_etha_get_status;
pub const ra8_etha_clear_status = @import("../etha_irq.zig").ra8_etha_clear_status;
pub const ra8_etha_enable_irq = @import("../etha_irq.zig").ra8_etha_enable_irq;
pub const ra8_etha_disable_irq = @import("../etha_irq.zig").ra8_etha_disable_irq;
pub const ra8_etha_attach_handler = @import("../etha_irq.zig").ra8_etha_attach_handler;
pub const ra8_etha_dispatch = @import("../etha_irq.zig").ra8_etha_dispatch;
pub const ra8_etha_enter_stop = @import("../etha_life.zig").ra8_etha_enter_stop;
pub const ra8_etha_exit_stop = @import("../etha_life.zig").ra8_etha_exit_stop;
pub const ra8_etha_reset = @import("../etha_life.zig").ra8_etha_reset;
pub const ra8_etha_set_mode = @import("../etha_life.zig").ra8_etha_set_mode;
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
pub const ra8_etha_configure_cbs = @import("../direct/etha_cbs.zig").ra8_etha_configure_cbs;
pub const ra8_etha_get_cbs_state = @import("../direct/etha_cbs.zig").ra8_etha_get_cbs_state;
pub const ra8_etha_set_tas_schedule = @import("../direct/etha_tas.zig").ra8_etha_set_tas_schedule;
pub const ra8_etha_tas_ram_reset = @import("../direct/etha_tas.zig").ra8_etha_tas_ram_reset;
pub const ra8_etha_read_tas_entry = @import("../direct/etha_tas.zig").ra8_etha_read_tas_entry;
pub const ra8_etha_enable_tas = @import("../direct/etha_tas.zig").ra8_etha_enable_tas;
pub const ra8_etha_read_stats = @import("../direct/etha_cbs.zig").ra8_etha_read_stats;
pub const ra8_etha_clear_stats = @import("../direct/etha_cbs.zig").ra8_etha_clear_stats;
pub const ra8_etha_descriptor_ring_init = @import("../etha_stats.zig").ra8_etha_descriptor_ring_init;
pub const ra8_etha_descriptor_ring_init_cfg = @import("../etha_stats.zig").ra8_etha_descriptor_ring_init_cfg;
pub const ra8_etha_get_stats = @import("../etha_stats.zig").ra8_etha_get_stats;
pub const ra8_etha_account_traffic = @import("../etha_stats.zig").ra8_etha_account_traffic;
pub const ra8_etha_open = @import("../etha_stats.zig").ra8_etha_open;
