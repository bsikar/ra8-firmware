//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_rtc_enter_stop/exit_stop and the RTC register wait
//! (RA8FW-853). Logic lives in internal/rtc_stop.zig.
//! priv_ra8_rtc_internal_wait_bit serves rtc_calendar.zig and rtc_init.zig.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const s = @import("internal/rtc_stop.zig");

/// `k_ra8_rtc_base_addr` (ra8_rtc_regs.h); RCR2 +0x24.
const rcr2_addr: usize = 0x40202000 + 0x24;

const Hw = struct {
    pub fn eval(_: Hw, reg: *volatile u8, iter: u32, cond: bool) bool {
        return common.waitEval(reg, iter, cond);
    }
};

fn rcr2() *volatile u8 {
    return @ptrFromInt(rcr2_addr);
}

export fn ra8_rtc_enter_stop() u16 {
    s.enterStop(Hw{}, rcr2());
    return common.k_ra8_ok;
}

export fn ra8_rtc_exit_stop() u16 {
    s.exitStop(Hw{}, rcr2());
    return common.k_ra8_ok;
}
