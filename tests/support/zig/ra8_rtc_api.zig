// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig C ABI bindings for `ra8_rtc` (`libra8_hal.a`).

pub fn forC(comptime C: type) type {
    return struct {
        pub const Ra8RtcDatetime = extern struct {
            year: u16 = 0,
            month: u8 = 0,
            day: u8 = 0,
            weekday: u8 = 0,
            hour: u8 = 0,
            minute: u8 = 0,
            second: u8 = 0,
        };

        pub const Ra8RtcClkSrc = u8;
        pub const k_ra8_rtc_clk_subclock: Ra8RtcClkSrc = 0;
        pub const k_ra8_rtc_clk_loco: Ra8RtcClkSrc = 1;

        pub const Ra8RtcIrqMask = u8;
        pub const k_ra8_rtc_irq_none: Ra8RtcIrqMask = 0x00;
        pub const k_ra8_rtc_irq_alarm: Ra8RtcIrqMask = 0x01;
        pub const k_ra8_rtc_irq_carry: Ra8RtcIrqMask = 0x02;
        pub const k_ra8_rtc_irq_periodic: Ra8RtcIrqMask = 0x04;

        pub const Ra8RtcEventFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;

        pub extern fn ra8_rtc_clock_init(src: Ra8RtcClkSrc) C.Ra8Err;
        pub extern fn ra8_rtc_init() C.Ra8Err;
        pub extern fn ra8_rtc_set(dt: ?*const Ra8RtcDatetime) C.Ra8Err;
        pub extern fn ra8_rtc_get(out: ?*Ra8RtcDatetime) C.Ra8Err;
        pub extern fn ra8_rtc_set_alarm(alarm: ?*const Ra8RtcDatetime) C.Ra8Err;
        pub extern fn ra8_rtc_deinit() C.Ra8Err;
        pub extern fn ra8_rtc_set_irq_enable(mask: u8) C.Ra8Err;
        pub extern fn ra8_rtc_get_status(out_mask: ?*u8) C.Ra8Err;
        pub extern fn ra8_rtc_clear_status(mask: u8) C.Ra8Err;
        pub extern fn ra8_rtc_attach_handler(fn_cb: Ra8RtcEventFn, ctx: ?*anyopaque) C.Ra8Err;
        pub extern fn ra8_rtc_dispatch() void;
        pub extern fn ra8_rtc_enter_stop() C.Ra8Err;
        pub extern fn ra8_rtc_exit_stop() C.Ra8Err;
    };
}
