//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` PWM Delay Generation Circuit (PDG).

const impl = @import("../internal/pdg.zig");
const d_pdg = @import("../direct/pdg.zig");

pub const Config = impl.Config;
pub const StatusFull = impl.StatusFull;
pub const DelayEntry = impl.DelayEntry;
pub const EventFn = *const fn (ctx: ?*anyopaque) void;

pub const channel_count = impl.channel_count;
pub const slot_count = impl.slot_count;
pub const pin_a = impl.pin_a;
pub const pin_b = impl.pin_b;
pub const edge_rising = impl.edge_rising;
pub const edge_falling = impl.edge_falling;

pub const init = d_pdg.ra8_pdg_init;
pub const deinit = d_pdg.ra8_pdg_deinit;
pub const setDelay = d_pdg.ra8_pdg_set_delay;
pub const getDelay = d_pdg.ra8_pdg_get_delay;
pub const setDelayBatch = d_pdg.ra8_pdg_set_delay_batch;
pub const delayNsToCode = d_pdg.ra8_pdg_delay_ns_to_code;
pub const exitStop = d_pdg.ra8_pdg_exit_stop;
pub const enterStop = d_pdg.ra8_pdg_enter_stop;
pub const channelBypassSet = d_pdg.ra8_pdg_channel_bypass_set;
pub const pinDisable = d_pdg.ra8_pdg_pin_disable;
pub const getStatus = d_pdg.ra8_pdg_get_status;
pub const getStatusFull = d_pdg.ra8_pdg_get_status_full;
pub const clearStatus = d_pdg.ra8_pdg_clear_status;
pub const attachHandler = d_pdg.ra8_pdg_attach_handler;
pub const dispatch = d_pdg.ra8_pdg_dispatch;
pub const captureStart = d_pdg.ra8_pdg_capture_start;
pub const captureStop = d_pdg.ra8_pdg_capture_stop;
pub const pickFrange = d_pdg.ra8_pdg_pick_frange;
pub const setFrange = d_pdg.ra8_pdg_set_frange;
pub const bindGptChannel = d_pdg.ra8_pdg_bind_gpt_channel;
pub const unbindGptChannel = d_pdg.ra8_pdg_unbind_gpt_channel;
pub const checkConstraints = d_pdg.ra8_pdg_check_constraints;
pub const requiredWriteNs = d_pdg.ra8_pdg_required_write_ns;
