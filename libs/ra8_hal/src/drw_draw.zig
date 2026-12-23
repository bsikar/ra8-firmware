//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_drw_draw.c (RA8FW-1525): drawing primitives, display list
//! builder/runner, and performance counters.

const options = @import("ra8_hal_options");
const common = @import("hal_common.zig");
const alias = @import("internal/periph_alias.zig");
const drw = @import("internal/drw.zig");
const draw = @import("internal/drw_draw.zig");

const tag = "DRW";
const base: usize = alias.of(drw.secure_base, options.periph_ns_alias);

extern fn priv_ra8_drw_internal_texpitch_px() u32;
extern fn priv_ra8_drw_internal_origin() u32;
extern fn priv_ra8_drw_internal_rect_origin(rect: *const drw.Rect) u32;
extern fn priv_ra8_drw_internal_rect_off_surface(rect: *const drw.Rect) bool;
extern fn priv_ra8_drw_internal_color1_write(argb8888: u32) void;
fn priv_program_rect_bbox(rect: *const drw.Rect) void {
    drw.programRectBbox(Mmio{}, rect);
}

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
    pub fn texpitchPx(_: C) u32 {
        return priv_ra8_drw_internal_texpitch_px();
    }
    pub fn origin(_: C) u32 {
        return priv_ra8_drw_internal_origin();
    }
    pub fn rectOrigin(_: C, rect: *const drw.Rect) u32 {
        return priv_ra8_drw_internal_rect_origin(rect);
    }
    pub fn rectOffSurface(_: C, rect: *const drw.Rect) bool {
        return priv_ra8_drw_internal_rect_off_surface(rect);
    }
    pub fn color1Write(_: C, argb8888: u32) void {
        priv_ra8_drw_internal_color1_write(argb8888);
    }
    pub fn programRectBbox(_: C, rect: *const drw.Rect) void {
        priv_program_rect_bbox(rect);
    }
    pub fn logError(_: C, msg: [*:0]const u8) void {
        common.ra8_log_emit_error(tag, msg);
    }
};

export fn ra8_drw_fill_rect(rect: ?*const drw.Rect) u16 {
    return draw.fillRect(Mmio{}, C{}, rect);
}

export fn ra8_drw_blit_textured_subrect(rect: ?*const drw.Rect, src_x: u16, src_y: u16) u16 {
    return draw.blitTexturedSubrect(Mmio{}, C{}, rect, src_x, src_y);
}

export fn ra8_drw_blit_textured_rect(rect: ?*const drw.Rect) u16 {
    return draw.blitTexturedSubrect(Mmio{}, C{}, rect, 0, 0);
}

export fn ra8_drw_draw_line(line: ?*const draw.Line) u16 {
    return draw.drawLine(Mmio{}, C{}, line);
}

export fn ra8_drw_draw_triangle(tri: ?*const draw.Triangle) u16 {
    return draw.drawTriangle(Mmio{}, C{}, tri);
}

export fn ra8_drw_run_dlist(dlist_addr: ?[*]align(1) const u32) u16 {
    return draw.runDlist(Mmio{}, dlist_addr);
}

export fn ra8_drw_dlist_begin(dl: ?*draw.Dlist, buf: ?[*]align(1) u32, cap_words: u32) u16 {
    return draw.dlistBegin(C{}, dl, buf, cap_words);
}

export fn ra8_drw_dlist_add_fill(dl: ?*draw.Dlist, rect: ?*const drw.Rect) u16 {
    return draw.dlistAddFill(C{}, dl, rect);
}

export fn ra8_drw_dlist_end(dl: ?*draw.Dlist) u16 {
    return draw.dlistEnd(C{}, dl);
}

export fn ra8_drw_dlist_run(dl: ?*const draw.Dlist) u16 {
    return draw.dlistRun(Mmio{}, C{}, dl);
}

export fn ra8_drw_perf_arm(event_ctr1: u16, event_ctr2: u16) u16 {
    return draw.perfArm(Mmio{}, event_ctr1, event_ctr2);
}

export fn ra8_drw_perf_read(id: u8, out: ?*u32) u16 {
    return draw.perfRead(Mmio{}, C{}, id, out);
}

export fn ra8_drw_perf_reset(id: u8) u16 {
    return draw.perfReset(Mmio{}, id);
}
