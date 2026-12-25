//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_drw_mve_blit.c (RA8FW-1525): clipped MVE-staged DRW band blitter.

const common = @import("hal_common.zig");
const drw = @import("internal/drw.zig");
const mve = @import("internal/drw_mve.zig");
const blit_mod = @import("internal/drw_mve_blit.zig");

const tag = "DRW";

extern fn ra8_cache_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) u16;
extern fn ra8_cache_dcache_invalidate_by_addr(addr: ?*const anyopaque, size: u32) u16;
extern fn ra8_cache_dcache_clean_invalidate_by_addr(addr: ?*const anyopaque, size: u32) u16;
extern fn ra8_drw_set_texture(tex: ?*const drw.Texture) u16;
extern fn ra8_drw_blit_textured_subrect(rect: ?*const drw.Rect, src_x: u16, src_y: u16) u16;
extern fn ra8_drw_wait_idle(poll_budget: u32) u16;
extern fn ra8_drw_clear_texture() u16;
extern fn ra8_drw_mve_convert_rect_to_rgb565(conv: ?*const mve.RectConv) u16;

const C = struct {
    pub fn dcacheClean(_: C, addr: ?*const anyopaque, size: u32) u16 {
        return ra8_cache_dcache_clean_by_addr(addr, size);
    }
    pub fn dcacheInvalidate(_: C, addr: ?*const anyopaque, size: u32) u16 {
        return ra8_cache_dcache_invalidate_by_addr(addr, size);
    }
    pub fn dcacheCleanInvalidate(_: C, addr: ?*const anyopaque, size: u32) u16 {
        return ra8_cache_dcache_clean_invalidate_by_addr(addr, size);
    }
    pub fn drwSetTexture(_: C, tex: *const drw.Texture) u16 {
        return ra8_drw_set_texture(tex);
    }
    pub fn drwBlitTexturedSubrect(_: C, rect: *const drw.Rect, src_x: u16, src_y: u16) u16 {
        return ra8_drw_blit_textured_subrect(rect, src_x, src_y);
    }
    pub fn drwWaitIdle(_: C, budget: u32) u16 {
        return ra8_drw_wait_idle(budget);
    }
    pub fn drwClearTexture(_: C) u16 {
        return ra8_drw_clear_texture();
    }
    pub fn mveConvertRect(_: C, conv: *const mve.RectConv) u16 {
        return ra8_drw_mve_convert_rect_to_rgb565(conv);
    }
    pub fn logError(_: C, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
};

export fn ra8_drw_mve_blit_band(blit: ?*const blit_mod.BandBlit) u16 {
    return blit_mod.blitBand(C{}, blit);
}
