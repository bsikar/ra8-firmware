//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Ethernet core, COMA, gPTP, MFWD, and link.

const eth_impl = @import("../internal/eth.zig");
const eth_unit = @import("../eth.zig");
const core_unit = @import("../eth_core.zig");
const link_unit = @import("../eth_link.zig");
const eth_api = @import("eth.zig");

pub const Cfg = eth_impl.Cfg;
pub const Link = eth_impl.Link;
pub const Stats = eth_impl.Stats;
pub const EventFn = *const fn (ctx: ?*anyopaque, event: u32) void;

pub const coma = eth_api.coma;
pub const gptp = eth_api.gptp;
pub const mfwd = eth_api.mfwd;

pub const rgmiiSelect = eth_unit.ra8_eth_rgmii_select;
pub const init = core_unit.ra8_eth_init;
pub const deinit = core_unit.ra8_eth_deinit;
pub const getStatus = core_unit.ra8_eth_get_status;
pub const clearStatus = core_unit.ra8_eth_clear_status;
pub const attachHandler = core_unit.ra8_eth_attach_handler;
pub const dispatch = core_unit.ra8_eth_dispatch;
pub const enterStop = core_unit.ra8_eth_enter_stop;
pub const open = core_unit.ra8_eth_open;
pub const close = core_unit.ra8_eth_close;
pub const write = core_unit.ra8_eth_write;
pub const read = core_unit.ra8_eth_read;
pub const getStats = core_unit.ra8_eth_get_stats;
pub const linkStatus = link_unit.ra8_eth_link_status;
pub const exitStop = @import("../direct/exit_stop.zig").ra8_eth_exit_stop;
pub const testInjectRx = core_unit.testInjectRx;
