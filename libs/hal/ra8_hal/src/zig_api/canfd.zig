//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` CAN-FD controller.

const afl_impl = @import("../internal/canfd_afl.zig");
const ctrl_impl = @import("../internal/canfd_ctrl.zig");
const ev_impl = @import("../internal/canfd_events.zig");
const frame_impl = @import("../internal/canfd_frame.zig");
const tdc_impl = @import("../internal/canfd_tdc.zig");
const timing_impl = @import("../internal/canfd_timing.zig");

const init_unit = @import("../canfd_init.zig");
const filter_unit = @import("../canfd_filter.zig");
const d_canfd = @import("../direct/canfd.zig");
const d_afl = @import("../direct/canfd_afl.zig");
const d_ctrl = @import("../direct/canfd_ctrl.zig");
const d_ev = @import("../direct/canfd_events.zig");
const d_frame = @import("../direct/canfd_frame.zig");
const d_timing = @import("../direct/canfd_timing.zig");

pub const AflRule = afl_impl.Rule;
pub const Mode = ctrl_impl.Mode;
pub const EventFn = ev_impl.EventFn;
pub const Frame = frame_impl.Frame;
pub const Counters = frame_impl.Counters;
pub const TdcCfg = tdc_impl.Cfg;
pub const Timing = timing_impl.Timing;

pub const init = init_unit.ra8_canfd_init;
pub const deinit = init_unit.ra8_canfd_deinit;
pub const filterSet = filter_unit.ra8_canfd_filter_set;
pub const setTdc = d_canfd.ra8_canfd_set_tdc;
pub const setAcceptFilter = d_afl.ra8_canfd_set_accept_filter;
pub const setTestMode = d_ctrl.ra8_canfd_set_test_mode;
pub const setIsoMode = d_ctrl.ra8_canfd_set_iso_mode;
pub const enterStop = d_ctrl.ra8_canfd_enter_stop;
pub const exitStop = d_ctrl.ra8_canfd_exit_stop;
pub const getStatus = d_ev.ra8_canfd_get_status;
pub const clearStatus = d_ev.ra8_canfd_clear_status;
pub const attachHandler = d_ev.ra8_canfd_attach_handler;
pub const dispatch = d_ev.ra8_canfd_dispatch;
pub const transmit = d_frame.ra8_canfd_transmit;
pub const receive = d_frame.ra8_canfd_receive;
pub const getErrorState = d_frame.ra8_canfd_get_error_state;
pub const setBitrate = d_timing.ra8_canfd_set_bitrate;
pub const setBrs = d_timing.ra8_canfd_set_brs;
