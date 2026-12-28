//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_rtc_set, ra8_rtc_get and ra8_rtc_set_alarm (RA8FW-854).
//! Logic lives in internal/rtc_calendar.zig. Waits go through
//! priv_ra8_rtc_internal_wait_bit (src/rtc_stop.zig).

const common = @import("hal_common.zig");
const c = @import("internal/rtc_calendar.zig");

const tag = "RTC";
/// `k_ra8_rtc_base_addr`; RCR2 +0x24.
const rtc_base: usize = 0x40202000;

const rtc_stop_mod = @import("internal/rtc_stop.zig");
fn rtc_internal_wait_bit(reg: *volatile u8, mask: u8, expect: u8) void {
    const WaitHw = struct {
        pub fn read(_: @This(), r: *volatile u8) u8 {
            return r.*;
        }
        pub fn eval(_: @This(), r: *volatile u8, iter: u32, cond: bool) bool {
            return common.waitEval(r, iter, cond);
        }
    };
    rtc_stop_mod.waitBit(WaitHw{}, reg, mask, expect);
}

const Hw = struct {
    pub fn wait(_: Hw, reg: *volatile u8, mask: u8, expect: u8) void {
        rtc_internal_wait_bit(reg, mask, expect);
    }
    pub const infoVal = common.Log(tag).infoVal;
};

fn cal() *volatile c.Cal {
    return @ptrFromInt(rtc_base);
}

export fn ra8_rtc_set(dt: ?*const c.Datetime) u16 {
    const d = dt orelse return common.nullPtr(tag, "dt must not be nullptr");
    return c.set(Hw{}, cal(), @ptrFromInt(rtc_base + 0x24), d);
}

export fn ra8_rtc_get(out: ?*c.Datetime) u16 {
    const o = out orelse return common.nullPtr(tag, "out must not be nullptr");
    c.get(cal(), o);
    return common.ok;
}

export fn ra8_rtc_set_alarm(alarm: ?*const c.Datetime) u16 {
    const a = alarm orelse return common.nullPtr(tag, "alarm must not be nullptr");
    return c.setAlarm(cal(), a);
}
