//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! 2D Drawing Engine (DRW / D/AVE 2D) core state, lifecycle, IRQ, cache,
//! surface/blend, and texture configuration (HUM Ch 62). Pure register
//! sequences and state machine; hardware MMIO, power/clock gates, and logging
//! are injected through `regs` and `ops` for host unit testing.

const mmio_bus = @import("mmio_bus.zig");
pub const secure_base: usize = 0x4044_4000;

pub const off_control: usize = 0x000;
pub const off_status: usize = 0x000;
pub const off_control2: usize = 0x004;
pub const off_hwrevision: usize = 0x004;
pub const off_l1start: usize = 0x010;
pub const off_l2start: usize = 0x014;
pub const off_l3start: usize = 0x018;
pub const off_l4start: usize = 0x01C;
pub const off_l1xadd: usize = 0x028;
pub const off_l2xadd: usize = 0x02C;
pub const off_l3xadd: usize = 0x030;
pub const off_l4xadd: usize = 0x034;
pub const off_l1yadd: usize = 0x040;
pub const off_l2yadd: usize = 0x044;
pub const off_l3yadd: usize = 0x048;
pub const off_l4yadd: usize = 0x04C;
pub const off_l1band: usize = 0x058;
pub const off_l2band: usize = 0x05C;
pub const off_color1: usize = 0x064;
pub const off_color2: usize = 0x068;
pub const off_pattern: usize = 0x074;
pub const off_size: usize = 0x078;
const off_pitch: usize = 0x07C;
pub const off_origin: usize = 0x080;
pub const off_lustart: usize = 0x090;
pub const off_luxadd: usize = 0x094;
pub const off_luyadd: usize = 0x098;
pub const off_lvstarti: usize = 0x09C;
pub const off_lvstartf: usize = 0x0A0;
pub const off_lvxaddi: usize = 0x0A4;
pub const off_lvyaddi: usize = 0x0A8;
pub const off_lvyxaddf: usize = 0x0AC;
pub const off_texpitch: usize = 0x0B4;
pub const off_texmask: usize = 0x0B8;
pub const off_texorigin: usize = 0x0BC;
pub const off_irqctl: usize = 0x0C0;
pub const off_cachectl: usize = 0x0C4;
pub const off_dliststart: usize = 0x0C8;
pub const off_perfcount1: usize = 0x0CC;
pub const off_perfcount2: usize = 0x0D0;
pub const off_perftrigger: usize = 0x0D4;
pub const off_texcladdr: usize = 0x0DC;
pub const off_texcldata: usize = 0x0E0;
pub const off_texcloffset: usize = 0x0E4;
pub const off_colkey: usize = 0x0E8;
const off_dbwer: usize = 0x100;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const hw_timeout: u16 = 0x203;
pub const null_ptr: u16 = 0x504;

pub const mstp_drw: u16 = (2 << 8) | 6;
pub const lpm_pd_timeout_default: u32 = 100_000;

const status_busyenum: u32 = 1 << 0;
pub const status_busywrite: u32 = 1 << 1;
pub const status_dlistactive: u32 = 1 << 3;
pub const status_busy_mask: u32 = status_busyenum | status_busywrite | status_dlistactive;

pub const irqctl_enumirqclr: u32 = 1 << 2;
pub const irqctl_dlistirqclr: u32 = 1 << 3;
pub const irqctl_busirqclr: u32 = 1 << 5;
pub const irqctl_all_clr: u32 = irqctl_enumirqclr | irqctl_dlistirqclr | irqctl_busirqclr;

pub const cachectl_cenablefx: u32 = 1 << 0;
pub const cachectl_cflushfx: u32 = 1 << 1;
pub const cachectl_cenabletx: u32 = 1 << 2;
pub const cachectl_cflushtx: u32 = 1 << 3;
pub const cachectl_all_en: u32 = cachectl_cenablefx | cachectl_cenabletx;
pub const cachectl_all_flush: u32 = cachectl_cflushfx | cachectl_cflushtx;

const dbwer_bwe: u32 = 1 << 2;

pub const control2_patternenable: u32 = 1 << 0;
pub const control2_textureenable: u32 = 1 << 1;
pub const control2_patternsourcel5: u32 = 1 << 2;
pub const control2_useacb: u32 = 1 << 3;
pub const control2_readformath_pos: u5 = 4;
pub const control2_readformath_mask: u32 = 3 << 4;
pub const control2_bsfa: u32 = 1 << 6;
pub const control2_bdfa: u32 = 1 << 7;
pub const control2_writeformat2_bit: u32 = 1 << 8;
pub const control2_bsf: u32 = 1 << 9;
pub const control2_bdf: u32 = 1 << 10;
pub const control2_bsi: u32 = 1 << 11;
pub const control2_bdi: u32 = 1 << 12;
pub const control2_bc2: u32 = 1 << 13;
pub const control2_textureclampx: u32 = 1 << 14;
pub const control2_textureclampy: u32 = 1 << 15;
pub const control2_texturefilterx: u32 = 1 << 16;
pub const control2_texturefiltery: u32 = 1 << 17;
pub const control2_readformatl_pos: u5 = 18;
pub const control2_readformatl_mask: u32 = 3 << 18;
pub const control2_writeformat_pos: u5 = 20;
pub const control2_writealpha_pos: u5 = 22;
pub const control2_rleenable: u32 = 1 << 24;
pub const control2_clutenable: u32 = 1 << 25;
pub const control2_colkeyenable: u32 = 1 << 26;
pub const control2_clutformat_565: u32 = 1 << 27;
pub const control2_bsia: u32 = 1 << 28;
pub const control2_bdia: u32 = 1 << 29;
pub const control2_rlepixel_pos: u5 = 30;
pub const control2_rlepixel_mask: u32 = 3 << 30;

pub const size_height_pos: u5 = 16;
pub const color_a_pos: u5 = 24;

pub const max_width_px: u16 = 1024;
pub const max_height_px: u16 = 1024;
pub const max_texpitch_tx: u16 = 2048;
pub const min_dim_px: u16 = 1;

pub const writefmt_a8: u8 = 0;
pub const writefmt_rgb565: u8 = 1;
const writefmt_argb8888: u8 = 2;
pub const writefmt_argb4444: u8 = 3;
pub const writealpha_pixel_cov: u32 = 1;

pub const bytes_px_8bpp: u32 = 1;
pub const bytes_px_16bpp: u32 = 2;
pub const bytes_px_32bpp: u32 = 4;

pub const texmask_umask_mask: u32 = 0x0000_07FF;
pub const texmask_umask_max: u16 = 2047;
pub const texmask_vmask_pos: u5 = 11;
pub const texmask_vmask_mask: u32 = 0x001F_FFFF;
pub const texmask_vmask_max: u32 = 0x001F_FFFF;

pub const byte_mask: u32 = 0x00FF;
pub const clut_max: u32 = 256;
pub const color_alpha_mask: u32 = 0x00FF_FFFF;

pub const Config = extern struct {
    framebuffer_addr: usize = 0,
    pitch_px: u16 = 0,
    format: u8 = 0,
    enable_caches: bool = false,
    enable_buffered_writes: bool = false,
};

pub const Rect = extern struct {
    x: i16 = 0,
    y: i16 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    color_argb8888: u32 = 0,
};

pub const Blend = extern struct {
    use_alpha_channel: bool = false,
    src_factor: bool = false,
    dst_factor: bool = false,
    src_invert: bool = false,
    dst_invert: bool = false,
    src_factor_alpha: bool = false,
    dst_factor_alpha: bool = false,
    src_invert_alpha: bool = false,
    dst_invert_alpha: bool = false,
    use_color2_dst: bool = false,
    global_alpha: u8 = 0,
};

pub const Texture = extern struct {
    base_addr: usize = 0,
    pitch_px: u16 = 0,
    u_mask: u16 = 0,
    v_mask: u32 = 0,
    format: u8 = 0,
    clamp_x: bool = false,
    clamp_y: bool = false,
    filter_x: bool = false,
    filter_y: bool = false,
    enable_clut: bool = false,
    clut_565: bool = false,
    enable_color_key: bool = false,
    color_key_rgb: u32 = 0,
    enable_rle: bool = false,
    rle_pixel_width: u8 = 0,
    clut_offset: u8 = 0,
};

pub const Gradient = extern struct {
    color1_argb8888: u32 = 0,
    color2_argb8888: u32 = 0,
};

pub const EventFn = *const fn (?*anyopaque, u32) void;

pub fn rectBelowMin(min_dim: u16, width: u16, height: u16) bool {
    return (width < min_dim) or (height < min_dim);
}

pub fn rectAboveMax(max_w: u16, max_h: u16, width: u16, height: u16) bool {
    return (width > max_w) or (height > max_h);
}

fn packWriteFormat(fmt: u8) u32 {
    const code: u32 = fmt;
    var bits: u32 = (code & 0x3) << control2_writeformat_pos;
    if ((code & 0x4) != 0) {
        bits |= control2_writeformat2_bit;
    }
    return bits;
}

fn packReadFormat(fmt: u8) u32 {
    const code: u32 = fmt;
    const lo: u32 = (code & 0x3) << control2_readformatl_pos;
    const hi: u32 = ((code >> 2) & 0x3) << control2_readformath_pos;
    return lo | hi;
}

fn bytesPerPx(fmt: u8) u32 {
    if (fmt == writefmt_a8) return bytes_px_8bpp;
    if (fmt == writefmt_argb8888) return bytes_px_32bpp;
    return bytes_px_16bpp;
}

fn packSurfaceDefaults(fmt: u8) u32 {
    return packWriteFormat(fmt) |
        (writealpha_pixel_cov << control2_writealpha_pos) |
        control2_bdi;
}

fn packBlendBits(blend: *const Blend) u32 {
    var set_bits: u32 = 0;
    if (blend.use_alpha_channel) set_bits |= control2_useacb;
    if (blend.src_factor) set_bits |= control2_bsf;
    if (blend.dst_factor) set_bits |= control2_bdf;
    if (blend.src_invert) set_bits |= control2_bsi;
    if (blend.dst_invert) set_bits |= control2_bdi;
    if (blend.src_factor_alpha) set_bits |= control2_bsfa;
    if (blend.dst_factor_alpha) set_bits |= control2_bdfa;
    if (blend.src_invert_alpha) set_bits |= control2_bsia;
    if (blend.dst_invert_alpha) set_bits |= control2_bdia;
    if (blend.use_color2_dst) set_bits |= control2_bc2;
    return set_bits;
}

fn packTextureBits(tex: *const Texture) u32 {
    var set_bits: u32 = control2_textureenable | packReadFormat(tex.format);
    if (tex.clamp_x) set_bits |= control2_textureclampx;
    if (tex.clamp_y) set_bits |= control2_textureclampy;
    if (tex.filter_x) set_bits |= control2_texturefilterx;
    if (tex.filter_y) set_bits |= control2_texturefiltery;
    if (tex.enable_clut) set_bits |= control2_clutenable;
    if (tex.clut_565) set_bits |= control2_clutformat_565;
    if (tex.enable_color_key) set_bits |= control2_colkeyenable;
    if (tex.enable_rle) set_bits |= control2_rleenable;
    set_bits |= (@as(u32, tex.rle_pixel_width) & 0x3) << control2_rlepixel_pos;
    return set_bits;
}

pub fn programRectBbox(regs: anytype, rect: *const Rect) void {
    regs.write32(
        off_size,
        (@as(u32, rect.height_px) << size_height_pos) | @as(u32, rect.width_px),
    );
    regs.write32(off_l1start, 0);
    regs.write32(off_l2start, 0);
    regs.write32(off_l3start, 0);
    regs.write32(off_l4start, 0);
    regs.write32(off_l1xadd, 0);
    regs.write32(off_l2xadd, 0);
    regs.write32(off_l3xadd, 0);
    regs.write32(off_l4xadd, 0);
    regs.write32(off_l1yadd, 0);
    regs.write32(off_l2yadd, 0);
    regs.write32(off_l3yadd, 0);
    regs.write32(off_l4yadd, 0);
}

pub const State = struct {
    fn_cb: ?EventFn = null,
    ctx: ?*anyopaque = null,
    origin: u32 = 0,
    control2: u32 = 0,
    color1: u32 = 0,
    pitch_px: u32 = 0,
    texpitch_px: u32 = 0,
    bytes_px: u32 = 0,

    fn control2Rmw(self: *State, regs: anytype, clear_mask: u32, set_mask: u32) u32 {
        const nxt: u32 = (self.control2 & ~clear_mask) | set_mask;
        regs.write32(off_control2, nxt);
        self.control2 = nxt;
        return nxt;
    }

    pub fn color1Write(self: *State, regs: anytype, argb8888: u32) void {
        regs.write32(off_color1, argb8888);
        self.color1 = argb8888;
    }

    pub fn rectOrigin(self: *const State, rect: *const Rect) u32 {
        const x: u32 = @bitCast(@as(i32, rect.x));
        const y: u32 = @bitCast(@as(i32, rect.y));
        const off: u32 = ((y *% self.pitch_px) +% x) *% self.bytes_px;
        return self.origin +% off;
    }

    pub fn rectOffSurface(self: *const State, rect: *const Rect) bool {
        if (rect.x < 0 or rect.y < 0) return true;
        const right: u32 = @as(u32, @intCast(rect.x)) + @as(u32, rect.width_px);
        return right > self.pitch_px;
    }

    pub fn init(self: *State, regs: anytype, ops: anytype, cfg_opt: ?*const Config) u16 {
        const cfg = cfg_opt orelse {
            ops.logError("cfg must not be nullptr");
            return null_ptr;
        };

        const pd_err = ops.lpmGraphicsPowerOn(lpm_pd_timeout_default);
        if (pd_err != ok) {
            ops.logError("drw_init: graphics power");
            ops.logErrorVal("Error", pd_err);
            return pd_err;
        }

        const mst_err = ops.mstpEnable(mstp_drw);
        if (mst_err != ok) {
            ops.logError("drw_init: mstp enable");
            ops.logErrorVal("Error", mst_err);
            return mst_err;
        }

        regs.write32(off_irqctl, irqctl_all_clr);

        self.origin = @truncate(cfg.framebuffer_addr);
        self.pitch_px = cfg.pitch_px;
        self.bytes_px = bytesPerPx(cfg.format);

        regs.write32(off_pitch, cfg.pitch_px);

        self.control2 = packSurfaceDefaults(cfg.format);
        regs.write32(off_control2, self.control2);
        self.color1 = 0;
        self.texpitch_px = 0;

        regs.write32(off_cachectl, if (cfg.enable_caches) cachectl_all_en else 0);
        regs.write32(off_dbwer, if (cfg.enable_buffered_writes) dbwer_bwe else 0);

        ops.logInfoVal("drw_init fb", @truncate(cfg.framebuffer_addr));
        return ok;
    }

    pub fn deinit(self: *State, regs: anytype, ops: anytype) u16 {
        regs.write32(off_irqctl, irqctl_all_clr);
        regs.write32(off_cachectl, 0);
        regs.write32(off_dbwer, 0);

        self.fn_cb = null;
        self.ctx = null;
        self.origin = 0;
        self.pitch_px = 0;
        self.texpitch_px = 0;
        self.bytes_px = 0;
        self.control2 = 0;
        self.color1 = 0;
        return ops.mstpDisable(mstp_drw);
    }

    pub fn getStatus(_: *const State, regs: anytype, ops: anytype, out_mask_opt: ?*u32) u16 {
        const out_mask = out_mask_opt orelse {
            ops.logError("out_mask must not be nullptr");
            return null_ptr;
        };
        out_mask.* = regs.read32(off_status);
        return ok;
    }

    pub fn getHwRevision(_: *const State, regs: anytype, ops: anytype, out_opt: ?*u32) u16 {
        const out = out_opt orelse {
            ops.logError("out must not be nullptr");
            return null_ptr;
        };
        out.* = regs.read32(off_hwrevision);
        return ok;
    }

    pub fn clearStatus(_: *const State, regs: anytype, mask: u32) u16 {
        regs.write32(off_irqctl, mask);
        return ok;
    }

    pub fn setIrqEnables(_: *const State, regs: anytype, enable_mask: u32) u16 {
        regs.write32(off_irqctl, enable_mask | irqctl_all_clr);
        return ok;
    }

    pub fn attachHandler(self: *State, fn_cb: ?EventFn, ctx: ?*anyopaque) u16 {
        self.ctx = ctx;
        self.fn_cb = fn_cb;
        return ok;
    }

    pub fn dispatch(self: *const State, regs: anytype) void {
        const status = regs.read32(off_status);
        regs.write32(off_irqctl, irqctl_all_clr);
        const fn_cb = self.fn_cb;
        const ctx = self.ctx;
        if (fn_cb) |cb| {
            cb(ctx, status);
        }
    }

    pub fn waitIdle(_: *const State, regs: anytype, ops: anytype, poll_budget: u32) u16 {
        if (poll_budget == 0) return invalid_arg;
        for (0..poll_budget) |_| {
            const s = regs.read32(off_status);
            if ((s & status_busy_mask) == 0) return ok;
        }
        ops.logError("drw_wait_idle: timeout");
        return hw_timeout;
    }

    pub fn enterStop(_: *const State, regs: anytype, ops: anytype) u16 {
        regs.write32(off_irqctl, irqctl_all_clr);
        return ops.mstpDisable(mstp_drw);
    }

    pub fn exitStop(_: *const State, ops: anytype) u16 {
        return ops.mstpEnable(mstp_drw);
    }

    pub fn reset(_: *const State, regs: anytype) u16 {
        regs.write32(off_irqctl, irqctl_all_clr);
        const cur_cc = regs.read32(off_cachectl);
        regs.write32(off_cachectl, cur_cc | cachectl_all_flush);
        regs.write32(off_perfcount1, 0);
        regs.write32(off_perfcount2, 0);
        return ok;
    }

    pub fn cacheFlush(_: *const State, regs: anytype, ops: anytype, flush_fb: bool, flush_texture: bool) u16 {
        if (!flush_fb and !flush_texture) {
            ops.logWarn("cache_flush: nothing to flush");
            return ok;
        }
        var nxt = regs.read32(off_cachectl);
        if (flush_fb) nxt |= cachectl_cflushfx;
        if (flush_texture) nxt |= cachectl_cflushtx;
        regs.write32(off_cachectl, nxt);
        return ok;
    }

    pub fn setGradient(self: *State, regs: anytype, ops: anytype, grad_opt: ?*const Gradient) u16 {
        const grad = grad_opt orelse {
            ops.logError("grad must not be nullptr");
            return null_ptr;
        };
        self.color1Write(regs, grad.color1_argb8888);
        regs.write32(off_color2, grad.color2_argb8888);
        return ok;
    }

    pub fn setPattern(_: *const State, regs: anytype, pattern_byte: u8) u16 {
        regs.write32(off_pattern, @as(u32, pattern_byte) & byte_mask);
        return ok;
    }

    pub fn setPatternEnable(self: *State, regs: anytype, enable: bool, source_from_l5: bool) u16 {
        var set_bits: u32 = 0;
        if (enable) set_bits |= control2_patternenable;
        if (source_from_l5) set_bits |= control2_patternsourcel5;
        const clr_mask = control2_patternenable | control2_patternsourcel5;
        _ = self.control2Rmw(regs, clr_mask, set_bits);
        return ok;
    }

    pub fn setBlend(self: *State, regs: anytype, ops: anytype, blend_opt: ?*const Blend) u16 {
        const blend = blend_opt orelse {
            ops.logError("blend must not be nullptr");
            return null_ptr;
        };
        const set_bits = packBlendBits(blend);
        const clr_mask = control2_useacb | control2_bsf | control2_bdf |
            control2_bsi | control2_bdi | control2_bsfa |
            control2_bdfa | control2_bsia | control2_bdia |
            control2_bc2;
        _ = self.control2Rmw(regs, clr_mask, set_bits);

        const new_color1 = (self.color1 & color_alpha_mask) |
            (@as(u32, blend.global_alpha) << color_a_pos);
        self.color1Write(regs, new_color1);
        return ok;
    }

    pub fn setColorKey(self: *State, regs: anytype, key_rgb: u32, enable: bool) u16 {
        regs.write32(off_colkey, key_rgb & color_alpha_mask);
        const set_bits: u32 = if (enable) control2_colkeyenable else 0;
        _ = self.control2Rmw(regs, control2_colkeyenable, set_bits);
        return ok;
    }

    pub fn setTexture(self: *State, regs: anytype, ops: anytype, tex_opt: ?*const Texture) u16 {
        const tex = tex_opt orelse {
            ops.logError("tex must not be nullptr");
            return null_ptr;
        };
        if (tex.pitch_px == 0 or
            tex.pitch_px > max_texpitch_tx or
            tex.u_mask > texmask_umask_max or
            tex.v_mask > texmask_vmask_max)
        {
            return invalid_arg;
        }

        regs.write32(off_texorigin, @truncate(tex.base_addr));
        regs.write32(off_texpitch, tex.pitch_px);

        const tex_umask = @as(u32, tex.u_mask) & texmask_umask_mask;
        const tex_vmask = (tex.v_mask & texmask_vmask_mask) << texmask_vmask_pos;
        regs.write32(off_texmask, tex_vmask | tex_umask);
        regs.write32(off_texcloffset, @as(u32, tex.clut_offset) & byte_mask);

        const set_bits = packTextureBits(tex);
        const clr_mask = control2_textureenable | control2_textureclampx |
            control2_textureclampy | control2_texturefilterx |
            control2_texturefiltery | control2_clutenable |
            control2_clutformat_565 | control2_colkeyenable |
            control2_rleenable | control2_rlepixel_mask |
            control2_readformatl_mask | control2_readformath_mask;
        _ = self.control2Rmw(regs, clr_mask, set_bits);

        if (tex.enable_color_key) {
            regs.write32(off_colkey, tex.color_key_rgb & color_alpha_mask);
        }
        self.texpitch_px = tex.pitch_px;
        return ok;
    }

    pub fn clearTexture(self: *State, regs: anytype) u16 {
        const clr_mask = control2_textureenable | control2_rleenable |
            control2_clutenable | control2_colkeyenable |
            control2_rlepixel_mask;
        _ = self.control2Rmw(regs, clr_mask, 0);
        self.texpitch_px = 0;
        return ok;
    }

    pub fn loadClut(
        _: *const State,
        regs: anytype,
        ops: anytype,
        start_index: u8,
        entries_opt: ?[*]const u32,
        count: u32,
    ) u16 {
        const entries = entries_opt orelse {
            ops.logError("entries must not be nullptr");
            return null_ptr;
        };
        if (count == 0) return invalid_arg;
        const end = @as(u64, start_index) + @as(u64, count);
        if (end > clut_max) return invalid_arg;

        regs.write32(off_texcladdr, start_index);
        for (0..count) |i| {
            regs.write32(off_texcldata, entries[i]);
        }
        return ok;
    }
};

const std = @import("std");
const drw = @This();

const FakeRegs = mmio_bus.WordBank(0x110 / 4);

const FakeOps = struct {
    pd_rc: u16 = drw.ok,
    mstp_rc: u16 = drw.ok,
    errs: usize = 0,
    warns: usize = 0,
    infos: usize = 0,
    pub fn lpmGraphicsPowerOn(self: *FakeOps, _: u32) u16 {
        return self.pd_rc;
    }
    pub fn mstpEnable(self: *FakeOps, _: u16) u16 {
        return self.mstp_rc;
    }
    pub fn mstpDisable(self: *FakeOps, _: u16) u16 {
        return self.mstp_rc;
    }
    pub fn logInfoVal(self: *FakeOps, _: [:0]const u8, _: u32) void {
        self.infos += 1;
    }
    pub fn logWarn(self: *FakeOps, _: [:0]const u8) void {
        self.warns += 1;
    }
    pub fn logError(self: *FakeOps, _: [:0]const u8) void {
        self.errs += 1;
    }
    pub fn logErrorVal(self: *FakeOps, _: [:0]const u8, _: u32) void {
        self.errs += 1;
    }
};

test "init, deinit, blend, texture, and clut sequence" {
    var regs = FakeRegs{};
    var ops = FakeOps{};
    var st = drw.State{};

    try std.testing.expectEqual(drw.null_ptr, st.init(&regs, &ops, null));
    try std.testing.expectEqual(@as(usize, 1), ops.errs);

    const cfg = drw.Config{
        .framebuffer_addr = 0x6000_0000,
        .pitch_px = 1024,
        .format = drw.writefmt_argb8888,
        .enable_caches = true,
        .enable_buffered_writes = true,
    };
    try std.testing.expectEqual(drw.ok, st.init(&regs, &ops, &cfg));
    try std.testing.expectEqual(@as(u32, 0), regs.read32(drw.off_origin));
    try std.testing.expectEqual(@as(u32, 1024), regs.read32(drw.off_pitch));
    try std.testing.expectEqual(drw.cachectl_all_en, regs.read32(drw.off_cachectl));
    try std.testing.expectEqual(drw.dbwer_bwe, regs.read32(drw.off_dbwer));

    const grad = drw.Gradient{ .color1_argb8888 = 0xFF11_2233, .color2_argb8888 = 0x8044_5566 };
    try std.testing.expectEqual(drw.ok, st.setGradient(&regs, &ops, &grad));
    try std.testing.expectEqual(@as(u32, 0xFF11_2233), regs.read32(drw.off_color1));

    const blend = drw.Blend{
        .use_alpha_channel = true,
        .src_factor = true,
        .dst_factor = true,
        .src_invert = false,
        .dst_invert = false,
        .src_factor_alpha = true,
        .dst_factor_alpha = true,
        .src_invert_alpha = false,
        .dst_invert_alpha = true,
        .use_color2_dst = true,
        .global_alpha = 0x80,
    };
    try std.testing.expectEqual(drw.ok, st.setBlend(&regs, &ops, &blend));
    try std.testing.expectEqual(@as(u32, 0x8011_2233), regs.read32(drw.off_color1));

    const clut = [_]u32{ 0x11, 0x22 };
    try std.testing.expectEqual(drw.invalid_arg, st.loadClut(&regs, &ops, 255, &clut, 2));
    try std.testing.expectEqual(drw.ok, st.loadClut(&regs, &ops, 0, &clut, 2));

    regs.write32(drw.off_status, drw.status_busyenum);
    try std.testing.expectEqual(drw.hw_timeout, st.waitIdle(&regs, &ops, 2));
    regs.write32(drw.off_status, 0);
    try std.testing.expectEqual(drw.ok, st.waitIdle(&regs, &ops, 2));
    try std.testing.expectEqual(drw.invalid_arg, st.waitIdle(&regs, &ops, 0));

    try std.testing.expectEqual(drw.ok, st.deinit(&regs, &ops));
    try std.testing.expectEqual(@as(u32, 0), st.origin);
}
