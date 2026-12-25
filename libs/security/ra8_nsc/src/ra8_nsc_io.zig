//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneers for timer, analog, CRC, display, audio, and Ethernet I/O drivers.

const std = @import("std");
const nsc_options = @import("nsc_options");
const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const GlcdcFbState = struct {
    width_px: u16 = 0,
    height_px: u16 = 0,
    bpp: u8 = 0,
    ready: bool = false,
};

var s_glcdc_fb: GlcdcFbState = .{};

fn glcdcFormatBpp(fmt: u8) u8 {
    // Matches `libs/hal/ra8_hal/src/regs/glcdc.zig` k_ra8_glcdc_fmt_* encoding.
    return switch (fmt) {
        0x0, 0x1 => 4, // ARGB8888, RGB888
        0x2, 0x3, 0x4 => 2, // RGB565, ARGB1555, ARGB4444
        0x5, 0x6, 0x7 => 1, // CLUT8/4/1
        else => 0,
    };
}

fn glcdcFbSpanBytes(w: u16, h: u16, bpp: u8) ?u32 {
    const bytes: u64 = @as(u64, w) * @as(u64, h) * @as(u64, bpp);
    if (bytes == 0 or bytes > std.math.maxInt(u32)) return null;
    return @truncate(bytes);
}

const s_tag: [*:0]const u8 = "NSCIO";

inline fn nullErr(msg: [*:0]const u8) abi.Err {
    abi.ra8_log_emit_error(s_tag, msg);
    return abi.k_ra8_err_null_ptr;
}

const hal_abi = @import("ra8_hal").abi;
fn ra8_gpt_init(channel: u8, cfg: *const abi.GptCfg) abi.Err {
    return hal_abi.ra8_gpt_init(channel, @ptrCast(cfg));
}
fn ra8_gpt_read(channel: u8, out: *u32) abi.Err {
    return hal_abi.ra8_gpt_read(channel, out);
}
const ra8_adc_init = hal_abi.ra8_adc_init;
const ra8_adc_read_channel = hal_abi.ra8_adc_read_channel;
const ra8_dac_b_init = hal_abi.ra8_dac_b_init;
const ra8_dac_b_write = hal_abi.ra8_dac_b_write;
const ra8_acmphs_init = hal_abi.ra8_acmphs_init;
const ra8_acmphs_read_output = hal_abi.ra8_acmphs_read_output;
const ra8_crc_init = hal_abi.ra8_crc_init;
const ra8_crc_compute = hal_abi.ra8_crc_compute;
fn ra8_glcdc_init(cfg: *const abi.GlcdcConfig) abi.Err {
    return hal_abi.ra8_glcdc_init(cfg);
}
const ra8_glcdc_set_background_color = hal_abi.ra8_glcdc_set_background_color;
const ra8_glcdc_start = hal_abi.ra8_glcdc_start;
const ra8_glcdc_layer1_show = hal_abi.ra8_glcdc_layer1_show;
const ra8_glcdc_deinit = hal_abi.ra8_glcdc_deinit;
const ra8_sdramc_init = hal_abi.ra8_sdramc_init;
const ra8_cache_dcache_clean_by_addr = hal_abi.ra8_cache_dcache_clean_by_addr;
const ra8_pdm_init = hal_abi.ra8_pdm_init;
const ra8_eth_init = hal_abi.ra8_eth_init;

fn gptInit(channel: u8, cfg: ?*const abi.GptCfg) callconv(.c) abi.Err {
    const cfg_ptr = cfg orelse return nullErr("gpt_init: cfg");
    if (!cmse.nsRangeR(cfg_ptr, @sizeOf(abi.GptCfg))) return abi.k_ra8_err_invalid_arg;
    const local_cfg = cfg_ptr.*;
    return ra8_gpt_init(channel, &local_cfg);
}

fn gptRead(channel: u8, out: ?*u32) callconv(.c) abi.Err {
    const out_ptr = out orelse return nullErr("gpt_read: out");
    if (!cmse.nsRangeRW(out_ptr, @sizeOf(u32))) return abi.k_ra8_err_invalid_arg;
    var local_val: u32 = 0;
    const err = ra8_gpt_read(channel, &local_val);
    if (err != abi.k_ra8_ok) return err;
    out_ptr.* = local_val;
    return abi.k_ra8_ok;
}

fn adcInit() callconv(.c) abi.Err {
    return ra8_adc_init();
}

fn adcReadChannel(channel: u8, out_raw: ?*u16) callconv(.c) abi.Err {
    const out_ptr = out_raw orelse return nullErr("adc_read: out_raw");
    if (!cmse.nsRangeRW(out_ptr, @sizeOf(u16))) return abi.k_ra8_err_invalid_arg;
    var local_raw: u16 = 0;
    const err = ra8_adc_read_channel(channel, &local_raw);
    if (err != abi.k_ra8_ok) return err;
    out_ptr.* = local_raw;
    return abi.k_ra8_ok;
}

fn dacBInit() callconv(.c) abi.Err {
    return ra8_dac_b_init();
}

fn dacBWrite(channel: u8, value: u16) callconv(.c) abi.Err {
    return ra8_dac_b_write(channel, value);
}

fn acmphsInit() callconv(.c) abi.Err {
    return ra8_acmphs_init();
}

fn acmphsReadOutput(channel: u8, out: ?*u8) callconv(.c) abi.Err {
    const out_ptr = out orelse return nullErr("acmphs_read: out");
    if (!cmse.nsRangeRW(out_ptr, @sizeOf(u8))) return abi.k_ra8_err_invalid_arg;
    var local_val: u8 = 0;
    const err = ra8_acmphs_read_output(channel, &local_val);
    if (err != abi.k_ra8_ok) return err;
    out_ptr.* = local_val;
    return abi.k_ra8_ok;
}

fn crcInit(poly: u8) callconv(.c) abi.Err {
    return ra8_crc_init(poly);
}

fn crcCompute(data: ?[*]const u8, len: u32, out_crc: ?*u32) callconv(.c) abi.Err {
    const data_ptr = data orelse return nullErr("crc_compute: data");
    const out_ptr = out_crc orelse return nullErr("crc_compute: out_crc");
    if (!cmse.nsRangeR(data_ptr, len)) return abi.k_ra8_err_invalid_arg;
    if (!cmse.nsRangeRW(out_ptr, @sizeOf(u32))) return abi.k_ra8_err_invalid_arg;
    var local_crc: u32 = 0;
    const err = ra8_crc_compute(data_ptr, len, &local_crc);
    if (err != abi.k_ra8_ok) return err;
    out_ptr.* = local_crc;
    return abi.k_ra8_ok;
}

fn glcdcInit(cfg: ?*const abi.GlcdcConfig) callconv(.c) abi.Err {
    const cfg_ptr = cfg orelse return nullErr("glcdc_init: cfg");
    if (!cmse.nsRangeR(cfg_ptr, @sizeOf(abi.GlcdcConfig))) return abi.k_ra8_err_invalid_arg;
    // Copy onto Secure stack before validating/forwarding (eliminates NS TOCTOU).
    const local_cfg = cfg_ptr.*;
    const bpp = glcdcFormatBpp(local_cfg.format);
    if (bpp == 0) return abi.k_ra8_err_invalid_arg;
    if (local_cfg.framebuffer_addr != 0 and local_cfg.width_px > 0 and local_cfg.height_px > 0) {
        const fb_bytes = glcdcFbSpanBytes(local_cfg.width_px, local_cfg.height_px, bpp) orelse {
            return abi.k_ra8_err_invalid_arg;
        };
        if (!cmse.nsRangeRW(@ptrFromInt(local_cfg.framebuffer_addr), fb_bytes)) {
            return abi.k_ra8_err_invalid_arg;
        }
    }
    const err = ra8_glcdc_init(&local_cfg);
    if (err != abi.k_ra8_ok) {
        s_glcdc_fb = .{};
        return err;
    }
    s_glcdc_fb = .{
        .width_px = local_cfg.width_px,
        .height_px = local_cfg.height_px,
        .bpp = bpp,
        .ready = (local_cfg.width_px > 0 and local_cfg.height_px > 0),
    };
    return abi.k_ra8_ok;
}

fn glcdcSetBackgroundColor(argb: u32) callconv(.c) abi.Err {
    return ra8_glcdc_set_background_color(argb);
}

fn glcdcStart(enable: bool) callconv(.c) abi.Err {
    return ra8_glcdc_start(enable);
}

fn glcdcLayer1Show(fb_addr: usize) callconv(.c) abi.Err {
    if (fb_addr == 0) return abi.k_ra8_err_null_ptr;
    if (!s_glcdc_fb.ready) return abi.k_ra8_err_not_initialized;
    const fb_bytes = glcdcFbSpanBytes(s_glcdc_fb.width_px, s_glcdc_fb.height_px, s_glcdc_fb.bpp) orelse {
        return abi.k_ra8_err_invalid_arg;
    };
    if (!cmse.nsRangeR(@ptrFromInt(fb_addr), fb_bytes)) return abi.k_ra8_err_invalid_arg;
    return ra8_glcdc_layer1_show(fb_addr);
}

fn glcdcDeinit() callconv(.c) abi.Err {
    s_glcdc_fb = .{};
    return ra8_glcdc_deinit();
}

fn sdramcInit() callconv(.c) abi.Err {
    return ra8_sdramc_init();
}

fn dcacheCleanByAddr(addr: ?*const anyopaque, size: u32) callconv(.c) abi.Err {
    const addr_ptr = addr orelse return nullErr("dcache_clean: addr");
    if (size == 0) return abi.k_ra8_ok;
    if (!cmse.nsRangeR(addr_ptr, size)) return abi.k_ra8_err_invalid_arg;
    return ra8_cache_dcache_clean_by_addr(addr_ptr, size);
}

fn pdmInit() callconv(.c) abi.Err {
    return ra8_pdm_init();
}

fn ethInit() callconv(.c) abi.Err {
    return ra8_eth_init();
}

comptime {
    cmse.exportVeneer("ra8_nsc_glcdc_init", &glcdcInit, .u16_err);
    cmse.exportVeneer("ra8_nsc_glcdc_set_background_color", &glcdcSetBackgroundColor, .u16_err);
    cmse.exportVeneer("ra8_nsc_glcdc_start", &glcdcStart, .u16_err);
    cmse.exportVeneer("ra8_nsc_glcdc_layer1_show", &glcdcLayer1Show, .u16_err);
    cmse.exportVeneer("ra8_nsc_glcdc_deinit", &glcdcDeinit, .u16_err);
    cmse.exportVeneer("ra8_nsc_sdramc_init", &sdramcInit, .u16_err);
    cmse.exportVeneer("ra8_nsc_dcache_clean_by_addr", &dcacheCleanByAddr, .u16_err);
    if (nsc_options.full_nsc_surface) {
        cmse.exportVeneer("ra8_nsc_gpt_init", &gptInit, .u16_err);
        cmse.exportVeneer("ra8_nsc_gpt_read", &gptRead, .u16_err);
        cmse.exportVeneer("ra8_nsc_adc_init", &adcInit, .u16_err);
        cmse.exportVeneer("ra8_nsc_adc_read_channel", &adcReadChannel, .u16_err);
        cmse.exportVeneer("ra8_nsc_dac_b_init", &dacBInit, .u16_err);
        cmse.exportVeneer("ra8_nsc_dac_b_write", &dacBWrite, .u16_err);
        cmse.exportVeneer("ra8_nsc_acmphs_init", &acmphsInit, .u16_err);
        cmse.exportVeneer("ra8_nsc_acmphs_read_output", &acmphsReadOutput, .u16_err);
        cmse.exportVeneer("ra8_nsc_crc_init", &crcInit, .u16_err);
        cmse.exportVeneer("ra8_nsc_crc_compute", &crcCompute, .u16_err);
        cmse.exportVeneer("ra8_nsc_pdm_init", &pdmInit, .u16_err);
        cmse.exportVeneer("ra8_nsc_eth_init", &ethInit, .u16_err);
    }
}
