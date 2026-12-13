//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneers for timer, analog, CRC, display, audio, and Ethernet I/O drivers.

const abi = @import("internal/abi.zig");
const cmse = @import("internal/cmse.zig");

const s_tag: [*:0]const u8 = "NSCIO";

extern fn ra8_gpt_init(channel: u8, cfg: *const abi.GptCfg) callconv(.c) abi.Err;
extern fn ra8_gpt_read(channel: u8, out: *u32) callconv(.c) abi.Err;
extern fn ra8_adc_init() callconv(.c) abi.Err;
extern fn ra8_adc_read_channel(channel: u8, out_raw: *u16) callconv(.c) abi.Err;
extern fn ra8_dac_b_init() callconv(.c) abi.Err;
extern fn ra8_dac_b_write(channel: u8, value: u16) callconv(.c) abi.Err;
extern fn ra8_acmphs_init() callconv(.c) abi.Err;
extern fn ra8_acmphs_read_output(channel: u8, out: *u8) callconv(.c) abi.Err;
extern fn ra8_crc_init(poly: u8) callconv(.c) abi.Err;
extern fn ra8_crc_compute(data: [*]const u8, len: u32, out_crc: *u32) callconv(.c) abi.Err;
extern fn ra8_glcdc_init(cfg: *const abi.GlcdcConfig) callconv(.c) abi.Err;
extern fn ra8_glcdc_set_background_color(argb: u32) callconv(.c) abi.Err;
extern fn ra8_glcdc_start(enable: bool) callconv(.c) abi.Err;
extern fn ra8_glcdc_layer1_show(fb_addr: usize) callconv(.c) abi.Err;
extern fn ra8_glcdc_deinit() callconv(.c) abi.Err;
extern fn ra8_sdramc_init() callconv(.c) abi.Err;
extern fn ra8_cache_dcache_clean_by_addr(addr: ?*const anyopaque, size: u32) callconv(.c) abi.Err;
extern fn ra8_pdm_init() callconv(.c) abi.Err;
extern fn ra8_eth_init() callconv(.c) abi.Err;

fn gptInit(channel: u8, cfg: ?*const abi.GptCfg) callconv(.c) abi.Err {
    if (abi.checkNullPtr(cfg, s_tag, "gpt_init: cfg")) |err| return err;
    if (!cmse.nsRangeR(cfg, @sizeOf(abi.GptCfg))) return abi.k_ra8_err_invalid_arg;
    return ra8_gpt_init(channel, cfg.?);
}

fn gptRead(channel: u8, out: ?*u32) callconv(.c) abi.Err {
    if (abi.checkNullPtr(out, s_tag, "gpt_read: out")) |err| return err;
    if (!cmse.nsRangeRW(out, @sizeOf(u32))) return abi.k_ra8_err_invalid_arg;
    return ra8_gpt_read(channel, out.?);
}

fn adcInit() callconv(.c) abi.Err {
    return ra8_adc_init();
}

fn adcReadChannel(channel: u8, out_raw: ?*u16) callconv(.c) abi.Err {
    if (abi.checkNullPtr(out_raw, s_tag, "adc_read: out_raw")) |err| return err;
    if (!cmse.nsRangeRW(out_raw, @sizeOf(u16))) return abi.k_ra8_err_invalid_arg;
    return ra8_adc_read_channel(channel, out_raw.?);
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
    if (abi.checkNullPtr(out, s_tag, "acmphs_read: out")) |err| return err;
    if (!cmse.nsRangeRW(out, @sizeOf(u8))) return abi.k_ra8_err_invalid_arg;
    return ra8_acmphs_read_output(channel, out.?);
}

fn crcInit(poly: u8) callconv(.c) abi.Err {
    return ra8_crc_init(poly);
}

fn crcCompute(data: ?[*]const u8, len: u32, out_crc: ?*u32) callconv(.c) abi.Err {
    if (abi.checkNullPtr(data, s_tag, "crc_compute: data")) |err| return err;
    if (abi.checkNullPtr(out_crc, s_tag, "crc_compute: out_crc")) |err| return err;
    if (!cmse.nsRangeR(data, len)) return abi.k_ra8_err_invalid_arg;
    if (!cmse.nsRangeRW(out_crc, @sizeOf(u32))) return abi.k_ra8_err_invalid_arg;
    return ra8_crc_compute(data.?, len, out_crc.?);
}

fn glcdcInit(cfg: ?*const abi.GlcdcConfig) callconv(.c) abi.Err {
    if (abi.checkNullPtr(cfg, s_tag, "glcdc_init: cfg")) |err| return err;
    if (!cmse.nsRangeR(cfg, @sizeOf(abi.GlcdcConfig))) return abi.k_ra8_err_invalid_arg;
    const c = cfg.?;
    if (c.framebuffer_addr != 0 and c.width_px > 0 and c.height_px > 0) {
        const fb_min_bytes: u32 = @as(u32, c.width_px) * @as(u32, c.height_px) * 2;
        if (!cmse.nsRangeRW(@ptrFromInt(c.framebuffer_addr), fb_min_bytes)) {
            return abi.k_ra8_err_invalid_arg;
        }
    }
    return ra8_glcdc_init(c);
}

fn glcdcSetBackgroundColor(argb: u32) callconv(.c) abi.Err {
    return ra8_glcdc_set_background_color(argb);
}

fn glcdcStart(enable: bool) callconv(.c) abi.Err {
    return ra8_glcdc_start(enable);
}

fn glcdcLayer1Show(fb_addr: usize) callconv(.c) abi.Err {
    if (fb_addr == 0) return abi.k_ra8_err_null_ptr;
    if (!cmse.nsRangeR(@ptrFromInt(fb_addr), @sizeOf(u32))) return abi.k_ra8_err_invalid_arg;
    return ra8_glcdc_layer1_show(fb_addr);
}

fn glcdcDeinit() callconv(.c) abi.Err {
    return ra8_glcdc_deinit();
}

fn sdramcInit() callconv(.c) abi.Err {
    return ra8_sdramc_init();
}

fn dcacheCleanByAddr(addr: ?*const anyopaque, size: u32) callconv(.c) abi.Err {
    if (abi.checkNullPtr(addr, s_tag, "dcache_clean: addr")) |err| return err;
    if (size > 0) {
        if (!cmse.nsRangeR(addr, size)) return abi.k_ra8_err_invalid_arg;
    }
    return ra8_cache_dcache_clean_by_addr(addr, size);
}

fn pdmInit() callconv(.c) abi.Err {
    return ra8_pdm_init();
}

fn ethInit() callconv(.c) abi.Err {
    return ra8_eth_init();
}

comptime {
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
    cmse.exportVeneer("ra8_nsc_glcdc_init", &glcdcInit, .u16_err);
    cmse.exportVeneer("ra8_nsc_glcdc_set_background_color", &glcdcSetBackgroundColor, .u16_err);
    cmse.exportVeneer("ra8_nsc_glcdc_start", &glcdcStart, .u16_err);
    cmse.exportVeneer("ra8_nsc_glcdc_layer1_show", &glcdcLayer1Show, .u16_err);
    cmse.exportVeneer("ra8_nsc_glcdc_deinit", &glcdcDeinit, .u16_err);
    cmse.exportVeneer("ra8_nsc_sdramc_init", &sdramcInit, .u16_err);
    cmse.exportVeneer("ra8_nsc_dcache_clean_by_addr", &dcacheCleanByAddr, .u16_err);
    cmse.exportVeneer("ra8_nsc_pdm_init", &pdmInit, .u16_err);
    cmse.exportVeneer("ra8_nsc_eth_init", &ethInit, .u16_err);
}
