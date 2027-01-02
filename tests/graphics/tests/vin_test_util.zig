// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared Zig VIN ABI types and fixture helpers for the `test_ra8_vin_*` suites.

const hal = @import("ra8_hal");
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

pub const Ra8VinConfig = hal.vin.Config;

pub const Ra8VinPreclip = hal.vin.Preclip;

pub const Ra8VinUdsScale = hal.vin.UdsScale;

pub const Ra8VinUdsCtrl = hal.vin.UdsCtrl;

pub const Ra8VinYcToRgb = hal.vin.YcToRgb;

pub const Ra8VinRgbToYcChan = hal.vin.RgbToYcChan;

pub const Ra8VinDataMode = hal.vin.DataMode;

pub const Ra8VinCsiInput = hal.vin.CsiInput;

pub const Ra8VinFieldDetect = hal.vin.FieldDetect;

pub const Ra8VinModuleStatus = hal.vin.ModuleStatus;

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
