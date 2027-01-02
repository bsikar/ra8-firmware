//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` Realtime Clock (RTC).

const cal_impl = @import("../internal/rtc_calendar.zig");
const ev_impl = @import("../internal/rtc_events.zig");
const d_init = @import("../direct/rtc_init.zig");
const d_cal = @import("../direct/rtc_calendar.zig");
const ev_unit = @import("../rtc_events.zig");
const stop_unit = @import("../rtc_stop.zig");

pub const Datetime = cal_impl.Datetime;
pub const EventFn = ev_impl.EventFn;

pub const init = d_init.ra8_rtc_init;
pub const clockInit = d_init.ra8_rtc_clock_init;
pub const set = d_cal.ra8_rtc_set;
pub const get = d_cal.ra8_rtc_get;
pub const setAlarm = d_cal.ra8_rtc_set_alarm;
pub const deinit = ev_unit.ra8_rtc_deinit;
pub const setIrqEnable = ev_unit.ra8_rtc_set_irq_enable;
pub const getStatus = ev_unit.ra8_rtc_get_status;
pub const clearStatus = ev_unit.ra8_rtc_clear_status;
pub const attachHandler = ev_unit.ra8_rtc_attach_handler;
pub const dispatch = ev_unit.ra8_rtc_dispatch;
pub const enterStop = stop_unit.ra8_rtc_enter_stop;
pub const exitStop = stop_unit.ra8_rtc_exit_stop;
