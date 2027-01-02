//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Ultra-Low-Power Timer (ULPT).

const impl = @import("../internal/ulpt.zig");
const unit = @import("../ulpt.zig");

pub const Handler = impl.Handler;
pub const channel_count = impl.channel_count;
pub const mstpId = impl.mstpId;

pub const init = unit.ra8_ulpt_init;
pub const start = unit.ra8_ulpt_start;
pub const stop = unit.ra8_ulpt_stop;
pub const deinit = unit.ra8_ulpt_deinit;
pub const setPeriod = unit.ra8_ulpt_set_period;
pub const getStatus = unit.ra8_ulpt_get_status;
pub const attachHandler = unit.ra8_ulpt_attach_handler;
pub const dispatch = unit.ra8_ulpt_dispatch;
pub const enterStop = unit.ra8_ulpt_enter_stop;
pub const exitStop = unit.ra8_ulpt_exit_stop;
