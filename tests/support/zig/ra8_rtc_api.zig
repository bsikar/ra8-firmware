// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig C ABI bindings for `ra8_rtc` (`libra8_hal.a`).

pub fn forC(comptime C: type) type {
    return struct {
        pub const ra8_rtc_datetime_t = extern struct {
            year: u16 = 0,
            month: u8 = 0,
            day: u8 = 0,
            weekday: u8 = 0,
            hour: u8 = 0,
            minute: u8 = 0,
            second: u8 = 0,
        };

        pub const ra8_rtc_clk_src_t = u8;
        pub const k_ra8_rtc_clk_subclock: ra8_rtc_clk_src_t = 0;
        pub const k_ra8_rtc_clk_loco: ra8_rtc_clk_src_t = 1;

        pub const ra8_rtc_irq_mask_t = u8;
        pub const k_ra8_rtc_irq_none: ra8_rtc_irq_mask_t = 0x00;
        pub const k_ra8_rtc_irq_alarm: ra8_rtc_irq_mask_t = 0x01;
        pub const k_ra8_rtc_irq_carry: ra8_rtc_irq_mask_t = 0x02;
        pub const k_ra8_rtc_irq_periodic: ra8_rtc_irq_mask_t = 0x04;

        pub const ra8_rtc_event_fn_t = ?*const fn (?*anyopaque, u8) callconv(.c) void;

        pub extern fn ra8_rtc_clock_init(src: ra8_rtc_clk_src_t) C.ra8_err_t;
        pub extern fn ra8_rtc_init() C.ra8_err_t;
        pub extern fn ra8_rtc_set(dt: [*c]const ra8_rtc_datetime_t) C.ra8_err_t;
        pub extern fn ra8_rtc_get(out: [*c]ra8_rtc_datetime_t) C.ra8_err_t;
        pub extern fn ra8_rtc_set_alarm(alarm: [*c]const ra8_rtc_datetime_t) C.ra8_err_t;
        pub extern fn ra8_rtc_deinit() C.ra8_err_t;
        pub extern fn ra8_rtc_set_irq_enable(mask: u8) C.ra8_err_t;
        pub extern fn ra8_rtc_get_status(out_mask: [*c]u8) C.ra8_err_t;
        pub extern fn ra8_rtc_clear_status(mask: u8) C.ra8_err_t;
        pub extern fn ra8_rtc_attach_handler(fn_cb: ra8_rtc_event_fn_t, ctx: ?*anyopaque) C.ra8_err_t;
        pub extern fn ra8_rtc_dispatch() void;
        pub extern fn ra8_rtc_enter_stop() C.ra8_err_t;
        pub extern fn ra8_rtc_exit_stop() C.ra8_err_t;
    };
}
