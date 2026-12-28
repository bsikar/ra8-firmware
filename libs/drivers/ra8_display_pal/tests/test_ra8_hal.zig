//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host test double for `ra8_hal` used by `ra8_display_pal` unit tests.

pub const abi = struct {
    pub const GlcdcInitFn = *const fn (*const anyopaque) u16;
    pub const GlcdcBgFn = *const fn (u32) u16;
    pub const GlcdcStartFn = *const fn (bool) u16;
    pub const GlcdcShowFn = *const fn (u32) u16;
    pub const GlcdcDeinitFn = *const fn () u16;
    pub const CacheCleanFn = *const fn (?*const anyopaque, u32) u16;

    pub var on_glcdc_init: ?GlcdcInitFn = null;
    pub var on_glcdc_set_background_color: ?GlcdcBgFn = null;
    pub var on_glcdc_start: ?GlcdcStartFn = null;
    pub var on_glcdc_layer1_show: ?GlcdcShowFn = null;
    pub var on_glcdc_deinit: ?GlcdcDeinitFn = null;
    pub var on_cache_dcache_clean_by_addr: ?CacheCleanFn = null;

    pub fn ra8_glcdc_init(cfg: *const anyopaque) u16 {
        if (on_glcdc_init) |cb| return cb(cfg);
        return 0;
    }

    pub fn ra8_glcdc_set_background_color(argb: u32) u16 {
        if (on_glcdc_set_background_color) |cb| return cb(argb);
        return 0;
    }

    pub fn ra8_glcdc_start(enable: bool) u16 {
        if (on_glcdc_start) |cb| return cb(enable);
        return 0;
    }

    pub fn ra8_glcdc_layer1_show(fb_addr: usize) u16 {
        if (on_glcdc_layer1_show) |cb| return cb(@truncate(fb_addr));
        return 0;
    }

    pub fn ra8_glcdc_deinit() u16 {
        if (on_glcdc_deinit) |cb| return cb();
        return 0;
    }

    pub fn ra8_cache_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) u16 {
        if (on_cache_dcache_clean_by_addr) |cb| return cb(addr, size);
        return 0;
    }
};
