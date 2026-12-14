// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture helpers for the `test_ra8_vin_*` sibling suites.

const hal_ext = @import("ra8_hal_ext");

pub fn forC(comptime C: type) type {
    const hal_vin = hal_ext.vin(C);
    return struct {
        const k_sdram_base: u32 = if (@hasDecl(C, "k_ra8_board_sdram_base")) C.k_ra8_board_sdram_base else 0x68000000;
        pub const k_ra8_vin_test_fb1: u32 = k_sdram_base;
        pub const k_ra8_vin_test_fb2: u32 = k_sdram_base + 0x040000;
        pub const k_ra8_vin_test_fb3: u32 = k_sdram_base + 0x080000;
        pub const k_ra8_vin_test_fb_alt: u32 = k_sdram_base + 0x0C0000;
        pub const k_ra8_vin_test_uv_off: u32 = k_sdram_base + 0x100000;
        pub const k_ra8_vin_test_uv_bad: u32 = k_sdram_base + 0x100001;
        pub const k_ra8_vin_test_stride: u32 = 1280;
        pub const k_ra8_vin_test_ie_mask: u32 = 0x00000022;
        pub const k_ra8_vin_test_ctx: u32 = 0x12345678;
        pub const k_ra8_vin_test_status: u32 = 0x00000080;
        pub const k_ra8_vin_test_si_val: u32 = 600;

        pub fn makeCfg() hal_vin.ra8_vin_config_t {
            return .{
                .input_fmt = hal_vin.k_ra8_vin_input_rgb888,
                .bypass_csc = true,
                .big_endian = false,
                .interlace_mode = @intCast(C.k_ra8_vin_im_odd_even),
                .pixel_clip_mode = @intCast(C.k_ra8_vin_clp_default),
                .image_stride_px = @intCast(k_ra8_vin_test_stride),
                .framebuffer_addr_1 = k_ra8_vin_test_fb1,
                .framebuffer_addr_2 = k_ra8_vin_test_fb2,
                .framebuffer_addr_3 = k_ra8_vin_test_fb3,
                .interrupt_enable = k_ra8_vin_test_ie_mask,
                .scanline_compare = @intCast(k_ra8_vin_test_si_val),
            };
        }
    };
}
