//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_drw_mve_blit (RA8FW-1525): clipped MVE-staged DRW band blitter.

const common = @import("../hal_common.zig");
const hw_cache = @import("../hw_cache.zig");
const drw = @import("../internal/drw.zig");
const mve = @import("../internal/drw_mve.zig");
const blit_mod = @import("../internal/drw_mve_blit.zig");

const tag = "DRW";

const ra8_cache_dcache_clean_by_addr = @import("cache.zig").ra8_cache_dcache_clean_by_addr;
inline fn ra8_drw_set_texture(_p0: ?*const drw.Texture) u16 {
    const target = @import("../drw.zig").ra8_drw_set_texture;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_drw_blit_textured_subrect(_p0: ?*const drw.Rect, _p1: u16, _p2: u16) u16 {
    const target = @import("../drw.zig").ra8_drw_blit_textured_subrect;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0), common.coerceArg(P[1].?, _p1), common.coerceArg(P[2].?, _p2)));
}
inline fn ra8_drw_wait_idle(_p0: u32) u16 {
    const target = @import("../drw.zig").ra8_drw_wait_idle;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return common.coerceRet(u16, target(common.coerceArg(P[0].?, _p0)));
}
inline fn ra8_drw_clear_texture() u16 {
    const target = @import("../drw.zig").ra8_drw_clear_texture;
    return common.coerceRet(u16, target());
}

const C = struct {
    pub fn dcacheClean(_: C, addr: ?*const anyopaque, size: u32) u16 {
        return ra8_cache_dcache_clean_by_addr(addr, size);
    }
    pub fn dcacheInvalidate(_: C, addr: ?*const anyopaque, size: u32) u16 {
        return hw_cache.dcacheInvalidateByAddr(addr, size);
    }
    pub fn dcacheCleanInvalidate(_: C, addr: ?*const anyopaque, size: u32) u16 {
        return hw_cache.dcacheCleanInvalidateByAddr(addr, size);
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
        return mve.convertRectToRgb565(struct {
            pub fn logError(_: @This(), msg: [:0]const u8) void {
                common.logError(tag, msg);
            }
        }{}, conv);
    }
    pub const logError = common.Log(tag).logError;
};

pub fn ra8_drw_mve_blit_band(blit: ?*const blit_mod.BandBlit) u16 {
    return blit_mod.blitBand(C{}, blit);
}
