//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_rtc_enter_stop/exit_stop and the RTC register wait
//! (RA8FW-853). Logic lives in internal/rtc_stop.zig.
//! waitBit serves rtc_calendar.zig and rtc_init.zig.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const s = @import("internal/rtc_stop.zig");

/// RTC peripheral base address; RCR2 at +0x24.
const rcr2_addr: usize = 0x40202000 + 0x24;

const Hw = struct {
    pub fn eval(_: Hw, reg: *volatile u8, iter: u32, cond: bool) bool {
        return common.waitEval(reg, iter, cond);
    }
};

fn rcr2() *volatile u8 {
    return @ptrFromInt(rcr2_addr);
}

pub fn ra8_rtc_enter_stop() u16 {
    s.enterStop(Hw{}, rcr2());
    return common.ok;
}

pub fn ra8_rtc_exit_stop() u16 {
    s.exitStop(Hw{}, rcr2());
    return common.ok;
}
