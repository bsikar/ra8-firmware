//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure VIN video input logic (HUM Ch 67) paired with vin.zig.

const mmio_bus = @import("mmio_bus.zig");
pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const invalid_state: u16 = 0x104;
pub const hw_timeout: u16 = 0x203;
pub const null_ptr: u16 = 0x504;

pub const base_addr: usize = 0x4034_7400;
pub const mstp_mipi_csi: u16 = (2 << 8) | 17;
pub const st_settle_reads: u8 = 10;
pub const stop_drain_max: u32 = 1024;
pub const lut_entries: u16 = 256;
pub const geom_max_dim: u16 = 4096;

pub const off_mc: usize = 0x000;
pub const off_ms: usize = 0x004;
pub const off_fc: usize = 0x008;
pub const off_slprc: usize = 0x00C;
pub const off_elprc: usize = 0x010;
pub const off_spprc: usize = 0x014;
const off_epprc: usize = 0x018;
pub const off_csi_ifmd: usize = 0x020;
pub const off_csifld: usize = 0x024;
const off_is: usize = 0x02C;
pub const off_mb1: usize = 0x030;
pub const off_mb2: usize = 0x034;
pub const off_mb3: usize = 0x038;
pub const off_lc: usize = 0x03C;
pub const off_ie: usize = 0x040;
pub const off_ints: usize = 0x044;
pub const off_si: usize = 0x048;
pub const off_mtcstop: usize = 0x054;
pub const off_dmr: usize = 0x058;
pub const off_uvaof: usize = 0x060;
pub const off_uds_ctrl: usize = 0x080;
pub const off_uds_scale: usize = 0x084;
pub const off_uds_pass_bwidth: usize = 0x090;
pub const off_uds_clip_size: usize = 0x0A4;
const off_lutp: usize = 0x100;
const off_lutd: usize = 0x104;
pub const off_yccr1: usize = 0x228;
pub const off_yccr2: usize = 0x22C;
pub const off_yccr3: usize = 0x230;
pub const off_cbccr1: usize = 0x234;
pub const off_cbccr2: usize = 0x238;
pub const off_cbccr3: usize = 0x23C;
pub const off_crccr1: usize = 0x240;
pub const off_crccr2: usize = 0x244;
pub const off_crccr3: usize = 0x248;
pub const off_csce1: usize = 0x300;
pub const off_csce2: usize = 0x304;
pub const off_csce3: usize = 0x308;
pub const off_csce4: usize = 0x30C;

pub const mc_me: u32 = 0x0000_0001;
pub const mc_bps: u32 = 0x0000_0002;
pub const mc_im: u32 = 0x0000_0018;
pub const mc_en: u32 = 0x0000_0040;
pub const mc_dc: u32 = 0x0000_C000;
pub const mc_inf: u32 = 0x0007_0000;
const mc_lute: u32 = 0x0010_0000;
pub const mc_st: u32 = 0x0040_0000;
pub const mc_dc2: u32 = 0x0100_0000;
pub const mc_yuv444: u32 = 0x0200_0000;
pub const mc_scle: u32 = 0x0400_0000;
pub const mc_clp: u32 = 0x3000_0000;

pub const fc_cc: u32 = 0x0000_0002;
const int_fme: u32 = 0x0000_0020;
pub const int_w1c_mask: u32 = 0x8000_8001;
pub const mtcstop_req: u32 = 0x0000_0001;
pub const mtcstop_outstand: u32 = 0x003F_0000;
pub const mb_align_mask: u32 = 0x0000_007F;

pub const EventFn = *const fn (ctx: ?*anyopaque, event_mask: u32) void;
pub const FrameFn = *const fn (ctx: ?*anyopaque, buf: ?*anyopaque, len: u32) void;

pub const Config = extern struct {
    input_fmt: u8 = 0,
    bypass_csc: bool = false,
    big_endian: bool = false,
    interlace_mode: u8 = 0,
    pixel_clip_mode: u8 = 0,
    image_stride_px: u16 = 0,
    framebuffer_addr_1: u32 = 0,
    framebuffer_addr_2: u32 = 0,
    framebuffer_addr_3: u32 = 0,
    interrupt_enable: u32 = 0,
    scanline_compare: u16 = 0,
};

pub const Preclip = extern struct {
    line_start: u16 = 0,
    line_end: u16 = 0,
    pixel_start: u16 = 0,
    pixel_end: u16 = 0,
};

pub const UdsScale = extern struct {
    v_mantissa: u8 = 0,
    v_fraction: u16 = 0,
    h_mantissa: u8 = 0,
    h_fraction: u16 = 0,
};

pub const UdsCtrl = extern struct {
    b_cb_nearest: bool = false,
    g_y_nearest: bool = false,
    r_cr_nearest: bool = false,
    multitap: bool = false,
    advanced_bl: bool = false,
    advanced_amd: bool = false,
};

pub const YcToRgb = extern struct {
    y_multiplier: u16 = 0,
    enable_round: bool = false,
    y_sub: u16 = 0,
    cbcr_sub: u16 = 0,
    cr_mul_lo: u16 = 0,
    cr_mul_hi: u16 = 0,
    cb_mul_lo: u16 = 0,
    cb_mul_hi: u16 = 0,
};

pub const RgbToYcChan = extern struct {
    r_coeff: u16 = 0,
    g_coeff: u16 = 0,
    b_coeff: u16 = 0,
    add_offset: u16 = 0,
    enable_hen: bool = false,
    shift_down: u8 = 0,
};

pub const DataMode = extern struct {
    conv_mode: u8 = 0,
    alpha_bit: bool = false,
    byte_swap: bool = false,
    extend_rgb: bool = false,
    yc_through: bool = false,
    y_mode: u8 = 0,
    alpha_byte: u8 = 0,
};

pub const CsiInput = extern struct {
    virtual_channel: u8 = 0,
    data_type: u8 = 0,
    zero_extend: bool = false,
};

pub const FieldDetect = extern struct {
    enable: bool = false,
    even_field_sel: bool = false,
    even_field_num: u8 = 0,
};

pub const ModuleStatus = extern struct {
    capture_active: bool = false,
    active_video: bool = false,
    even_field: bool = false,
    frame_buffer_id: u8 = 0,
    memory_active: bool = false,
    latest_frame_buffer: u8 = 0,
};

pub const State = struct {
    ev_fn: ?EventFn = null,
    ev_ctx: ?*anyopaque = null,
    frame_fn: ?FrameFn = null,
    frame_ctx: ?*anyopaque = null,
    frame_buf: ?*anyopaque = null,
    frame_len: u32 = 0,
};

pub fn composeMc(cfg: *const Config) u32 {
    var mc: u32 = 0;
    if (cfg.bypass_csc) mc |= mc_bps;
    if (cfg.big_endian) mc |= mc_en;
    mc |= (@as(u32, cfg.interlace_mode) << 3) & mc_im;
    mc |= (@as(u32, cfg.input_fmt) << 16) & mc_inf;
    mc |= (@as(u32, cfg.pixel_clip_mode) << 28) & mc_clp;
    return mc;
}

fn pulseSt(hw: anytype, mc_now: u32) void {
    hw.write32(off_mc, mc_now | mc_st);
    var i: u8 = 0;
    while (i < st_settle_reads) : (i += 1) {
        _ = hw.read32(off_mc);
    }
}

fn mcRmw(hw: anytype, clear_mask: u32, set_bits: u32) void {
    hw.write32(off_mc, (hw.read32(off_mc) & ~clear_mask) | set_bits);
}

pub fn init(hw: anytype, cfg_opt: ?*const Config) u16 {
    const cfg = cfg_opt orelse {
        hw.err("cfg must not be nullptr");
        return null_ptr;
    };
    if (cfg.image_stride_px == 0 or cfg.interlace_mode > 2 or cfg.pixel_clip_mode > 3) {
        return invalid_arg;
    }
    const mst_err = hw.mstpEnable(mstp_mipi_csi);
    if (mst_err != ok) {
        hw.errVal("vin_init: mstp enable", mst_err);
        return mst_err;
    }
    hw.write32(off_mc, composeMc(cfg));
    hw.write32(off_fc, 0);
    hw.write32(off_is, cfg.image_stride_px);
    hw.write32(off_mb1, cfg.framebuffer_addr_1);
    hw.write32(off_mb2, cfg.framebuffer_addr_2);
    hw.write32(off_mb3, cfg.framebuffer_addr_3);
    hw.write32(off_ie, cfg.interrupt_enable);
    hw.write32(off_si, cfg.scanline_compare);
    hw.write32(off_ints, int_w1c_mask);
    hw.infoVal("vin_init mb1", cfg.framebuffer_addr_1);
    return ok;
}

pub fn deinit(hw: anytype, st: *State) u16 {
    hw.write32(off_fc, 0);
    hw.write32(off_mc, 0);
    hw.write32(off_ie, 0);
    hw.write32(off_ints, int_w1c_mask);
    st.* = .{};
    return hw.mstpDisable(mstp_mipi_csi);
}

pub fn reset(hw: anytype) u16 {
    var mc_now = hw.read32(off_mc);
    mc_now &= ~mc_me;
    hw.write32(off_fc, 0);
    hw.write32(off_mc, mc_now);
    pulseSt(hw, mc_now);
    hw.info("vin_reset");
    return ok;
}

pub fn captureArm(hw: anytype, mode: u8) u16 {
    if (mode > 2) return invalid_arg;
    const mc_now = hw.read32(off_mc);
    const fc_now = hw.read32(off_fc);
    if ((mc_now & mc_me) != 0 or (fc_now & fc_cc) != 0) return invalid_state;
    pulseSt(hw, mc_now);
    hw.write32(off_mc, mc_now | mc_me);
    if (mode == 1 or mode == 2) hw.write32(off_fc, fc_cc);
    hw.infoVal("vin_capture_start mode", mode);
    return ok;
}

pub fn captureDisarm(hw: anytype) u16 {
    const mc_now = hw.read32(off_mc);
    if ((mc_now & mc_me) == 0) return invalid_state;
    hw.write32(off_fc, 0);
    hw.write32(off_mc, mc_now & ~mc_me);
    hw.write32(off_mtcstop, mtcstop_req);
    var err: u16 = hw_timeout;
    var i: u32 = 0;
    while (i < stop_drain_max) : (i += 1) {
        const cond = (hw.read32(off_mtcstop) & mtcstop_outstand) == 0;
        if (hw.waitEval(off_mtcstop, i, cond)) {
            err = ok;
            break;
        }
    }
    hw.info("vin_capture_stop");
    return err;
}

pub fn setPreclip(hw: anytype, win_opt: ?*const Preclip) u16 {
    const w = win_opt orelse {
        hw.err("preclip must not be nullptr");
        return null_ptr;
    };
    if (w.line_end < w.line_start or w.pixel_end < w.pixel_start) return invalid_arg;
    if (((w.line_end | w.line_start | w.pixel_end | w.pixel_start) & ~@as(u16, 0x0FFF)) != 0) {
        return invalid_arg;
    }
    hw.write32(off_slprc, w.line_start);
    hw.write32(off_elprc, w.line_end);
    hw.write32(off_spprc, w.pixel_start);
    hw.write32(off_epprc, w.pixel_end);
    return ok;
}

pub fn setUdsScale(hw: anytype, s_opt: ?*const UdsScale) u16 {
    const s = s_opt orelse {
        hw.err("scale must not be nullptr");
        return null_ptr;
    };
    if (s.v_mantissa > 0xF or s.h_mantissa > 0xF or s.v_fraction > 0xFFF or s.h_fraction > 0xFFF) {
        return invalid_arg;
    }
    const v = @as(u32, s.v_fraction) |
        (@as(u32, s.v_mantissa) << 12) |
        (@as(u32, s.h_fraction) << 16) |
        (@as(u32, s.h_mantissa) << 28);
    hw.write32(off_uds_scale, v);
    return ok;
}

pub fn setUdsPassband(hw: anytype, v_bw: u8, h_bw: u8) u16 {
    if (v_bw > 0x7F or h_bw > 0x7F) return invalid_arg;
    hw.write32(off_uds_pass_bwidth, @as(u32, v_bw) | (@as(u32, h_bw) << 16));
    return ok;
}

pub fn setUdsClip(hw: anytype, v_sz: u16, h_sz: u16) u16 {
    if (v_sz > 0xFFF or h_sz > 0xFFF) return invalid_arg;
    hw.write32(off_uds_clip_size, @as(u32, v_sz) | (@as(u32, h_sz) << 16));
    return ok;
}

pub fn setUdsCtrl(hw: anytype, c_opt: ?*const UdsCtrl) u16 {
    const c = c_opt orelse {
        hw.err("ctrl must not be nullptr");
        return null_ptr;
    };
    var v: u32 = 0;
    if (c.b_cb_nearest) v |= 0x0001_0000;
    if (c.g_y_nearest) v |= 0x0002_0000;
    if (c.r_cr_nearest) v |= 0x0004_0000;
    if (c.multitap) v |= 0x0010_0000;
    if (c.advanced_bl) v |= 0x1000_0000;
    if (c.advanced_amd) v |= 0x4000_0000;
    hw.write32(off_uds_ctrl, v);
    return ok;
}

pub fn lutProgram(hw: anytype, y_opt: ?[*]const u8, cb_opt: ?[*]const u8, cr_opt: ?[*]const u8, enable: bool) u16 {
    const y = y_opt orelse {
        hw.err("y_table must not be nullptr");
        return null_ptr;
    };
    const cb = cb_opt orelse y;
    const cr = cr_opt orelse y;
    var i: u16 = 0;
    while (i < lut_entries) : (i += 1) {
        const idx: u32 = i;
        hw.write32(off_lutp, (idx << 20) | (idx << 10) | idx);
        hw.write32(off_lutd, (@as(u32, y[i]) << 16) | (@as(u32, cb[i]) << 8) | @as(u32, cr[i]));
    }
    mcRmw(hw, mc_lute, if (enable) mc_lute else 0);
    return ok;
}

pub fn setYcToRgb(hw: anytype, c_opt: ?*const YcToRgb) u16 {
    const c = c_opt orelse {
        hw.err("coeffs must not be nullptr");
        return null_ptr;
    };
    const csce1 = (@as(u32, c.y_multiplier) & 0x3FFF) | (if (c.enable_round) @as(u32, 0x1_0000) else 0);
    hw.write32(off_csce1, csce1);
    hw.write32(off_csce2, (@as(u32, c.cbcr_sub) & 0xFFF) | ((@as(u32, c.y_sub) & 0xFFF) << 16));
    hw.write32(off_csce3, (@as(u32, c.cr_mul_lo) & 0x3FFF) | ((@as(u32, c.cr_mul_hi) & 0x3FFF) << 16));
    hw.write32(off_csce4, (@as(u32, c.cb_mul_lo) & 0x3FFF) | ((@as(u32, c.cb_mul_hi) & 0x3FFF) << 16));
    return ok;
}

pub fn setRgbToYc(hw: anytype, channel: u8, row_opt: ?*const RgbToYcChan) u16 {
    const row = row_opt orelse {
        hw.err("row must not be nullptr");
        return null_ptr;
    };
    if (channel > 2 or row.shift_down > 31) return invalid_arg;
    const base_off: usize = switch (channel) {
        0 => off_yccr1,
        1 => off_cbccr1,
        else => off_crccr1,
    };
    hw.write32(base_off, @as(u32, row.r_coeff) & 0x1FFF);
    hw.write32(base_off + 4, (@as(u32, row.g_coeff) & 0x1FFF) | ((@as(u32, row.b_coeff) & 0x1FFF) << 16));
    const s3 = (@as(u32, row.add_offset) & 0xFFF) |
        (if (row.enable_hen) @as(u32, 0x0080_0000) else 0) |
        (@as(u32, row.shift_down) << 24);
    hw.write32(base_off + 8, s3);
    return ok;
}

pub fn setDithering(hw: anytype, mode: u8, direction: bool) u16 {
    if (mode > 2) return invalid_arg;
    mcRmw(hw, mc_dc | mc_dc2, (@as(u32, mode) << 14) | (if (direction) mc_dc2 else 0));
    return ok;
}

pub fn setYuv444Mode(hw: anytype, mode: u8) u16 {
    if (mode > 1) return invalid_arg;
    mcRmw(hw, mc_yuv444, if (mode != 0) mc_yuv444 else 0);
    return ok;
}

pub fn setInterlaceMode(hw: anytype, mode: u8) u16 {
    if (mode > 2) return invalid_arg;
    mcRmw(hw, mc_im, @as(u32, mode) << 3);
    return ok;
}

pub fn setDataMode(hw: anytype, m_opt: ?*const DataMode) u16 {
    const m = m_opt orelse {
        hw.err("mode must not be nullptr");
        return null_ptr;
    };
    if (m.conv_mode > 2 or m.y_mode > 3) return invalid_arg;
    var v: u32 = @as(u32, m.conv_mode) & 3;
    if (m.alpha_bit) v |= 0x4;
    if (m.byte_swap) v |= 0x10;
    if (m.extend_rgb) v |= 0x100;
    if (m.yc_through) v |= 0x800;
    v |= @as(u32, m.y_mode) << 12;
    v |= @as(u32, m.alpha_byte) << 24;
    hw.write32(off_dmr, v);
    return ok;
}

pub fn setCsiInput(hw: anytype, in_opt: ?*const CsiInput) u16 {
    const in = in_opt orelse {
        hw.err("input must not be nullptr");
        return null_ptr;
    };
    if (in.virtual_channel > 0xF or in.data_type > 0x3F) return invalid_arg;
    var v: u32 = (@as(u32, in.virtual_channel)) | (@as(u32, in.data_type) << 8);
    if (in.zero_extend) v |= 0x0200_0000;
    hw.write32(off_csi_ifmd, v);
    return ok;
}

pub fn setFieldDetect(hw: anytype, d_opt: ?*const FieldDetect) u16 {
    const d = d_opt orelse {
        hw.err("detect must not be nullptr");
        return null_ptr;
    };
    if (d.even_field_num > 1) return invalid_arg;
    var v: u32 = 0;
    if (d.enable) v |= 0x0000_0001;
    if (d.even_field_sel) v |= 0x0000_0030;
    if (d.even_field_num != 0) v |= 0x0001_0000;
    hw.write32(off_csifld, v);
    return ok;
}

pub fn setFramebuffers(hw: anytype, mb1: u32, mb2: u32, mb3: u32) u16 {
    if (mb1 == 0 and mb2 == 0 and mb3 == 0) return invalid_arg;
    if (((mb1 | mb2 | mb3) & mb_align_mask) != 0) return invalid_arg;
    if (mb1 != 0) hw.write32(off_mb1, mb1);
    if (mb2 != 0) hw.write32(off_mb2, mb2);
    if (mb3 != 0) hw.write32(off_mb3, mb3);
    return ok;
}

pub fn getModuleStatus(hw: anytype, out_opt: ?*ModuleStatus) u16 {
    const out = out_opt orelse {
        hw.err("out_status must not be nullptr");
        return null_ptr;
    };
    const v = hw.read32(off_ms);
    out.* = .{
        .capture_active = (v & 0x01) != 0,
        .active_video = (v & 0x02) != 0,
        .even_field = (v & 0x04) != 0,
        .frame_buffer_id = @truncate((v >> 3) & 3),
        .memory_active = (v & 0x1_0000) != 0,
        .latest_frame_buffer = @truncate((v >> 19) & 3),
    };
    return ok;
}

pub fn dispatch(hw: anytype, st: *const State) void {
    const mask = hw.read32(off_ints);
    if (st.ev_fn) |f| f(st.ev_ctx, mask);
    if ((mask & int_fme) != 0) {
        if (st.frame_fn) |ff| ff(st.frame_ctx, st.frame_buf, st.frame_len);
    }
    hw.write32(off_ints, mask & int_w1c_mask);
}

pub fn captureStart(hw: anytype, st: *State, buf_opt: ?*anyopaque, w: u16, h: u16, fmt: u8) u16 {
    const buf = buf_opt orelse {
        hw.err("buf must not be nullptr");
        return null_ptr;
    };
    if (w == 0 or h == 0 or w > geom_max_dim or h > geom_max_dim) return invalid_arg;
    if ((@intFromPtr(buf) & mb_align_mask) != 0) return invalid_arg;
    hw.write32(off_mb1, @truncate(@intFromPtr(buf)));
    hw.write32(off_is, w);
    mcRmw(hw, mc_inf, (@as(u32, fmt) << 16) & mc_inf);
    const bpp: u32 = switch (fmt) {
        4 => 1,
        6 => 4,
        else => 2,
    };
    st.frame_buf = buf;
    st.frame_len = @as(u32, w) * @as(u32, h) * bpp;
    return captureArm(hw, 0);
}

pub fn setWindow(hw: anytype, x: u16, y: u16, w: u16, h: u16) u16 {
    if (w == 0 or h == 0) return invalid_arg;
    const pixel_end = @as(u32, x) + @as(u32, w) - 1;
    const line_end = @as(u32, y) + @as(u32, h) - 1;
    if (pixel_end > 0xFFF or line_end > 0xFFF) return invalid_arg;
    const win = Preclip{
        .line_start = y,
        .line_end = @intCast(line_end),
        .pixel_start = x,
        .pixel_end = @intCast(pixel_end),
    };
    return setPreclip(hw, &win);
}

const std = @import("std");
const vin = @This();

const FakeHw = struct {
    regs: [256]u32 = @splat(0),

    pub fn read32(self: *const FakeHw, off: usize) u32 {
        return self.regs[off / 4];
    }
    pub fn write32(self: *FakeHw, off: usize, val: u32) void {
        self.regs[off / 4] = val;
    }
    pub fn waitEval(_: *const FakeHw, _: usize, _: u32, cond: bool) bool {
        return cond;
    }
    pub const mstpEnable = mmio_bus.NoopOps.mstpEnable;
    pub const mstpDisable = mmio_bus.NoopOps.mstpDisable;
    pub const err = mmio_bus.NoopOps.err;
    pub const errVal = mmio_bus.NoopOps.errVal;
    pub const info = mmio_bus.NoopOps.info;
    pub const infoVal = mmio_bus.NoopOps.infoVal;
};

test "vin Config/ModuleStatus layouts, init, arm/disarm, window, csc/uds" {
    try std.testing.expectEqual(@as(usize, 28), @sizeOf(vin.Config));
    try std.testing.expectEqual(@as(usize, 6), @sizeOf(vin.ModuleStatus));

    var hw = FakeHw{};
    var st = vin.State{};
    const cfg = vin.Config{
        .input_fmt = 1,
        .bypass_csc = true,
        .big_endian = false,
        .interlace_mode = 0,
        .pixel_clip_mode = 3,
        .image_stride_px = 640,
        .framebuffer_addr_1 = 0x2000_0000,
        .framebuffer_addr_2 = 0,
        .framebuffer_addr_3 = 0,
        .interrupt_enable = vin.int_fme,
        .scanline_compare = 0,
    };

    try std.testing.expectEqual(vin.null_ptr, vin.init(&hw, null));
    try std.testing.expectEqual(vin.ok, vin.init(&hw, &cfg));
    try std.testing.expectEqual(@as(u32, 640), hw.read32(vin.off_is));

    try std.testing.expectEqual(vin.ok, vin.setWindow(&hw, 10, 20, 100, 50));
    try std.testing.expectEqual(@as(u32, 109), hw.read32(vin.off_epprc));

    var frame: [256]u8 align(128) = @splat(0);
    try std.testing.expectEqual(vin.ok, vin.captureStart(&hw, &st, &frame, 16, 16, 4));
    try std.testing.expectEqual(@as(u32, 256), st.frame_len);
    try std.testing.expectEqual(vin.ok, vin.captureDisarm(&hw));
    try std.testing.expectEqual(vin.invalid_state, vin.captureDisarm(&hw));
    var y: [256]u8 = undefined;
    var cb: [256]u8 = undefined;
    var cr: [256]u8 = undefined;
    for (0..256) |i| {
        y[i] = @intCast(i);
        cb[i] = @intCast(i ^ 0xA5);
        cr[i] = @intCast(i ^ 0x5A);
    }
    try std.testing.expectEqual(vin.ok, vin.lutProgram(&hw, &y, &cb, &cr, true));
    try std.testing.expectEqual((@as(u32, 255) << 20) | (@as(u32, 255) << 10) | 255, hw.read32(vin.off_lutp));
    try std.testing.expectEqual((@as(u32, 0xFF) << 16) | (@as(u32, 0x5A) << 8) | 0xA5, hw.read32(vin.off_lutd));
    try std.testing.expect((hw.read32(vin.off_mc) & vin.mc_lute) != 0);

    try std.testing.expectEqual(vin.ok, vin.deinit(&hw, &st));
}
