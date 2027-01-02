//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` system control (PRCR, power, cache, reset).

const d_pwr = @import("../direct/pwr.zig");
const d_cache = @import("../direct/cache.zig");
pub const prcr = @import("../internal/prcr.zig");
pub const reset = @import("reset.zig");

pub const pwr = struct {
    pub const init = d_pwr.ra8_pwr_init;
    pub const moduleRequest = d_pwr.ra8_pwr_module_request;
    pub const moduleRelease = d_pwr.ra8_pwr_module_release;
    pub const setWakeSource = d_pwr.ra8_pwr_set_wake_source;
    pub const clearWakeSource = d_pwr.ra8_pwr_clear_wake_source;
    pub const wakeSourceIsEnabled = d_pwr.ra8_pwr_wake_source_is_enabled;
    pub const enterSleep = d_pwr.ra8_pwr_enter_sleep;
    pub const enterSoftwareStandby = d_pwr.ra8_pwr_enter_software_standby;
    pub const getClockHz = d_pwr.ra8_pwr_get_clock_hz;
};

pub const cache = struct {
    pub const dcacheLineBytes = d_cache.ra8_cache_dcache_line_bytes;
    pub const dcacheCleanByAddr = d_cache.ra8_cache_dcache_clean_by_addr;
    pub const dcacheInvalidateByAddr = d_cache.ra8_cache_dcache_invalidate_by_addr;
    pub const dcacheCleanInvalidateByAddr = d_cache.ra8_cache_dcache_clean_invalidate_by_addr;
    pub const dcacheInvalidateAll = d_cache.ra8_cache_dcache_invalidate_all;
    pub const icacheInvalidateAll = d_cache.ra8_cache_icache_invalidate_all;
    pub const icacheEnable = d_cache.ra8_cache_icache_enable;
    pub const icacheDisable = d_cache.ra8_cache_icache_disable;
    pub const dcacheEnable = d_cache.ra8_cache_dcache_enable;
    pub const dcacheDisable = d_cache.ra8_cache_dcache_disable;
    pub const enable = d_cache.ra8_cache_enable;
};
