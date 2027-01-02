//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed aliases of the `fw_if_timer` and `fw_if_pwm` vocabulary the board
//! GPT profile implements.

const fw_if_api = @import("fw_if_api");

pub const ErrCode = u16;
pub const TimerCh = fw_if_api.timer.Ch;
pub const TimerCaps = fw_if_api.timer.Caps;
pub const TimerIface = fw_if_api.timer.Iface;
pub const FwTimer = fw_if_api.timer.Timer;
pub const PwmCh = fw_if_api.pwm.Ch;
pub const PwmCaps = fw_if_api.pwm.Caps;
pub const PwmIface = fw_if_api.pwm.Iface;
pub const FwPwm = fw_if_api.pwm.Pwm;
