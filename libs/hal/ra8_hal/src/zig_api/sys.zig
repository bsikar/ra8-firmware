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

    pub const ra8_agt_start_free_run = @import("../agt.zig").ra8_agt_start_free_run;
    pub const ra8_agt_stop = @import("../agt.zig").ra8_agt_stop;
    pub const ra8_agt_deinit = @import("../agt.zig").ra8_agt_deinit;
    pub const ra8_agt_set_reload = @import("../agt.zig").ra8_agt_set_reload;
    pub const ra8_agt_get_status = @import("../agt.zig").ra8_agt_get_status;
    pub const ra8_agt_attach_handler = @import("../agt.zig").ra8_agt_attach_handler;
    pub const ra8_agt_dispatch = @import("../agt.zig").ra8_agt_dispatch;
    pub const ra8_agt_enter_stop = @import("../agt.zig").ra8_agt_enter_stop;
    pub const ra8_agt_exit_stop = @import("../agt.zig").ra8_agt_exit_stop;
    pub const ra8_agt_start_pulse_output = @import("../agt.zig").ra8_agt_start_pulse_output;
    pub const ra8_agt_start_cascade = @import("../agt.zig").ra8_agt_start_cascade;
};

pub const cache = struct {
    pub const ra8_cache_dcache_line_bytes = @import("../direct/cache.zig").ra8_cache_dcache_line_bytes;
    pub const ra8_cache_dcache_clean_by_addr = @import("../direct/cache.zig").ra8_cache_dcache_clean_by_addr;
    pub const ra8_cache_dcache_invalidate_by_addr = @import("../direct/cache.zig").ra8_cache_dcache_invalidate_by_addr;
    pub const ra8_cache_dcache_clean_invalidate_by_addr = @import("../direct/cache.zig").ra8_cache_dcache_clean_invalidate_by_addr;
    pub const ra8_cache_dcache_invalidate_all = @import("../direct/cache.zig").ra8_cache_dcache_invalidate_all;
    pub const ra8_cache_icache_invalidate_all = @import("../direct/cache.zig").ra8_cache_icache_invalidate_all;
    pub const ra8_cache_icache_enable = @import("../direct/cache.zig").ra8_cache_icache_enable;
    pub const ra8_cache_icache_disable = @import("../direct/cache.zig").ra8_cache_icache_disable;
    pub const ra8_cache_dcache_enable = @import("../direct/cache.zig").ra8_cache_dcache_enable;
    pub const ra8_cache_dcache_disable = @import("../direct/cache.zig").ra8_cache_dcache_disable;
    pub const ra8_cache_enable = @import("../direct/cache.zig").ra8_cache_enable;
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

    pub const ra8_dlm_is_opt_in_enabled = @import("../dlm.zig").ra8_dlm_is_opt_in_enabled;
    pub const ra8_dlm_default_hw = @import("../dlm.zig").ra8_dlm_default_hw;
    pub const ra8_dlm_get_status_hw = @import("../dlm.zig").ra8_dlm_get_status_hw;
    pub const ra8_dlm_get_status = @import("../dlm.zig").ra8_dlm_get_status;
    pub const ra8_dlm_lockdown_debug_ports_hw = @import("../dlm.zig").ra8_dlm_lockdown_debug_ports_hw;
    pub const ra8_dlm_lockdown_debug_ports = @import("../dlm.zig").ra8_dlm_lockdown_debug_ports;
    pub const ra8_dlm_transition_recoverable_hw = @import("../dlm.zig").ra8_dlm_transition_recoverable_hw;
    pub const ra8_dlm_transition_recoverable = @import("../dlm.zig").ra8_dlm_transition_recoverable;
    pub const ra8_dlm_is_debugger_attached_hw = @import("../dlm.zig").ra8_dlm_is_debugger_attached_hw;
    pub const ra8_dlm_is_debugger_attached = @import("../dlm.zig").ra8_dlm_is_debugger_attached;
};

pub const doc = struct {
    pub const window_inside: u8 = doc_mod.window_inside;
    pub const window_outside: u8 = doc_mod.window_outside;

    pub const ra8_doc_init = @import("../direct/doc.zig").ra8_doc_init;
    pub const ra8_doc_add16 = @import("../direct/doc.zig").ra8_doc_add16;
    pub const ra8_doc_sub16 = @import("../direct/doc.zig").ra8_doc_sub16;
    pub const ra8_doc_set_window = @import("../direct/doc.zig").ra8_doc_set_window;
    pub const ra8_doc_window_compare = @import("../direct/doc.zig").ra8_doc_window_compare;
};

pub const elc = struct {
    pub const elsr_count: u8 = elc_mod.elsr_count;
    pub const segr_count: u8 = elc_mod.segr_count;

    pub const ra8_elc_init = @import("../direct/elc.zig").ra8_elc_init;
    pub const ra8_elc_deinit = @import("../direct/elc.zig").ra8_elc_deinit;
    pub const ra8_elc_link = @import("../direct/elc.zig").ra8_elc_link;
    pub const ra8_elc_unlink = @import("../direct/elc.zig").ra8_elc_unlink;
    pub const ra8_elc_software_trigger = @import("../direct/elc.zig").ra8_elc_software_trigger;
    pub const ra8_elc_is_enabled = @import("../direct/elc.zig").ra8_elc_is_enabled;
};
