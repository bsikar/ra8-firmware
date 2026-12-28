// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared pure-Zig VIN ABI types and fixture helpers for the `test_ra8_vin_*` suites.

const vin_regs = @import("ra8_regs").vin;

pub const sdram_base: u32 = 0x68000000;
pub const ra8_vin_test_fb1: u32 = sdram_base;
pub const ra8_vin_test_fb2: u32 = sdram_base + 0x040000;
pub const ra8_vin_test_fb3: u32 = sdram_base + 0x080000;
pub const ra8_vin_test_fb_alt: u32 = sdram_base + 0x0C0000;
pub const ra8_vin_test_uv_off: u32 = sdram_base + 0x100000;
pub const ra8_vin_test_uv_bad: u32 = sdram_base + 0x100001;
pub const ra8_vin_test_stride: u32 = 1280;
pub const ra8_vin_test_ie_mask: u32 = 0x00000022;
pub const ra8_vin_test_ctx: u32 = 0x12345678;
pub const ra8_vin_test_status: u32 = 0x00000080;
pub const ra8_vin_test_si_val: u32 = 600;

pub const Ra8VinInputFmt = u8;
pub const ra8_vin_input_ycbcr422_8: Ra8VinInputFmt = 1;
pub const ra8_vin_input_ycbcr422_10: Ra8VinInputFmt = 3;
pub const ra8_vin_input_raw8: Ra8VinInputFmt = 4;
pub const ra8_vin_input_rgb888: Ra8VinInputFmt = 6;

pub const Ra8VinCaptureMode = u8;
pub const ra8_vin_capture_single: Ra8VinCaptureMode = 0;
pub const ra8_vin_capture_continuous: Ra8VinCaptureMode = 1;
pub const ra8_vin_capture_continuous_field_skip: Ra8VinCaptureMode = 2;

pub const Ra8VinConfig = extern struct {
    input_fmt: Ra8VinInputFmt = 0,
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

pub const Ra8VinPreclip = extern struct {
    line_start: u16 = 0,
    line_end: u16 = 0,
    pixel_start: u16 = 0,
    pixel_end: u16 = 0,
};

pub const Ra8VinUdsScale = extern struct {
    v_mantissa: u8 = 0,
    v_fraction: u16 = 0,
    h_mantissa: u8 = 0,
    h_fraction: u16 = 0,
};

pub const Ra8VinUdsCtrl = extern struct {
    b_cb_nearest: bool = false,
    g_y_nearest: bool = false,
    r_cr_nearest: bool = false,
    multitap: bool = false,
    advanced_bl: bool = false,
    advanced_amd: bool = false,
};

pub const Ra8VinYcToRgb = extern struct {
    y_multiplier: u16 = 0,
    enable_round: bool = false,
    y_sub: u16 = 0,
    cbcr_sub: u16 = 0,
    cr_mul_lo: u16 = 0,
    cr_mul_hi: u16 = 0,
    cb_mul_lo: u16 = 0,
    cb_mul_hi: u16 = 0,
};

pub const Ra8VinRgbToYcChan = extern struct {
    r_coeff: u16 = 0,
    g_coeff: u16 = 0,
    b_coeff: u16 = 0,
    add_offset: u16 = 0,
    enable_hen: bool = false,
    shift_down: u8 = 0,
};

pub const Ra8VinDataMode = extern struct {
    conv_mode: u8 = 0,
    alpha_bit: bool = false,
    byte_swap: bool = false,
    extend_rgb: bool = false,
    yc_through: bool = false,
    y_mode: u8 = 0,
    alpha_byte: u8 = 0,
};

pub const Ra8VinCsiInput = extern struct {
    virtual_channel: u8 = 0,
    data_type: u8 = 0,
    zero_extend: bool = false,
};

pub const Ra8VinFieldDetect = extern struct {
    enable: bool = false,
    even_field_sel: bool = false,
    even_field_num: u8 = 0,
};

pub const Ra8VinModuleStatus = extern struct {
    capture_active: bool = false,
    active_video: bool = false,
    even_field: bool = false,
    frame_buffer_id: u8 = 0,
    memory_active: bool = false,
    latest_frame_buffer: u8 = 0,
};

pub fn makeCfg() Ra8VinConfig {
    return .{
        .input_fmt = ra8_vin_input_rgb888,
        .bypass_csc = true,
        .big_endian = false,
        .interlace_mode = @intCast(vin_regs.ra8_vin_im_odd_even),
        .pixel_clip_mode = @intCast(vin_regs.ra8_vin_clp_default),
        .image_stride_px = @intCast(ra8_vin_test_stride),
        .framebuffer_addr_1 = ra8_vin_test_fb1,
        .framebuffer_addr_2 = ra8_vin_test_fb2,
        .framebuffer_addr_3 = ra8_vin_test_fb3,
        .interrupt_enable = ra8_vin_test_ie_mask,
        .scanline_compare = @intCast(ra8_vin_test_si_val),
    };
}
