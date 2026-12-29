//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_hal.abi` forwarders for system, DMA, clocks, timers, GPIO, IPC, and core.

const hal_common = @import("../hal_common.zig");
const Err = u16;
const direct = @import("../direct.zig");
const root = @import("../ra8_hal.zig");
const dmac = root.dmac;
const gpt = root.gpt;
const pfs = root.pfs;
const sys = root.sys;
const ipc = root.ipc;
const isr = root.isr;
pub inline fn ra8_dma_dispatch_complete(_p0: u8) void {
    const target = @import("../dma.zig").ra8_dma_dispatch_complete;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0));
}
pub inline fn ra8_dma_channel_is_busy(_p0: u8, _p1: ?*bool) u16 {
    const target = @import("../dma.zig").ra8_dma_channel_is_busy;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_dma_release(_p0: u8) u16 {
    const target = @import("../dma.zig").ra8_dma_release;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_dma_request(_p0: ?*const anyopaque, _p1: ?*u8) Err {
    const target = @import("../dma.zig").ra8_dma_request;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_dma_deinit() Err {
    const target = @import("../dma.zig").ra8_dma_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_cgc_init() Err {
    const target = @import("../direct/cgc.zig").ra8_cgc_init;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_cgc_get_clock_hz(_p0: u8, _p1: ?*u32) Err {
    const target = @import("../direct/cgc.zig").ra8_cgc_get_clock_hz;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_cgc_eswclk_init() Err {
    const target = @import("../cgc_eswclk.zig").ra8_cgc_eswclk_init;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_cgc_eswclk_hz(_p0: ?*u32) Err {
    const target = @import("../cgc_eswclk.zig").ra8_cgc_eswclk_hz;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_mstp_init() Err {
    const target = @import("../mstp.zig").ra8_mstp_init;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_mstp_enable(_p0: u16) Err {
    const target = @import("../mstp.zig").ra8_mstp_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_mstp_disable(_p0: u16) Err {
    const target = @import("../mstp.zig").ra8_mstp_disable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_isr_globals_enable() void {
    const target = @import("../isr_globals.zig").ra8_isr_globals_enable;
    target();
}
pub inline fn ra8_isr_globals_disable() void {
    const target = @import("../isr_globals.zig").ra8_isr_globals_disable;
    target();
}
pub inline fn ra8_rtc_init() Err {
    return direct.ra8_rtc_init();
}
pub inline fn ra8_rtc_deinit() Err {
    const target = @import("../rtc_events.zig").ra8_rtc_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_rtc_set(dt: ?*const anyopaque) Err {
    return direct.ra8_rtc_set(dt);
}
pub inline fn ra8_rtc_get(out: ?*anyopaque) Err {
    return direct.ra8_rtc_get(out);
}
pub inline fn ra8_rtc_set_alarm(alarm: ?*const anyopaque) Err {
    return direct.ra8_rtc_set_alarm(alarm);
}
pub inline fn ra8_rtc_set_irq_enable(_p0: u8) Err {
    const target = @import("../rtc_events.zig").ra8_rtc_set_irq_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_reset_init() Err {
    const target = @import("../direct/reset.zig").ra8_reset_init;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_reset_get_cause(_p0: ?*u8) Err {
    const target = @import("../direct/reset.zig").ra8_reset_get_cause;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_wdt_refresh_for(which: u8) Err {
    return direct.ra8_wdt_refresh_for(which);
}
pub inline fn ceuWaitForFrame(_p0: ?*anyopaque, _p1: ?*u32) Err {
    const target = @import("../camera_source_ceu.zig").waitForFrameCeu;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), _p1));
}
pub inline fn ra8_pfs_route_peripheral(pin: u16, psel: u8, owner: ?[*:0]const u8) Err {
    return direct.ra8_pfs_route_peripheral(pin, psel, owner);
}
pub inline fn ra8_pfs_set_drive_strength(pin: u16, dscr: u8) Err {
    return direct.ra8_pfs_set_drive_strength(pin, dscr);
}
pub inline fn ra8_pin_interface_default() *const pfs.PinInterface {
    return direct.ra8_pin_interface_default();
}
pub inline fn ra8_gpio_output_init(pin: u16, init_level: u8) Err {
    return direct.ra8_gpio_output_init(pin, init_level);
}
pub inline fn ra8_gpio_input_init(pin: u16, pull: u8) Err {
    return direct.ra8_gpio_input_init(pin, pull);
}
pub inline fn ra8_gpio_write(pin: u16, level: u8) Err {
    return direct.ra8_gpio_write(pin, level);
}
pub inline fn ra8_gpio_read(pin: u16, out_level: ?*u8) Err {
    return direct.ra8_gpio_read(pin, out_level);
}
pub inline fn ra8_gpio_toggle(pin: u16) Err {
    return direct.ra8_gpio_toggle(pin);
}
pub inline fn ra8_gpio_release(pin: u16) Err {
    return direct.ra8_gpio_release(pin);
}
pub inline fn ra8_dmac_start_block(_p0: u8, _p1: *const dmac.Config) Err {
    const target = @import("../direct/dmac.zig").ra8_dmac_start_block;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_dmac_software_trigger(_p0: u8) Err {
    const target = @import("../direct/dmac.zig").ra8_dmac_software_trigger;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_dmac_wait_idle(_p0: u8, _p1: u32) Err {
    const target = @import("../direct/dmac.zig").ra8_dmac_wait_idle;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_dmac_stop(_p0: u8) Err {
    const target = @import("../direct/dmac.zig").ra8_dmac_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_gpt_init(_p0: u8, _p1: ?*const gpt.Cfg) Err {
    const target = @import("../direct/gpt.zig").ra8_gpt_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_gpt_deinit(_p0: u8) Err {
    const target = @import("../direct/gpt.zig").ra8_gpt_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_gpt_start(_p0: u8) Err {
    const target = @import("../direct/gpt.zig").ra8_gpt_start;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_gpt_stop(_p0: u8) Err {
    const target = @import("../direct/gpt.zig").ra8_gpt_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_gpt_read(_p0: u8, _p1: ?*u32) Err {
    const target = @import("../direct/gpt.zig").ra8_gpt_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_gpt_period_set(_p0: u8, _p1: u32) Err {
    const target = @import("../direct/gpt.zig").ra8_gpt_period_set;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_gpt_set_duty(_p0: u8, _p1: u8, _p2: u32) Err {
    const target = @import("../direct/gpt.zig").ra8_gpt_set_duty;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_gpt_duty_cycle_set(_p0: u8, _p1: u8, _p2: u32) Err {
    const target = @import("../direct/gpt.zig").ra8_gpt_duty_cycle_set;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_gpt_pwm_pin_configure(_p0: u8, _p1: u8, _p2: *const gpt.PinCfg) Err {
    const target = @import("../direct/gpt.zig").ra8_gpt_pwm_pin_configure;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_gpt_get_status(_p0: u8, _p1: *u32) Err {
    const target = @import("../direct/gpt.zig").ra8_gpt_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_gpt_clear_status(_p0: u8, _p1: u32) Err {
    const target = @import("../direct/gpt.zig").ra8_gpt_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_gpt_capture_configure(_p0: u8, _p1: u8, _p2: u32) Err {
    const target = @import("../direct/gpt.zig").ra8_gpt_capture_configure;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_gpt_capture_read(_p0: u8, _p1: u8, _p2: ?*u32) Err {
    const target = @import("../direct/gpt.zig").ra8_gpt_capture_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_fpu_dp_madd(a: f64, b: f64, c: f64) f64 {
    return @import("../fpu_probe.zig").ra8_fpu_dp_madd(a, b, c);
}
pub const ra8_cache_dcache_invalidate_all = sys.cache.ra8_cache_dcache_invalidate_all;
pub const ra8_cache_icache_enable = sys.cache.ra8_cache_icache_enable;
pub const ra8_cache_dcache_enable = sys.cache.ra8_cache_dcache_enable;
pub const ra8_cache_dcache_clean_by_addr = sys.cache.ra8_cache_dcache_clean_by_addr;
pub const ra8_cache_dcache_invalidate_by_addr = sys.cache.ra8_cache_dcache_invalidate_by_addr;
pub const ra8_cache_dcache_clean_invalidate_by_addr = sys.cache.ra8_cache_dcache_clean_invalidate_by_addr;
pub const ra8_hw_dsb = hal_common.dsb;
pub const ra8_hw_isb = hal_common.isb;
pub const ra8_scb_set_vtor = hal_common.scbSetVtor;
pub inline fn ra8_wdt_init(cfg: ?*const anyopaque) Err {
    return direct.ra8_wdt_init(cfg);
}
pub inline fn ra8_wdt_refresh_deferred() void {
    direct.ra8_wdt_refresh_deferred();
}
pub inline fn ra8_isr_init() Err {
    const target = @import("../isr.zig").ra8_isr_init;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_isr_register(_p0: u16, _p1: ?*const anyopaque, _p2: ?*anyopaque, _p3: u8, _p4: ?*u16) Err {
    const target = @import("../isr.zig").ra8_isr_register;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_isr_lookup_slot(_p0: u16, _p1: ?*u16) Err {
    const target = @import("../isr.zig").ra8_isr_lookup_slot;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_dma_init() Err {
    const target = @import("../dma.zig").ra8_dma_init;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_cgc_pll2_enable(_p0: u8, _p1: u8, _p2: u8) Err {
    const target = @import("../cgc_usb.zig").ra8_cgc_pll2_enable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_cgc_usbfs_clock_enable() Err {
    const target = @import("../cgc_usb.zig").ra8_cgc_usbfs_clock_enable;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_cgc_usbhs_pll_enable() Err {
    const target = @import("../cgc_usb.zig").ra8_cgc_usbhs_pll_enable;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_cpu1_release(_p0: ?*anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../dual_core.zig").ra8_cpu1_release;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ipc_init(_p0: ?*const anyopaque) Err {
    const target = @import("../direct/ipc.zig").ra8_ipc_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ipc_attach_event_handler(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: ?*anyopaque) Err {
    const target = @import("../direct/ipc.zig").ra8_ipc_attach_event_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_ipc_install_isr(_p0: u8, _p1: u8) Err {
    const target = @import("../direct/ipc.zig").ra8_ipc_install_isr;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ipc_send_event(_p0: u8, _p1: u8) Err {
    const target = @import("../direct/ipc.zig").ra8_ipc_send_event;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_mpc_set_open_drain(port: u8, pin_index: u8, enable: bool) Err {
    return direct.ra8_mpc_set_open_drain(port, pin_index, enable);
}
pub inline fn ra8_icu_configure_irq_pin(irq_num: u8, cfg: ?*const anyopaque) Err {
    return direct.ra8_icu_configure_irq_pin(irq_num, cfg);
}
pub inline fn ra8_cpu1_halt() Err {
    const target = @import("../dual_core.zig").ra8_cpu1_halt;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_cpu1_is_running() bool {
    const target = @import("../dual_core.zig").ra8_cpu1_is_running;
    return hal_common.coerceRet(bool, target());
}
pub inline fn ra8_dma_fake_peek_request(_p0: u8) ?*const dmac.Request {
    const target = @import("../dma.zig").fakePeek;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(?*const dmac.Request, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_dual_core_test_actcsr_key() *const volatile anyopaque {
    const target = @import("../dual_core.zig").actcsrTestKey;
    return hal_common.coerceRet(*const volatile anyopaque, target());
}
pub inline fn ra8_isr_dispatch(_p0: u16) void {
    const target = @import("../isr.zig").ra8_isr_dispatch;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0));
}
pub inline fn ra8_isr_set_dtc(_p0: u16, _p1: bool) Err {
    const target = @import("../isr.zig").ra8_isr_set_dtc;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_isr_set_priority(_p0: u16, _p1: u8) Err {
    const target = @import("../isr.zig").ra8_isr_set_priority;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_isr_unregister(_p0: u16) Err {
    const target = @import("../isr.zig").ra8_isr_unregister;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_mstp_get_refcount(_p0: u16, _p1: ?*anyopaque) Err {
    const target = @import("../mstp.zig").ra8_mstp_get_refcount;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_mstp_is_stopped(_p0: u16, _p1: ?*anyopaque) Err {
    const target = @import("../mstp.zig").ra8_mstp_is_stopped;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rtc_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../rtc_events.zig").ra8_rtc_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_rtc_clear_status(_p0: u8) Err {
    const target = @import("../rtc_events.zig").ra8_rtc_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_rtc_dispatch() void {
    const target = @import("../rtc_events.zig").ra8_rtc_dispatch;
    target();
}
pub inline fn ra8_rtc_enter_stop() Err {
    const target = @import("../rtc_stop.zig").ra8_rtc_enter_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_rtc_exit_stop() Err {
    const target = @import("../rtc_stop.zig").ra8_rtc_exit_stop;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_rtc_get_status(_p0: ?*anyopaque) Err {
    const target = @import("../rtc_events.zig").ra8_rtc_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ulpt_attach_handler(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../ulpt.zig").ra8_ulpt_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ulpt_deinit(_p0: u8) Err {
    const target = @import("../ulpt.zig").ra8_ulpt_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ulpt_dispatch(_p0: u8) void {
    const target = @import("../ulpt.zig").ra8_ulpt_dispatch;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0));
}
pub inline fn ra8_ulpt_enter_stop(_p0: u8) Err {
    const target = @import("../ulpt.zig").ra8_ulpt_enter_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ulpt_exit_stop(_p0: u8) Err {
    const target = @import("../ulpt.zig").ra8_ulpt_exit_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_ulpt_get_status(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../ulpt.zig").ra8_ulpt_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ulpt_init() Err {
    const target = @import("../ulpt.zig").ra8_ulpt_init;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_ulpt_set_period(_p0: u8, _p1: u32) Err {
    const target = @import("../ulpt.zig").ra8_ulpt_set_period;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ulpt_start(_p0: u8, _p1: u32) Err {
    const target = @import("../ulpt.zig").ra8_ulpt_start;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_ulpt_stop(_p0: u8) Err {
    const target = @import("../ulpt.zig").ra8_ulpt_stop;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
