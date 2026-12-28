// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig C ABI bindings for `ra8_vreg` (`libra8_hal.a`).

pub fn forC(comptime C: type) type {
    return struct {
        pub const Ra8VregMode = u8;
        pub const k_ra8_vreg_mode_ldo: Ra8VregMode = 0;
        pub const k_ra8_vreg_mode_dcdc: Ra8VregMode = 1;

        pub const Ra8VregLvProfile = u8;
        pub const k_ra8_vreg_lv_off: Ra8VregLvProfile = 0;
        pub const k_ra8_vreg_lv_p0: Ra8VregLvProfile = 1;
        pub const k_ra8_vreg_lv_p1: Ra8VregLvProfile = 2;

        pub const Ra8VregStandby = u8;
        pub const k_ra8_vreg_standby_software: Ra8VregStandby = 0;
        pub const k_ra8_vreg_standby_deep_software1: Ra8VregStandby = 1;
        pub const k_ra8_vreg_standby_deep_software2: Ra8VregStandby = 2;
        pub const k_ra8_vreg_standby_deep_software3: Ra8VregStandby = 3;
        pub const k_ra8_vreg_standby_battery_backup: Ra8VregStandby = 4;

        pub const Ra8VregOcp = u8;
        pub const k_ra8_vreg_ocp_off: Ra8VregOcp = 0;
        pub const k_ra8_vreg_ocp_normal: Ra8VregOcp = 1;
        pub const k_ra8_vreg_ocp_low: Ra8VregOcp = 2;
        pub const k_ra8_vreg_ocp_high: Ra8VregOcp = 3;

        pub const Ra8VregCfg = extern struct {
            mode: Ra8VregMode = 0,
            vccsel: C.Ra8VregVccsel = 0,
            ocp: Ra8VregOcp = 0,
            fast_startup: bool = false,
            ldo_boost: bool = false,
            lv_profile: Ra8VregLvProfile = 0,
        };

        pub const Ra8VregStatus = extern struct {
            dcdcctl: u8 = 0,
            vccsel: u8 = 0,
            lvocr: u8 = 0,
            mode: Ra8VregMode = 0,
            vccsel_dec: C.Ra8VregVccsel = 0,
            lv_profile: Ra8VregLvProfile = 0,
            ocp: Ra8VregOcp = 0,
            dcdc_ready: bool = false,
            fast_startup: bool = false,
            ldo_boost: bool = false,
            io_buf_on: bool = false,
        };

        pub const Ra8VregEventFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;

        pub extern fn ra8_vreg_init(cfg: ?*const Ra8VregCfg) C.Ra8Err;
        pub extern fn ra8_vreg_deinit() C.Ra8Err;
        pub extern fn ra8_vreg_set_mode(mode: Ra8VregMode) C.Ra8Err;
        pub extern fn ra8_vreg_set_vccsel(sel: C.Ra8VregVccsel) C.Ra8Err;
        pub extern fn ra8_vreg_set_ocp(level: Ra8VregOcp) C.Ra8Err;
        pub extern fn ra8_vreg_set_fast_startup(enable: bool) C.Ra8Err;
        pub extern fn ra8_vreg_set_ldo_boost(enable: bool) C.Ra8Err;
        pub extern fn ra8_vreg_set_lv_profile(profile: Ra8VregLvProfile) C.Ra8Err;
        pub extern fn ra8_vreg_get_status(out: ?*Ra8VregStatus) C.Ra8Err;
        pub extern fn ra8_vreg_clear_status(mask: u8) C.Ra8Err;
        pub extern fn ra8_vreg_reset() C.Ra8Err;
        pub extern fn ra8_vreg_enter_standby(variant: Ra8VregStandby) C.Ra8Err;
        pub extern fn ra8_vreg_enter_stop() C.Ra8Err;
        pub extern fn ra8_vreg_exit_standby() C.Ra8Err;
        pub extern fn ra8_vreg_exit_stop() C.Ra8Err;
        pub extern fn ra8_vreg_attach_handler(fn_cb: Ra8VregEventFn, ctx: ?*anyopaque) C.Ra8Err;
        pub extern fn ra8_vreg_dispatch() void;
    };
}
