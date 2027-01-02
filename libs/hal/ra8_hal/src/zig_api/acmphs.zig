//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` High-Speed Analog Comparator (ACMPHS).

const impl = @import("../internal/acmphs.zig");
const unit = @import("../acmphs.zig");

pub const Cfg = impl.Cfg;
pub const EventFn = *const fn (ctx: ?*anyopaque, channel: u8) void;

pub const channel_count = impl.channel_count;
pub const level_low = impl.level_low;
pub const level_high = impl.level_high;
pub const channelOk = impl.channelOk;
pub const mstpId = impl.mstpId;
pub const packCtl = impl.packCtl;
pub const levelOf = impl.levelOf;

pub const init = unit.ra8_acmphs_init;
pub const channelEnable = unit.ra8_acmphs_channel_enable;
pub const readOutput = unit.ra8_acmphs_read_output;
pub const channelInit = unit.ra8_acmphs_channel_init;
pub const channelDeinit = unit.ra8_acmphs_channel_deinit;
pub const setInputs = unit.ra8_acmphs_set_inputs;
pub const getStatus = unit.ra8_acmphs_get_status;
pub const clearStatus = unit.ra8_acmphs_clear_status;
pub const attachHandler = unit.ra8_acmphs_attach_handler;
pub const enterStop = unit.ra8_acmphs_enter_stop;
pub const exitStop = unit.ra8_acmphs_exit_stop;
pub const dispatch = unit.ra8_acmphs_dispatch;
