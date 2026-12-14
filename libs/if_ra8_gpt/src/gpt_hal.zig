//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed `ra8_hal.gpt` facade for `if_ra8_gpt`.

const hal = @import("ra8_hal");

pub const Mode = hal.gpt.Mode;
pub const Prescaler = hal.gpt.Prescaler;
pub const Pin = hal.gpt.Pin;
pub const Ccr = hal.gpt.Ccr;
pub const Polarity = hal.gpt.Polarity;
pub const StopLevel = hal.gpt.StopLevel;
pub const Disable = hal.gpt.Disable;
pub const Status = hal.gpt.Status;
pub const CapSrc = hal.gpt.CapSrc;
pub const Cfg = hal.gpt.Cfg;
pub const PinCfg = hal.gpt.PinCfg;
pub const sawCfg = hal.gpt.sawCfg;

pub const ra8_gpt_init = hal.abi.ra8_gpt_init;
pub const ra8_gpt_deinit = hal.abi.ra8_gpt_deinit;
pub const ra8_gpt_start = hal.abi.ra8_gpt_start;
pub const ra8_gpt_stop = hal.abi.ra8_gpt_stop;
pub const ra8_gpt_read = hal.abi.ra8_gpt_read;
pub const ra8_gpt_period_set = hal.abi.ra8_gpt_period_set;
pub const ra8_gpt_set_duty = hal.abi.ra8_gpt_set_duty;
pub const ra8_gpt_duty_cycle_set = hal.abi.ra8_gpt_duty_cycle_set;
pub const ra8_gpt_pwm_pin_configure = hal.abi.ra8_gpt_pwm_pin_configure;
pub const ra8_gpt_get_status = hal.abi.ra8_gpt_get_status;
pub const ra8_gpt_clear_status = hal.abi.ra8_gpt_clear_status;
pub const ra8_gpt_capture_configure = hal.abi.ra8_gpt_capture_configure;
pub const ra8_gpt_capture_read = hal.abi.ra8_gpt_capture_read;
