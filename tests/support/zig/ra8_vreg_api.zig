// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig C ABI bindings for `ra8_vreg` (`libra8_hal.a`).

pub fn forC(comptime C: type) type {
    return struct {
        pub const ra8_vreg_mode_t = u8;
        pub const k_ra8_vreg_mode_ldo: ra8_vreg_mode_t = 0;
        pub const k_ra8_vreg_mode_dcdc: ra8_vreg_mode_t = 1;

        pub const ra8_vreg_lv_profile_t = u8;
        pub const k_ra8_vreg_lv_off: ra8_vreg_lv_profile_t = 0;
        pub const k_ra8_vreg_lv_p0: ra8_vreg_lv_profile_t = 1;
        pub const k_ra8_vreg_lv_p1: ra8_vreg_lv_profile_t = 2;

        pub const ra8_vreg_standby_t = u8;
        pub const k_ra8_vreg_standby_software: ra8_vreg_standby_t = 0;
        pub const k_ra8_vreg_standby_deep_software1: ra8_vreg_standby_t = 1;
        pub const k_ra8_vreg_standby_deep_software2: ra8_vreg_standby_t = 2;
        pub const k_ra8_vreg_standby_deep_software3: ra8_vreg_standby_t = 3;
        pub const k_ra8_vreg_standby_battery_backup: ra8_vreg_standby_t = 4;

        pub const ra8_vreg_ocp_t = u8;
        pub const k_ra8_vreg_ocp_off: ra8_vreg_ocp_t = 0;
        pub const k_ra8_vreg_ocp_normal: ra8_vreg_ocp_t = 1;
        pub const k_ra8_vreg_ocp_low: ra8_vreg_ocp_t = 2;
        pub const k_ra8_vreg_ocp_high: ra8_vreg_ocp_t = 3;

        pub const ra8_vreg_cfg_t = extern struct {
            mode: ra8_vreg_mode_t = 0,
            vccsel: C.ra8_vreg_vccsel_t = 0,
            ocp: ra8_vreg_ocp_t = 0,
            fast_startup: bool = false,
            ldo_boost: bool = false,
            lv_profile: ra8_vreg_lv_profile_t = 0,
        };

        pub const ra8_vreg_status_t = extern struct {
            dcdcctl: u8 = 0,
            vccsel: u8 = 0,
            lvocr: u8 = 0,
            mode: ra8_vreg_mode_t = 0,
            vccsel_dec: C.ra8_vreg_vccsel_t = 0,
            lv_profile: ra8_vreg_lv_profile_t = 0,
            ocp: ra8_vreg_ocp_t = 0,
            dcdc_ready: bool = false,
            fast_startup: bool = false,
            ldo_boost: bool = false,
            io_buf_on: bool = false,
        };

        pub const ra8_vreg_event_fn_t = ?*const fn (?*anyopaque, u8) callconv(.c) void;

        pub extern fn ra8_vreg_init(cfg: [*c]const ra8_vreg_cfg_t) C.ra8_err_t;
        pub extern fn ra8_vreg_deinit() C.ra8_err_t;
        pub extern fn ra8_vreg_set_mode(mode: ra8_vreg_mode_t) C.ra8_err_t;
        pub extern fn ra8_vreg_set_vccsel(sel: C.ra8_vreg_vccsel_t) C.ra8_err_t;
        pub extern fn ra8_vreg_set_ocp(level: ra8_vreg_ocp_t) C.ra8_err_t;
        pub extern fn ra8_vreg_set_fast_startup(enable: bool) C.ra8_err_t;
        pub extern fn ra8_vreg_set_ldo_boost(enable: bool) C.ra8_err_t;
        pub extern fn ra8_vreg_set_lv_profile(profile: ra8_vreg_lv_profile_t) C.ra8_err_t;
        pub extern fn ra8_vreg_get_status(out: [*c]ra8_vreg_status_t) C.ra8_err_t;
        pub extern fn ra8_vreg_clear_status(mask: u8) C.ra8_err_t;
        pub extern fn ra8_vreg_reset() C.ra8_err_t;
        pub extern fn ra8_vreg_enter_standby(variant: ra8_vreg_standby_t) C.ra8_err_t;
        pub extern fn ra8_vreg_enter_stop() C.ra8_err_t;
        pub extern fn ra8_vreg_exit_standby() C.ra8_err_t;
        pub extern fn ra8_vreg_exit_stop() C.ra8_err_t;
        pub extern fn ra8_vreg_attach_handler(fn_cb: ra8_vreg_event_fn_t, ctx: ?*anyopaque) C.ra8_err_t;
        pub extern fn ra8_vreg_dispatch() void;
    };
}
