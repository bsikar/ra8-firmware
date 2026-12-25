//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! 2D Drawing Engine (DRW / D/AVE 2D) geometry primitives, display-list
//! builder/runner, and performance counters (HUM Ch 62).

const drw = @import("drw.zig");

pub const ok: u16 = drw.ok;
pub const no_mem: u16 = 0x102;
pub const invalid_arg: u16 = drw.invalid_arg;
pub const invalid_state: u16 = 0x104;
pub const null_ptr: u16 = drw.null_ptr;

pub const subpixel_shift: u5 = 4;
pub const subpixel_unit: u32 = 16;
pub const colorize_copy_color1: u32 = 0x0000_0000;
pub const colorize_copy_color2: u32 = 0xFFFF_FFFF;

pub const control_lim1en: u32 = 1 << 0;
pub const control_lim2en: u32 = 1 << 1;
pub const control_lim3en: u32 = 1 << 2;
pub const control_lim4en: u32 = 1 << 3;
pub const control_union12: u32 = 1 << 17;
pub const control_triangle: u32 = control_lim1en | control_lim2en | control_lim3en;
pub const control_line_quad: u32 =
    control_lim1en | control_lim2en | control_lim3en | control_lim4en | control_union12;

pub const dlr_idx_control: u8 = 0;
pub const dlr_idx_color1: u8 = 25;
pub const dlr_idx_size: u8 = 30;
pub const dlr_idx_origin: u8 = 32;
pub const dlr_tag_one_index: u32 = 0x8080_8000;
pub const dlr_eol_byte: u32 = 0x0000_00FF;
pub const dlr_eol_arg_pos: u5 = 8;
pub const dlr_arg_wait: u32 = 2;
pub const dlr_arg_terminate: u32 = 3;

pub const dlist_entry_words: u32 = 2;
pub const dlist_special_words: u32 = 1;
pub const dlist_fill_words: u32 = 9;
pub const align_mask: usize = 0x0000_0003;
pub const perfev_max: u16 = 0x001F;
pub const perftrigger2_pos: u5 = 16;
pub const perfctr_1: u8 = 0;
pub const perfctr_2: u8 = 1;

pub const Line = extern struct {
    x0: i16,
    y0: i16,
    x1: i16,
    y1: i16,
    width_px: u16,
    color_argb8888: u32,
};

pub const Triangle = extern struct {
    x0: i16,
    y0: i16,
    x1: i16,
    y1: i16,
    x2: i16,
    y2: i16,
    color_argb8888: u32,
};

pub const Dlist = extern struct {
    buf: ?[*]align(1) u32,
    cap_words: u32,
    count: u32,
    overflow: bool,
    terminated: bool,
};

fn toSubpixel(px: i32) u32 {
    return @as(u32, @bitCast(px)) << subpixel_shift;
}

fn iabs(v: i32) i32 {
    return if (v < 0) -v else v;
}

fn programLineLimiters(regs: anytype, line: *const Line) void {
    const dx: i32 = @as(i32, line.x1) - @as(i32, line.x0);
    const dy: i32 = @as(i32, line.y1) - @as(i32, line.y0);
    const adx = iabs(dx);
    const ady = iabs(dy);

    regs.write32(drw.off_l1start, toSubpixel(line.x0));
    regs.write32(drw.off_l2start, toSubpixel(line.x0));
    regs.write32(drw.off_l3start, toSubpixel(line.y0));
    regs.write32(drw.off_l4start, toSubpixel(line.y0));

    regs.write32(drw.off_l1xadd, toSubpixel(adx));
    regs.write32(drw.off_l2xadd, toSubpixel(-adx));
    regs.write32(drw.off_l3xadd, toSubpixel(ady));
    regs.write32(drw.off_l4xadd, toSubpixel(-ady));

    regs.write32(drw.off_l1yadd, toSubpixel(ady));
    regs.write32(drw.off_l2yadd, toSubpixel(-ady));
    regs.write32(drw.off_l3yadd, toSubpixel(adx));
    regs.write32(drw.off_l4yadd, toSubpixel(-adx));

    const band = @as(u32, line.width_px) * subpixel_unit;
    regs.write32(drw.off_l1band, band);
    regs.write32(drw.off_l2band, band);
}

fn dlistPutReg(dl: *Dlist, idx: u8, val: u32) void {
    const buf = dl.buf.?;
    buf[dl.count] = dlr_tag_one_index | idx;
    buf[dl.count + 1] = val;
    dl.count += dlist_entry_words;
}

fn dlistPutSpecial(dl: *Dlist, arg: u32) void {
    const buf = dl.buf.?;
    buf[dl.count] = dlr_eol_byte | (arg << dlr_eol_arg_pos);
    dl.count += dlist_special_words;
}

pub fn fillRect(regs: anytype, ops: anytype, rect_opt: ?*const drw.Rect) u16 {
    const rect = rect_opt orelse {
        ops.logError("rect must not be nullptr");
        return null_ptr;
    };
    if (drw.rectBelowMin(drw.min_dim_px, rect.width_px, rect.height_px) or
        drw.rectAboveMax(drw.max_width_px, drw.max_height_px, rect.width_px, rect.height_px) or
        ops.rectOffSurface(rect))
    {
        return invalid_arg;
    }

    ops.color1Write(rect.color_argb8888);
    ops.programRectBbox(rect);
    regs.write32(drw.off_control, 0);
    regs.write32(drw.off_origin, ops.rectOrigin(rect));
    return ok;
}

pub fn blitTexturedSubrect(
    regs: anytype,
    ops: anytype,
    rect_opt: ?*const drw.Rect,
    src_x: u16,
    src_y: u16,
) u16 {
    const rect = rect_opt orelse {
        ops.logError("rect must not be nullptr");
        return null_ptr;
    };
    if (drw.rectBelowMin(drw.min_dim_px, rect.width_px, rect.height_px) or
        drw.rectAboveMax(drw.max_width_px, drw.max_height_px, rect.width_px, rect.height_px) or
        ops.rectOffSurface(rect))
    {
        return invalid_arg;
    }
    const texpitch = ops.texpitchPx();
    if (texpitch == 0) return invalid_state;
    if (src_x > drw.texmask_umask_max or src_y >= drw.max_height_px) {
        return invalid_arg;
    }

    ops.programRectBbox(rect);
    ops.color1Write(colorize_copy_color1);
    regs.write32(drw.off_color2, colorize_copy_color2);

    regs.write32(drw.off_lustart, @as(u32, src_x) * subpixel_unit);
    regs.write32(drw.off_luxadd, subpixel_unit);
    regs.write32(drw.off_luyadd, 0);

    regs.write32(drw.off_lvstarti, @as(u32, src_y) * texpitch);
    regs.write32(drw.off_lvstartf, 0);
    regs.write32(drw.off_lvxaddi, 0);
    regs.write32(drw.off_lvyaddi, texpitch);
    regs.write32(drw.off_lvyxaddf, 0);

    regs.write32(drw.off_cachectl, drw.cachectl_cflushtx);
    regs.write32(drw.off_control, 0);
    regs.write32(drw.off_origin, ops.rectOrigin(rect));
    return ok;
}

pub fn drawLine(regs: anytype, ops: anytype, line_opt: ?*const Line) u16 {
    const line = line_opt orelse {
        ops.logError("line must not be nullptr");
        return null_ptr;
    };
    if (line.width_px == 0 or line.width_px > drw.max_width_px) {
        return invalid_arg;
    }

    ops.color1Write(line.color_argb8888);

    const min_x: i32 = @min(line.x0, line.x1);
    const max_x: i32 = @max(line.x0, line.x1);
    const min_y: i32 = @min(line.y0, line.y1);
    const max_y: i32 = @max(line.y0, line.y1);
    const span_x: u32 = @as(u32, @intCast(max_x - min_x)) + @as(u32, line.width_px);
    const span_y: u32 = @as(u32, @intCast(max_y - min_y)) + @as(u32, line.width_px);

    regs.write32(drw.off_size, (span_y << drw.size_height_pos) | span_x);
    programLineLimiters(regs, line);
    regs.write32(drw.off_cachectl, drw.cachectl_all_en | drw.cachectl_cflushfx);
    regs.write32(drw.off_control, control_line_quad);
    regs.write32(drw.off_origin, ops.origin());
    return ok;
}

pub fn drawTriangle(regs: anytype, ops: anytype, tri_opt: ?*const Triangle) u16 {
    const tri = tri_opt orelse {
        ops.logError("tri must not be nullptr");
        return null_ptr;
    };

    ops.color1Write(tri.color_argb8888);

    const min_x: i32 = @min(tri.x0, @min(tri.x1, tri.x2));
    const max_x: i32 = @max(tri.x0, @max(tri.x1, tri.x2));
    const min_y: i32 = @min(tri.y0, @min(tri.y1, tri.y2));
    const max_y: i32 = @max(tri.y0, @max(tri.y1, tri.y2));
    const span_x: u32 = @intCast(max_x - min_x);
    const span_y: u32 = @intCast(max_y - min_y);

    regs.write32(drw.off_size, (span_y << drw.size_height_pos) | span_x);

    regs.write32(drw.off_l1start, toSubpixel(tri.x0));
    regs.write32(drw.off_l2start, toSubpixel(tri.x1));
    regs.write32(drw.off_l3start, toSubpixel(tri.x2));

    regs.write32(drw.off_l1xadd, toSubpixel(@as(i32, tri.y1) - @as(i32, tri.y0)));
    regs.write32(drw.off_l2xadd, toSubpixel(@as(i32, tri.y2) - @as(i32, tri.y1)));
    regs.write32(drw.off_l3xadd, toSubpixel(@as(i32, tri.y0) - @as(i32, tri.y2)));

    regs.write32(drw.off_l1yadd, toSubpixel(@as(i32, tri.x0) - @as(i32, tri.x1)));
    regs.write32(drw.off_l2yadd, toSubpixel(@as(i32, tri.x1) - @as(i32, tri.x2)));
    regs.write32(drw.off_l3yadd, toSubpixel(@as(i32, tri.x2) - @as(i32, tri.x0)));

    regs.write32(drw.off_cachectl, drw.cachectl_all_en | drw.cachectl_cflushfx);
    regs.write32(drw.off_control, control_triangle);
    regs.write32(drw.off_origin, ops.origin());
    return ok;
}

pub fn runDlist(regs: anytype, dlist_addr_opt: ?[*]align(1) const u32) u16 {
    const dlist_addr = dlist_addr_opt orelse return invalid_arg;
    const addr = @intFromPtr(dlist_addr);
    if ((addr & align_mask) != 0) return invalid_arg;

    const cur_cc = regs.read32(drw.off_cachectl);
    regs.write32(drw.off_cachectl, cur_cc | drw.cachectl_all_flush);
    regs.write32(drw.off_dliststart, @truncate(addr));
    return ok;
}

pub fn dlistBegin(ops: anytype, dl_opt: ?*Dlist, buf_opt: ?[*]align(1) u32, cap_words: u32) u16 {
    const dl = dl_opt orelse {
        ops.logError("dl must not be nullptr");
        return null_ptr;
    };
    const buf = buf_opt orelse {
        ops.logError("buf must not be nullptr");
        return null_ptr;
    };
    if ((@intFromPtr(buf) & align_mask) != 0) return invalid_arg;
    if (cap_words == 0) return invalid_arg;

    dl.buf = buf;
    dl.cap_words = cap_words;
    dl.count = 0;
    dl.overflow = false;
    dl.terminated = false;
    return ok;
}

pub fn dlistAddFill(ops: anytype, dl_opt: ?*Dlist, rect_opt: ?*const drw.Rect) u16 {
    const dl = dl_opt orelse {
        ops.logError("dl must not be nullptr");
        return null_ptr;
    };
    const rect = rect_opt orelse {
        ops.logError("rect must not be nullptr");
        return null_ptr;
    };
    if (drw.rectBelowMin(drw.min_dim_px, rect.width_px, rect.height_px) or
        drw.rectAboveMax(drw.max_width_px, drw.max_height_px, rect.width_px, rect.height_px) or
        ops.rectOffSurface(rect))
    {
        return invalid_arg;
    }
    if (dl.buf == null or dl.terminated) return invalid_state;
    if (dl.overflow or dl.count > dl.cap_words or (dl.cap_words - dl.count) < dlist_fill_words) {
        dl.overflow = true;
        return no_mem;
    }

    dlistPutReg(dl, dlr_idx_color1, rect.color_argb8888);
    dlistPutReg(
        dl,
        dlr_idx_size,
        (@as(u32, rect.height_px) << drw.size_height_pos) | @as(u32, rect.width_px),
    );
    dlistPutReg(dl, dlr_idx_control, 0);
    dlistPutReg(dl, dlr_idx_origin, ops.rectOrigin(rect));
    dlistPutSpecial(dl, dlr_arg_wait);
    return ok;
}

pub fn dlistEnd(ops: anytype, dl_opt: ?*Dlist) u16 {
    const dl = dl_opt orelse {
        ops.logError("dl must not be nullptr");
        return null_ptr;
    };
    if (dl.buf == null or dl.terminated) return invalid_state;
    if (dl.overflow) return invalid_arg;
    if (dl.count > dl.cap_words or (dl.cap_words - dl.count) < dlist_special_words) {
        dl.overflow = true;
        return no_mem;
    }
    dlistPutSpecial(dl, dlr_arg_terminate);
    dl.terminated = true;
    return ok;
}

pub fn dlistRun(regs: anytype, ops: anytype, dl_opt: ?*const Dlist) u16 {
    const dl = dl_opt orelse {
        ops.logError("dl must not be nullptr");
        return null_ptr;
    };
    if (dl.overflow or !dl.terminated or dl.count == 0) {
        return invalid_arg;
    }
    return runDlist(regs, dl.buf);
}

pub fn perfArm(regs: anytype, event_ctr1: u16, event_ctr2: u16) u16 {
    if (event_ctr1 > perfev_max or event_ctr2 > perfev_max) {
        return invalid_arg;
    }
    regs.write32(
        drw.off_perftrigger,
        (@as(u32, event_ctr2) << perftrigger2_pos) | @as(u32, event_ctr1),
    );
    regs.write32(drw.off_perfcount1, 0);
    regs.write32(drw.off_perfcount2, 0);
    return ok;
}

pub fn perfRead(regs: anytype, ops: anytype, id: u8, out_opt: ?*u32) u16 {
    const out = out_opt orelse {
        ops.logError("out must not be nullptr");
        return null_ptr;
    };
    if (id == perfctr_1) {
        out.* = regs.read32(drw.off_perfcount1);
        return ok;
    }
    if (id == perfctr_2) {
        out.* = regs.read32(drw.off_perfcount2);
        return ok;
    }
    return invalid_arg;
}

pub fn perfReset(regs: anytype, id: u8) u16 {
    if (id == perfctr_1) {
        regs.write32(drw.off_perfcount1, 0);
        return ok;
    }
    if (id == perfctr_2) {
        regs.write32(drw.off_perfcount2, 0);
        return ok;
    }
    return invalid_arg;
}

const std = @import("std");
const test_sut = @This();

const FakeRegs = struct {
    mem: [0x110 / 4]u32 = @splat(0),
    pub fn read32(self: *const FakeRegs, off: usize) u32 {
        return self.mem[off / 4];
    }
    pub fn write32(self: *FakeRegs, off: usize, value: u32) void {
        self.mem[off / 4] = value;
    }
};

const FakeOps = struct {
    fb_base: u32 = 0x6000_0000,
    pitch: u32 = 1024,
    texpitch: u32 = 64,
    last_color1: u32 = 0,
    errs: usize = 0,

    pub fn texpitchPx(self: *const FakeOps) u32 {
        return self.texpitch;
    }
    pub fn origin(self: *const FakeOps) u32 {
        return self.fb_base;
    }
    pub fn rectOrigin(self: *const FakeOps, r: anytype) u32 {
        return self.fb_base + (@as(u32, @intCast(r.y)) * self.pitch + @as(u32, @intCast(r.x))) * 4;
    }
    pub fn rectOffSurface(self: *const FakeOps, r: anytype) bool {
        if (r.x < 0 or r.y < 0) return true;
        return (@as(u32, @intCast(r.x)) + r.width_px) > self.pitch;
    }
    pub fn color1Write(self: *FakeOps, argb: u32) void {
        self.last_color1 = argb;
    }
    pub fn programRectBbox(_: *FakeOps, _: anytype) void {}
    pub fn logError(self: *FakeOps, _: [*:0]const u8) void {
        self.errs += 1;
    }
};

test "display list builder and perf counters" {
    var regs = FakeRegs{};
    var ops = FakeOps{};
    var buf: [16]u32 align(4) = undefined;
    var dl: test_sut.Dlist = undefined;

    try std.testing.expectEqual(test_sut.ok, test_sut.dlistBegin(&ops, &dl, &buf, buf.len));
    const rect = extern struct {
        x: i16 = 4,
        y: i16 = 2,
        width_px: u16 = 16,
        height_px: u16 = 8,
        color_argb8888: u32 = 0xFFAA_5500,
    }{};
    try std.testing.expectEqual(test_sut.ok, test_sut.dlistAddFill(&ops, &dl, @ptrCast(&rect)));
    try std.testing.expectEqual(@as(u32, 9), dl.count);
    try std.testing.expectEqual(test_sut.ok, test_sut.dlistEnd(&ops, &dl));
    try std.testing.expect(dl.terminated);
    try std.testing.expectEqual(test_sut.ok, test_sut.dlistRun(&regs, &ops, &dl));
    try std.testing.expectEqual(@as(u32, @truncate(@intFromPtr(&buf))), regs.read32(0x0C8));

    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.perfArm(&regs, 0x20, 0));
    try std.testing.expectEqual(test_sut.ok, test_sut.perfArm(&regs, 1, 2));
    try std.testing.expectEqual(@as(u32, (2 << 16) | 1), regs.read32(0x0D4));
}

test "dlistAddFill and dlistEnd guard null buf, terminated state, and u32 count overflow" {
    var ops = FakeOps{};
    var dl = test_sut.Dlist{ .buf = null, .cap_words = 32, .count = 0, .overflow = false, .terminated = false };
    const rect = extern struct {
        x: i16 = 0,
        y: i16 = 0,
        width_px: u16 = 4,
        height_px: u16 = 4,
        color_argb8888: u32 = 0,
    }{};
    try std.testing.expectEqual(test_sut.invalid_state, test_sut.dlistAddFill(&ops, &dl, @ptrCast(&rect)));
    try std.testing.expectEqual(test_sut.invalid_state, test_sut.dlistEnd(&ops, &dl));

    var buf: [16]u32 align(4) = undefined;
    dl = .{ .buf = &buf, .cap_words = std.math.maxInt(u32), .count = std.math.maxInt(u32) - 4, .overflow = false, .terminated = false };
    try std.testing.expectEqual(test_sut.no_mem, test_sut.dlistAddFill(&ops, &dl, @ptrCast(&rect)));
    try std.testing.expect(dl.overflow);

    try std.testing.expectEqual(test_sut.ok, test_sut.dlistBegin(&ops, &dl, &buf, buf.len));
    try std.testing.expectEqual(test_sut.ok, test_sut.dlistEnd(&ops, &dl));
    try std.testing.expectEqual(test_sut.invalid_state, test_sut.dlistAddFill(&ops, &dl, @ptrCast(&rect)));
    try std.testing.expectEqual(test_sut.invalid_state, test_sut.dlistEnd(&ops, &dl));
}
