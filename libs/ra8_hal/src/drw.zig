//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_drw.c (RA8FW-1525): DRW lifecycle, IRQ, cache, surface/blend,
//! texture, CLUT, and internal geometry helpers shared with drw_draw.zig.

const options = @import("ra8_hal_options");
const common = @import("hal_common.zig");
const alias = @import("internal/periph_alias.zig");
const drw = @import("internal/drw.zig");

const tag = "DRW";
const base: usize = alias.of(drw.secure_base, options.periph_ns_alias);

extern fn ra8_lpm_graphics_power_on(timeout_iters: u32) u16;
extern fn ra8_mstp_enable(id: u16) u16;
extern fn ra8_mstp_disable(id: u16) u16;

var state: drw.State = .{};

const Mmio = struct {
    fn reg(off: usize) *volatile u32 {
        return @ptrFromInt(base + off);
    }
    pub fn read32(_: Mmio, off: usize) u32 {
        return reg(off).*;
    }
    pub fn write32(_: Mmio, off: usize, value: u32) void {
        reg(off).* = value;
    }
};

const C = struct {
    pub fn lpmGraphicsPowerOn(_: C, timeout_iters: u32) u16 {
        return ra8_lpm_graphics_power_on(timeout_iters);
    }
    pub fn mstpEnable(_: C, id: u16) u16 {
        return ra8_mstp_enable(id);
    }
    pub fn mstpDisable(_: C, id: u16) u16 {
        return ra8_mstp_disable(id);
    }
    pub fn logInfoVal(_: C, msg: [*:0]const u8, v: u32) void {
        common.ra8_log_emit_info_val(tag, msg, v);
    }
    pub fn logWarn(_: C, msg: [*:0]const u8) void {
        common.ra8_log_emit_warn(tag, msg);
    }
    pub fn logError(_: C, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
    pub fn logErrorVal(_: C, msg: [*:0]const u8, v: u32) void {
        common.ra8_log_emit_error_val(tag, msg, v);
    }
};

export fn priv_ra8_drw_internal_rect_below_min(min_dim: u16, width: u16, height: u16) bool {
    return drw.rectBelowMin(min_dim, width, height);
}

export fn priv_ra8_drw_internal_rect_above_max(max_w: u16, max_h: u16, width: u16, height: u16) bool {
    return drw.rectAboveMax(max_w, max_h, width, height);
}

export fn priv_ra8_drw_internal_texpitch_px() u32 {
    return state.texpitch_px;
}

export fn priv_ra8_drw_internal_origin() u32 {
    return state.origin;
}

export fn priv_ra8_drw_internal_rect_origin(rect: *const drw.Rect) u32 {
    return state.rectOrigin(rect);
}

export fn priv_ra8_drw_internal_rect_off_surface(rect: *const drw.Rect) bool {
    return state.rectOffSurface(rect);
}

export fn priv_ra8_drw_internal_color1_write(argb8888: u32) void {
    state.color1Write(Mmio{}, argb8888);
}

export fn priv_program_rect_bbox(rect: *const drw.Rect) void {
    drw.programRectBbox(Mmio{}, rect);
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
