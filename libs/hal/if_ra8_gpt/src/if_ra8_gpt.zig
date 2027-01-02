//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig module facade for `if_ra8_gpt` (zero `export fn`, zero `extern fn`).

const fw_if_api = @import("fw_if_api");
const timer_ra8 = @import("timer_ra8");
const pwm_ra8 = @import("pwm_ra8");

pub const GptMode = timer_ra8.GptMode;

pub const abi = struct {
    pub fn fw_timer_ra8_iface() *const fw_if_api.timer.Iface {
        return timer_ra8.ifacePtr();
    }

    pub fn fw_timer_ra8_bind(tmr: ?*fw_if_api.timer.Timer) u16 {
        return timer_ra8.bind(tmr);
    }

    pub fn fw_timer_ra8_open_mode(ch: fw_if_api.timer.Ch, mode: timer_ra8.GptMode, period: u32) u16 {
        return timer_ra8.openMode(ch, mode, period);
    }

    pub fn fw_timer_ra8_open_capture(ch: fw_if_api.timer.Ch, period: u32, source_mask: u32) u16 {
        return timer_ra8.openCapture(ch, period, source_mask);
    }

    pub fn fw_timer_ra8_open_capture_b(ch: fw_if_api.timer.Ch, period: u32, source_mask: u32) u16 {
        return timer_ra8.openCaptureB(ch, period, source_mask);
    }

    pub fn fw_timer_ra8_capture_read_b(ch: fw_if_api.timer.Ch, out_counts: ?*u32) u16 {
        return timer_ra8.captureReadB(ch, out_counts);
    }

    pub fn fw_pwm_ra8_iface() *const fw_if_api.pwm.Iface {
        return pwm_ra8.ifacePtr();
    }

    pub fn fw_pwm_ra8_bind(pwm: ?*fw_if_api.pwm.Pwm) u16 {
        return pwm_ra8.bind(pwm);
    }
};
