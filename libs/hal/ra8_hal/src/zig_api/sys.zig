//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` AGT, cache, DLM, DOC, and ELC drivers.

const hal_common = @import("../hal_common.zig");
const agt_mod = @import("../internal/agt.zig");
const dlm_mod = @import("../internal/dlm.zig");
const doc_mod = @import("../internal/doc.zig");
const elc_mod = @import("../internal/elc.zig");

pub const agt = struct {
    pub const pulse_mode_continuous: u8 = 0;
    pub const pulse_mode_one_shot: u8 = 1;
    pub const polarity_active_high: u8 = agt_mod.polarity_active_high;
    pub const polarity_active_low: u8 = agt_mod.polarity_active_low;
    pub const pulse_compare_none: u8 = agt_mod.compare_none;
    pub const pulse_compare_a: u8 = agt_mod.compare_a;
    pub const pulse_compare_b: u8 = agt_mod.compare_b;
    pub const cascade_clk_pclkb: u8 = 0;
    pub const cascade_clk_pclkb_div8: u8 = 1;
    pub const cascade_clk_pclkb_div2: u8 = 2;

    pub const EventFn = agt_mod.EventFn;
    pub const PulseCfg = agt_mod.PulseCfg;
    pub const CascadeCfg = agt_mod.CascadeCfg;

    pub inline fn ra8_agt_start_free_run(_p0: u8, _p1: u16) u16 {
        const target = @import("../agt.zig").ra8_agt_start_free_run;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_agt_stop(_p0: u8) u16 {
        const target = @import("../agt.zig").ra8_agt_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_agt_deinit(_p0: u8) u16 {
        const target = @import("../agt.zig").ra8_agt_deinit;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_agt_set_reload(_p0: u8, _p1: u16) u16 {
        const target = @import("../agt.zig").ra8_agt_set_reload;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_agt_get_status(_p0: u8, _p1: ?*u8) u16 {
        const target = @import("../agt.zig").ra8_agt_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_agt_attach_handler(_p0: ?EventFn, _p1: ?*anyopaque) u16 {
        const target = @import("../agt.zig").ra8_agt_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_agt_dispatch(_p0: u8) void {
        const target = @import("../agt.zig").ra8_agt_dispatch;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        target(hal_common.coerceArg(P[0].?, _p0));
    }
    pub inline fn ra8_agt_enter_stop(_p0: u8) u16 {
        const target = @import("../agt.zig").ra8_agt_enter_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_agt_exit_stop(_p0: u8) u16 {
        const target = @import("../agt.zig").ra8_agt_exit_stop;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_agt_start_pulse_output(_p0: u8, _p1: ?*const PulseCfg) u16 {
        const target = @import("../agt.zig").ra8_agt_start_pulse_output;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_agt_start_cascade(_p0: ?*const CascadeCfg) u16 {
        const target = @import("../agt.zig").ra8_agt_start_cascade;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
};

pub const cache = struct {
    pub inline fn ra8_cache_dcache_line_bytes() u32 {
        return @import("../direct.zig").ra8_cache_dcache_line_bytes();
    }
    pub inline fn ra8_cache_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) u16 {
        return @import("../direct.zig").ra8_cache_dcache_clean_by_addr(addr, size);
    }
    pub inline fn ra8_cache_dcache_invalidate_by_addr(addr: ?*const anyopaque, size: u32) u16 {
        return @import("../direct.zig").ra8_cache_dcache_invalidate_by_addr(addr, size);
    }
    pub inline fn ra8_cache_dcache_clean_invalidate_by_addr(addr: ?*const anyopaque, size: u32) u16 {
        return @import("../direct.zig").ra8_cache_dcache_clean_invalidate_by_addr(addr, size);
    }
    pub inline fn ra8_cache_dcache_invalidate_all() void {
        @import("../direct.zig").ra8_cache_dcache_invalidate_all();
    }
    pub inline fn ra8_cache_icache_invalidate_all() void {
        @import("../direct.zig").ra8_cache_icache_invalidate_all();
    }
    pub inline fn ra8_cache_icache_enable() void {
        @import("../direct.zig").ra8_cache_icache_enable();
    }
    pub inline fn ra8_cache_icache_disable() void {
        @import("../direct.zig").ra8_cache_icache_disable();
    }
    pub inline fn ra8_cache_dcache_enable() void {
        @import("../direct.zig").ra8_cache_dcache_enable();
    }
    pub inline fn ra8_cache_dcache_disable() void {
        @import("../direct.zig").ra8_cache_dcache_disable();
    }
    pub inline fn ra8_cache_enable() void {
        @import("../direct.zig").ra8_cache_enable();
    }
};

pub const dlm = struct {
    pub const lifecycle_unknown: u8 = dlm_mod.lifecycle_unknown;
    pub const lifecycle_oem_open: u8 = dlm_mod.lifecycle_oem_open;
    pub const lifecycle_oem_auth: u8 = dlm_mod.lifecycle_oem_auth;
    pub const lifecycle_oem_locked: u8 = dlm_mod.lifecycle_oem_locked;
    pub const lifecycle_oem_default: u8 = dlm_mod.lifecycle_oem_default;

    pub const al0_locked: u8 = dlm_mod.al0_locked;
    pub const al1_auth: u8 = dlm_mod.al1_auth;
    pub const al2_auth: u8 = dlm_mod.al2_auth;
    pub const al_other: u8 = dlm_mod.al_other;

    pub const DlmStatus = dlm_mod.DlmStatus;
    pub const DlmHw = dlm_mod.DlmHw;

    pub inline fn ra8_dlm_is_opt_in_enabled() bool {
        const target = @import("../dlm.zig").ra8_dlm_is_opt_in_enabled;
        return hal_common.coerceRet(bool, target());
    }
    pub inline fn ra8_dlm_default_hw() ?*const DlmHw {
        const target = @import("../dlm.zig").ra8_dlm_default_hw;
        return hal_common.coerceRet(?*const DlmHw, target());
    }
    pub inline fn ra8_dlm_get_status_hw(_p0: ?*const DlmHw, _p1: ?*DlmStatus) u16 {
        const target = @import("../dlm.zig").ra8_dlm_get_status_hw;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_dlm_get_status(_p0: ?*DlmStatus) u16 {
        const target = @import("../dlm.zig").ra8_dlm_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_dlm_lockdown_debug_ports_hw(_p0: ?*const DlmHw) u16 {
        const target = @import("../dlm.zig").ra8_dlm_lockdown_debug_ports_hw;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_dlm_lockdown_debug_ports() u16 {
        const target = @import("../dlm.zig").ra8_dlm_lockdown_debug_ports;
        return hal_common.coerceRet(u16, target());
    }
    pub inline fn ra8_dlm_transition_recoverable_hw(_p0: ?*const DlmHw, _p1: u8) u16 {
        const target = @import("../dlm.zig").ra8_dlm_transition_recoverable_hw;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_dlm_transition_recoverable(_p0: u8) u16 {
        const target = @import("../dlm.zig").ra8_dlm_transition_recoverable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_dlm_is_debugger_attached_hw(_p0: ?*const DlmHw, _p1: ?*bool) u16 {
        const target = @import("../dlm.zig").ra8_dlm_is_debugger_attached_hw;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_dlm_is_debugger_attached(_p0: ?*bool) u16 {
        const target = @import("../dlm.zig").ra8_dlm_is_debugger_attached;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
};

pub const doc = struct {
    pub const window_inside: u8 = doc_mod.window_inside;
    pub const window_outside: u8 = doc_mod.window_outside;

    pub inline fn ra8_doc_init() u16 {
        return @import("../direct.zig").ra8_doc_init();
    }
    pub inline fn ra8_doc_add16(a: u16, b: u16, out_sum: ?*u16) u16 {
        return @import("../direct.zig").ra8_doc_add16(a, b, out_sum);
    }
    pub inline fn ra8_doc_sub16(a: u16, b: u16, out_diff: ?*u16) u16 {
        return @import("../direct.zig").ra8_doc_sub16(a, b, out_diff);
    }
    pub inline fn ra8_doc_set_window(lower: u16, upper: u16, polarity: u8) u16 {
        return @import("../direct.zig").ra8_doc_set_window(lower, upper, polarity);
    }
    pub inline fn ra8_doc_window_compare(value: u16, out_flag: ?*bool) u16 {
        return @import("../direct.zig").ra8_doc_window_compare(value, out_flag);
    }
};

pub const elc = struct {
    pub const elsr_count: u8 = elc_mod.elsr_count;
    pub const segr_count: u8 = elc_mod.segr_count;

    pub inline fn ra8_elc_init() u16 {
        return @import("../direct.zig").ra8_elc_init();
    }
    pub inline fn ra8_elc_deinit() u16 {
        return @import("../direct.zig").ra8_elc_deinit();
    }
    pub inline fn ra8_elc_link(elsr_index: u8, event: u16) u16 {
        return @import("../direct.zig").ra8_elc_link(elsr_index, event);
    }
    pub inline fn ra8_elc_unlink(elsr_index: u8) u16 {
        return @import("../direct.zig").ra8_elc_unlink(elsr_index);
    }
    pub inline fn ra8_elc_software_trigger(event_index: u8) u16 {
        return @import("../direct.zig").ra8_elc_software_trigger(event_index);
    }
    pub inline fn ra8_elc_is_enabled(out_enabled: ?*bool) u16 {
        return @import("../direct.zig").ra8_elc_is_enabled(out_enabled);
    }
};
