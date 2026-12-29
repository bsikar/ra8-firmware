//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_hal.abi` forwarders for LVD, VREG, LPM, PWR, ACMPHS, TSN, ADC, and DAC.

const hal_common = @import("../hal_common.zig");
const Err = u16;
const direct = @import("../direct.zig");
const root = @import("../ra8_hal.zig");
const lvd = root.lvd;
pub inline fn ra8_pwr_init() Err {
    return direct.ra8_pwr_init();
}
pub inline fn ra8_lpm_prcr_unlock() Err {
    return direct.ra8_lpm_prcr_unlock();
}
pub inline fn ra8_lpm_prcr_relock() Err {
    return direct.ra8_lpm_prcr_relock();
}
pub inline fn ra8_lpm_init(cfg: ?*const anyopaque) Err {
    return direct.ra8_lpm_init(cfg);
}
pub inline fn ra8_lpm_ulpt_wake_prepare(cb: ?*const anyopaque, ctx: ?*anyopaque, isr_prio: u8) Err {
    return direct.ra8_lpm_ulpt_wake_prepare(cb, ctx, isr_prio);
}
pub inline fn ra8_lpm_ulpt_ms_to_ticks(period_ms: u32, out_ticks: *u32) Err {
    return direct.ra8_lpm_ulpt_ms_to_ticks(period_ms, out_ticks);
}
pub inline fn ra8_lpm_ulpt_standby_ticks(ticks: u32) Err {
    return direct.ra8_lpm_ulpt_standby_ticks(ticks);
}
pub inline fn ra8_lpm_ulpt_wake_disarm() Err {
    return direct.ra8_lpm_ulpt_wake_disarm();
}
pub inline fn ra8_lpm_set_clock_stop(clock: u8, stop: bool) Err {
    return direct.ra8_lpm_set_clock_stop(clock, stop);
}
pub inline fn ra8_lpm_enter_sleep(mode: u8) Err {
    return direct.ra8_lpm_enter_sleep(mode);
}
pub inline fn ra8_adc_init() Err {
    const target = @import("../direct/adc.zig").ra8_adc_init;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_adc_read_channel(_p0: u8, _p1: ?*u16) Err {
    const target = @import("../direct/adc.zig").ra8_adc_read_channel;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_dac_b_init() Err {
    const target = @import("../direct/dac_b.zig").ra8_dac_b_init;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_dac_b_write(_p0: u8, _p1: u16) Err {
    const target = @import("../direct/dac_b.zig").ra8_dac_b_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_acmphs_init() Err {
    const target = @import("../acmphs.zig").ra8_acmphs_init;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_acmphs_read_output(_p0: u8, _p1: ?*u8) Err {
    const target = @import("../acmphs.zig").ra8_acmphs_read_output;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_acmphs_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../acmphs.zig").ra8_acmphs_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_acmphs_channel_deinit(_p0: u8) Err {
    const target = @import("../acmphs.zig").ra8_acmphs_channel_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_acmphs_channel_enable(_p0: u8) Err {
    const target = @import("../acmphs.zig").ra8_acmphs_channel_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_acmphs_channel_init(_p0: u8, _p1: ?*const anyopaque) Err {
    const target = @import("../acmphs.zig").ra8_acmphs_channel_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_acmphs_clear_status(_p0: u8) Err {
    const target = @import("../acmphs.zig").ra8_acmphs_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_acmphs_dispatch(_p0: u8) void {
    const target = @import("../acmphs.zig").ra8_acmphs_dispatch;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0));
}
pub inline fn ra8_acmphs_enter_stop(_p0: u8) Err {
    const target = @import("../acmphs.zig").ra8_acmphs_enter_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_acmphs_exit_stop(_p0: u8) Err {
    const target = @import("../acmphs.zig").ra8_acmphs_exit_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_acmphs_get_status(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../acmphs.zig").ra8_acmphs_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_acmphs_set_inputs(_p0: u8, _p1: u8, _p2: u8) Err {
    const target = @import("../acmphs.zig").ra8_acmphs_set_inputs;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_lvd_attach_channel_handler(_p0: u8, _p1: ?*const anyopaque, _p2: ?*anyopaque) Err {
    const target = @import("../lvd_events.zig").ra8_lvd_attach_channel_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_lvd_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../lvd_events.zig").ra8_lvd_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_lvd_cancel_deep_standby_path() Err {
    const target = @import("../lvd_events.zig").ra8_lvd_cancel_deep_standby_path;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_lvd_channel_deinit(_p0: u8) Err {
    const target = @import("../lvd.zig").ra8_lvd_channel_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_lvd_channel_init(_p0: u8, _p1: ?*const anyopaque) Err {
    const target = @import("../lvd.zig").ra8_lvd_channel_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_lvd_clear_status(_p0: u8) Err {
    const target = @import("../lvd_runtime.zig").ra8_lvd_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_lvd_configure_for_standby(_p0: u8) Err {
    const target = @import("../lvd_events.zig").ra8_lvd_configure_for_standby;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_lvd_disable_cmpe(_p0: u8) Err {
    const target = @import("../lvd_runtime.zig").ra8_lvd_disable_cmpe;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_lvd_disable_elc_event(_p0: u8) Err {
    const target = @import("../lvd_events.zig").ra8_lvd_disable_elc_event;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_lvd_disable_irq(_p0: u8) Err {
    const target = @import("../lvd_runtime.zig").ra8_lvd_disable_irq;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_lvd_disable_reset(_p0: u8) Err {
    const target = @import("../lvd_runtime.zig").ra8_lvd_disable_reset;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_lvd_dispatch(_p0: u8) void {
    const target = @import("../lvd_events.zig").ra8_lvd_dispatch;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0));
}
pub inline fn ra8_lvd_enable_cmpe(_p0: u8) Err {
    const target = @import("../lvd_runtime.zig").ra8_lvd_enable_cmpe;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_lvd_enable_elc_event(_p0: u8) Err {
    const target = @import("../lvd_events.zig").ra8_lvd_enable_elc_event;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_lvd_enable_irq(_p0: u8) Err {
    const target = @import("../lvd_runtime.zig").ra8_lvd_enable_irq;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_lvd_enable_reset(_p0: u8) Err {
    const target = @import("../lvd_runtime.zig").ra8_lvd_enable_reset;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_lvd_filter_delay_us(_p0: u8, _p1: u32) u32 {
    const target = @import("../lvd_events.zig").ra8_lvd_filter_delay_us;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u32, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_lvd_get_status(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../lvd_runtime.zig").ra8_lvd_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_lvd_relock_n_channels() Err {
    const target = @import("../lvd_events.zig").ra8_lvd_relock_n_channels;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_lvd_set_filter(_p0: u8, _p1: u8, _p2: bool) Err {
    const target = @import("../lvd_runtime.zig").ra8_lvd_set_filter;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_lvd_set_hysteresis_mode(_p0: u8, _p1: u8) Err {
    const target = @import("../lvd_runtime.zig").ra8_lvd_set_hysteresis_mode;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_lvd_set_irq_edge(_p0: u8, _p1: u8) Err {
    const target = @import("../lvd.zig").ra8_lvd_set_irq_edge;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_lvd_set_irq_kind(_p0: u8, _p1: u8) Err {
    const target = @import("../lvd.zig").ra8_lvd_set_irq_kind;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_lvd_set_negate_mode(_p0: u8, _p1: u8) Err {
    const target = @import("../lvd_runtime.zig").ra8_lvd_set_negate_mode;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_lvd_set_security(_p0: u32) Err {
    const target = @import("../lvd_events.zig").ra8_lvd_set_security;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_lvd_set_threshold(_p0: u8, _p1: u8) Err {
    const target = @import("../lvd.zig").ra8_lvd_set_threshold;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_lvd_unlock_n_channels() Err {
    const target = @import("../lvd_events.zig").ra8_lvd_unlock_n_channels;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_tsn_clear_status() Err {
    const target = @import("../tsn.zig").ra8_tsn_clear_status;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_tsn_convert_to_milli_c(_p0: u16, _p1: ?*anyopaque) Err {
    const target = @import("../tsn.zig").ra8_tsn_convert_to_milli_c;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_tsn_deinit() Err {
    const target = @import("../tsn.zig").ra8_tsn_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_tsn_enter_stop() Err {
    const target = @import("../tsn.zig").ra8_tsn_enter_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_tsn_exit_stop() Err {
    const target = @import("../tsn.zig").ra8_tsn_exit_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_tsn_get_status(_p0: ?*anyopaque) Err {
    const target = @import("../tsn.zig").ra8_tsn_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_tsn_init(_p0: ?*const anyopaque) Err {
    const target = @import("../tsn.zig").ra8_tsn_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_tsn_read_die_temp_milli_c(_p0: ?*anyopaque) Err {
    const target = @import("../tsn.zig").ra8_tsn_read_die_temp_milli_c;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_tsn_read_raw(_p0: u16, _p1: ?*anyopaque) Err {
    const target = @import("../tsn.zig").ra8_tsn_read_raw;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_vreg_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../vreg.zig").ra8_vreg_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_vreg_clear_status(_p0: u8) Err {
    const target = @import("../vreg.zig").ra8_vreg_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vreg_deinit() Err {
    const target = @import("../vreg.zig").ra8_vreg_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_vreg_dispatch() void {
    const target = @import("../vreg.zig").ra8_vreg_dispatch;
    target();
}
pub inline fn ra8_vreg_enter_standby(_p0: u8) Err {
    const target = @import("../vreg.zig").ra8_vreg_enter_standby;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vreg_enter_stop() Err {
    const target = @import("../vreg.zig").ra8_vreg_enter_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_vreg_exit_stop() Err {
    const target = @import("../vreg.zig").ra8_vreg_exit_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_vreg_get_status(_p0: ?*anyopaque) Err {
    const target = @import("../vreg.zig").ra8_vreg_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vreg_init(_p0: ?*const anyopaque) Err {
    const target = @import("../vreg.zig").ra8_vreg_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vreg_reset() Err {
    const target = @import("../vreg.zig").ra8_vreg_reset;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_vreg_set_fast_startup(_p0: bool) Err {
    const target = @import("../vreg.zig").ra8_vreg_set_fast_startup;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vreg_set_ldo_boost(_p0: bool) Err {
    const target = @import("../vreg.zig").ra8_vreg_set_ldo_boost;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vreg_set_lv_profile(_p0: u8) Err {
    const target = @import("../vreg.zig").ra8_vreg_set_lv_profile;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vreg_set_mode(_p0: u8) Err {
    const target = @import("../vreg.zig").ra8_vreg_set_mode;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vreg_set_ocp(_p0: u8) Err {
    const target = @import("../vreg.zig").ra8_vreg_set_ocp;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_vreg_set_vccsel(_p0: u8) Err {
    const target = @import("../vreg.zig").ra8_vreg_set_vccsel;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
