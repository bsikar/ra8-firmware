//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Asynchronous General-Purpose Timer (AGT).

const impl = @import("../internal/agt.zig");
const unit = @import("../agt.zig");

pub const EventFn = impl.EventFn;
pub const PulseCfg = impl.PulseCfg;
pub const CascadeCfg = impl.CascadeCfg;
pub const IrqTable = impl.IrqTable;

pub const channel_count = impl.channel_count;
pub const pulse_mode_continuous: u8 = 0;
pub const pulse_mode_one_shot: u8 = 1;
pub const polarity_active_high = impl.polarity_active_high;
pub const polarity_active_low = impl.polarity_active_low;
pub const compare_none = impl.compare_none;
pub const compare_a = impl.compare_a;
pub const compare_b = impl.compare_b;
pub const cascade_clk_pclkb: u8 = 0;
pub const cascade_clk_pclkb_div8: u8 = 1;
pub const cascade_clk_pclkb_div2: u8 = 2;

pub const startFreeRun = unit.ra8_agt_start_free_run;
pub const stop = unit.ra8_agt_stop;
pub const deinit = unit.ra8_agt_deinit;
pub const setReload = unit.ra8_agt_set_reload;
pub const getStatus = unit.ra8_agt_get_status;
pub const attachHandler = unit.ra8_agt_attach_handler;
pub const dispatch = unit.ra8_agt_dispatch;
pub const enterStop = unit.ra8_agt_enter_stop;
pub const exitStop = unit.ra8_agt_exit_stop;
pub const startPulseOutput = unit.ra8_agt_start_pulse_output;
pub const startCascade = unit.ra8_agt_start_cascade;
