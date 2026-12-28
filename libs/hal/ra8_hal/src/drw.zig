//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_drw (RA8FW-1525): DRW lifecycle, IRQ, cache, surface/blend,
//! texture, CLUT, and internal geometry helpers shared with drw_draw.zig.

const options = @import("ra8_hal_options");
const common = @import("hal_common.zig");
const alias = @import("internal/periph_alias.zig");
const hw_gfx_pwr = @import("hw_lpm_graphics.zig");
const drw = @import("internal/drw.zig");
const draw = @import("internal/drw_draw.zig");

const tag = "DRW";
const base: usize = alias.of(drw.secure_base, options.periph_ns_alias);

var state: drw.State = .{};

const Mmio = common.FixedMmio(base);

const C = struct {
    pub fn lpmGraphicsPowerOn(_: C, timeout_iters: u32) u16 {
        return hw_gfx_pwr.powerOn(timeout_iters);
    }
    pub const mstpEnable = common.Log(tag).mstpEnable;
    pub const mstpDisable = common.Log(tag).mstpDisable;
    pub const logInfoVal = common.Log(tag).logInfoVal;
    pub const logWarn = common.Log(tag).logWarn;
    pub const logError = common.Log(tag).logError;
    pub const logErrorVal = common.Log(tag).logErrorVal;
};

export fn priv_ra8_drw_internal_rect_off_surface(rect: *const drw.Rect) bool {
    return state.rectOffSurface(rect);
}

export fn ra8_drw_init(cfg: ?*const drw.Config) u16 {
    return state.init(Mmio{}, C{}, cfg);
}

export fn ra8_drw_deinit() u16 {
    return state.deinit(Mmio{}, C{});
}

export fn ra8_drw_get_status(out_mask: ?*u32) u16 {
    return state.getStatus(Mmio{}, C{}, out_mask);
}

export fn ra8_drw_get_hwrevision(out: ?*u32) u16 {
    return state.getHwRevision(Mmio{}, C{}, out);
}

export fn ra8_drw_clear_status(mask: u32) u16 {
    return state.clearStatus(Mmio{}, mask);
}

export fn ra8_drw_set_irq_enables(enable_mask: u32) u16 {
    return state.setIrqEnables(Mmio{}, enable_mask);
}

export fn ra8_drw_attach_handler(fn_cb: ?drw.EventFn, ctx: ?*anyopaque) u16 {
    return state.attachHandler(fn_cb, ctx);
}

export fn ra8_drw_dispatch() void {
    state.dispatch(Mmio{});
}

export fn ra8_drw_wait_idle(poll_budget: u32) u16 {
    return state.waitIdle(Mmio{}, C{}, poll_budget);
}

export fn ra8_drw_enter_stop() u16 {
    return state.enterStop(Mmio{}, C{});
}

export fn ra8_drw_exit_stop() u16 {
    return state.exitStop(C{});
}

export fn ra8_drw_reset() u16 {
    return state.reset(Mmio{});
}

export fn ra8_drw_cache_flush(flush_fb: bool, flush_texture: bool) u16 {
    return state.cacheFlush(Mmio{}, C{}, flush_fb, flush_texture);
}

export fn ra8_drw_set_gradient(grad: ?*const drw.Gradient) u16 {
    return state.setGradient(Mmio{}, C{}, grad);
}

export fn ra8_drw_set_pattern(pattern_byte: u8) u16 {
    return state.setPattern(Mmio{}, pattern_byte);
}

export fn ra8_drw_set_pattern_enable(enable: bool, source_from_l5: bool) u16 {
    return state.setPatternEnable(Mmio{}, enable, source_from_l5);
}

export fn ra8_drw_set_blend(blend: ?*const drw.Blend) u16 {
    return state.setBlend(Mmio{}, C{}, blend);
}

export fn ra8_drw_set_color_key(key_rgb: u32, enable: bool) u16 {
    return state.setColorKey(Mmio{}, key_rgb, enable);
}

export fn ra8_drw_set_texture(tex: ?*const drw.Texture) u16 {
    return state.setTexture(Mmio{}, C{}, tex);
}

export fn ra8_drw_clear_texture() u16 {
    return state.clearTexture(Mmio{});
}

export fn ra8_drw_load_clut(start_index: u8, entries: ?[*]const u32, count: u32) u16 {
    return state.loadClut(Mmio{}, C{}, start_index, entries, count);
}

const DrawC = struct {
    pub fn texpitchPx(_: DrawC) u32 {
        return state.texpitch_px;
    }
    pub fn origin(_: DrawC) u32 {
        return state.origin;
    }
    pub fn rectOrigin(_: DrawC, rect: *const drw.Rect) u32 {
        return state.rectOrigin(rect);
    }
    pub fn rectOffSurface(_: DrawC, rect: *const drw.Rect) bool {
        return state.rectOffSurface(rect);
    }
    pub fn color1Write(_: DrawC, argb8888: u32) void {
        state.color1Write(Mmio{}, argb8888);
    }
    pub fn programRectBbox(_: DrawC, rect: *const drw.Rect) void {
        drw.programRectBbox(Mmio{}, rect);
    }
    pub const logError = common.Log(tag).logError;
};

export fn ra8_drw_fill_rect(rect: ?*const drw.Rect) u16 {
    return draw.fillRect(Mmio{}, DrawC{}, rect);
}

export fn ra8_drw_blit_textured_subrect(rect: ?*const drw.Rect, src_x: u16, src_y: u16) u16 {
    return draw.blitTexturedSubrect(Mmio{}, DrawC{}, rect, src_x, src_y);
}

export fn ra8_drw_blit_textured_rect(rect: ?*const drw.Rect) u16 {
    return draw.blitTexturedSubrect(Mmio{}, DrawC{}, rect, 0, 0);
}

export fn ra8_drw_draw_line(line: ?*const draw.Line) u16 {
    return draw.drawLine(Mmio{}, DrawC{}, line);
}

export fn ra8_drw_draw_triangle(tri: ?*const draw.Triangle) u16 {
    return draw.drawTriangle(Mmio{}, DrawC{}, tri);
}

export fn ra8_drw_run_dlist(dlist_addr: ?[*]align(1) const u32) u16 {
    return draw.runDlist(Mmio{}, dlist_addr);
}

export fn ra8_drw_dlist_begin(dl: ?*draw.Dlist, buf: ?[*]align(1) u32, cap_words: u32) u16 {
    return draw.dlistBegin(DrawC{}, dl, buf, cap_words);
}

export fn ra8_drw_dlist_add_fill(dl: ?*draw.Dlist, rect: ?*const drw.Rect) u16 {
    return draw.dlistAddFill(DrawC{}, dl, rect);
}

export fn ra8_drw_dlist_end(dl: ?*draw.Dlist) u16 {
    return draw.dlistEnd(DrawC{}, dl);
}

export fn ra8_drw_dlist_run(dl: ?*const draw.Dlist) u16 {
    return draw.dlistRun(Mmio{}, DrawC{}, dl);
}

export fn ra8_drw_perf_arm(event_ctr1: u16, event_ctr2: u16) u16 {
    return draw.perfArm(Mmio{}, event_ctr1, event_ctr2);
}

export fn ra8_drw_perf_read(id: u8, out: ?*u32) u16 {
    return draw.perfRead(Mmio{}, DrawC{}, id, out);
}

export fn ra8_drw_perf_reset(id: u8) u16 {
    return draw.perfReset(Mmio{}, id);
}
