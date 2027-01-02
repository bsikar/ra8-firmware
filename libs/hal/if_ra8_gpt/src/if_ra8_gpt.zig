//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig facade for `if_ra8_gpt`.

const fw_if_api = @import("fw_if_api");
const timer_ra8 = @import("timer_ra8");
const pwm_ra8 = @import("pwm_ra8");

pub const GptMode = timer_ra8.GptMode;

pub const timer = struct {
    pub fn iface() *const fw_if_api.timer.Iface {
        return timer_ra8.ifacePtr();
    }

    pub fn bind(tmr: ?*fw_if_api.timer.Handle) u16 {
        return timer_ra8.bind(tmr);
    }

    pub fn openMode(ch: fw_if_api.timer.Ch, mode: timer_ra8.GptMode, period: u32) u16 {
        return timer_ra8.openMode(ch, mode, period);
    }

    pub fn openCapture(ch: fw_if_api.timer.Ch, period: u32, source_mask: u32) u16 {
        return timer_ra8.openCapture(ch, period, source_mask);
    }

    pub fn openCaptureB(ch: fw_if_api.timer.Ch, period: u32, source_mask: u32) u16 {
        return timer_ra8.openCaptureB(ch, period, source_mask);
    }

    pub fn captureReadB(ch: fw_if_api.timer.Ch, out_counts: ?*u32) u16 {
        return timer_ra8.captureReadB(ch, out_counts);
    }
};

pub const pwm = struct {
    pub fn iface() *const fw_if_api.pwm.Iface {
        return pwm_ra8.ifacePtr();
    }

    pub fn bind(out: ?*fw_if_api.pwm.Handle) u16 {
        return pwm_ra8.bind(out);
    }
};

pub const timer_unit = timer_ra8;
pub const pwm_unit = pwm_ra8;
