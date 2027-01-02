//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Port Output Enable for GPT (POEG).

const impl = @import("../internal/poeg.zig");
const d_poeg = @import("../direct/poeg.zig");

pub const Cfg = impl.Cfg;
pub const ExtCfg = impl.ExtCfg;
pub const Handler = impl.Handler;

pub const group_count = impl.group_count;
pub const status_pidf = impl.status_pidf;
pub const status_iocf = impl.status_iocf;
pub const status_ovrf = impl.status_ovrf;
pub const status_ostpf = impl.status_ostpf;
pub const status_ssf = impl.status_ssf;
pub const status_st = impl.status_st;
pub const status_w0c = impl.status_w0c;
pub const status_all = impl.status_all;

pub const init = d_poeg.ra8_poeg_init;
pub const initExt = d_poeg.ra8_poeg_init_ext;
pub const setNoiseFilter = d_poeg.ra8_poeg_set_noise_filter;
pub const deinit = d_poeg.ra8_poeg_deinit;
pub const triggerStop = d_poeg.ra8_poeg_trigger_stop;
pub const getStatus = d_poeg.ra8_poeg_get_status;
pub const clearStatus = d_poeg.ra8_poeg_clear_status;
pub const attachHandler = d_poeg.ra8_poeg_attach_handler;
pub const enterStop = d_poeg.ra8_poeg_enter_stop;
pub const exitStop = d_poeg.ra8_poeg_exit_stop;
pub const dispatch = d_poeg.ra8_poeg_dispatch;
