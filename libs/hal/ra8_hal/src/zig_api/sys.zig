//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` AGT, cache, DLM, DOC, and ELC drivers.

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

    pub extern fn ra8_agt_start_free_run(channel: u8, reload: u16) callconv(.c) u16;
    pub extern fn ra8_agt_stop(channel: u8) callconv(.c) u16;
    pub extern fn ra8_agt_deinit(channel: u8) callconv(.c) u16;
    pub extern fn ra8_agt_set_reload(channel: u8, reload: u16) callconv(.c) u16;
    pub extern fn ra8_agt_get_status(channel: u8, out_mask: ?*u8) callconv(.c) u16;
    pub extern fn ra8_agt_attach_handler(f: ?EventFn, ctx: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_agt_dispatch(channel: u8) callconv(.c) void;
    pub extern fn ra8_agt_enter_stop(channel: u8) callconv(.c) u16;
    pub extern fn ra8_agt_exit_stop(channel: u8) callconv(.c) u16;
    pub extern fn ra8_agt_start_pulse_output(channel: u8, cfg: ?*const PulseCfg) callconv(.c) u16;
    pub extern fn ra8_agt_start_cascade(cfg: ?*const CascadeCfg) callconv(.c) u16;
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

    pub extern fn ra8_dlm_is_opt_in_enabled() callconv(.c) bool;
    pub extern fn ra8_dlm_default_hw() callconv(.c) ?*const DlmHw;
    pub extern fn ra8_dlm_get_status_hw(hw: ?*const DlmHw, out_status: ?*DlmStatus) callconv(.c) u16;
    pub extern fn ra8_dlm_get_status(out_status: ?*DlmStatus) callconv(.c) u16;
    pub extern fn ra8_dlm_lockdown_debug_ports_hw(hw: ?*const DlmHw) callconv(.c) u16;
    pub extern fn ra8_dlm_lockdown_debug_ports() callconv(.c) u16;
    pub extern fn ra8_dlm_transition_recoverable_hw(hw: ?*const DlmHw, target_state: u8) callconv(.c) u16;
    pub extern fn ra8_dlm_transition_recoverable(target_state: u8) callconv(.c) u16;
    pub extern fn ra8_dlm_is_debugger_attached_hw(hw: ?*const DlmHw, out_attached: ?*bool) callconv(.c) u16;
    pub extern fn ra8_dlm_is_debugger_attached(out_attached: ?*bool) callconv(.c) u16;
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
