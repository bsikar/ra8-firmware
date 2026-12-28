// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig C ABI bindings for `ra8_vin` (`libra8_hal.a`).

pub fn forC(comptime C: type) type {
    return struct {
        pub const Ra8VinInputFmt = u8;
        pub const k_ra8_vin_input_ycbcr422_8: Ra8VinInputFmt = 1;
        pub const k_ra8_vin_input_ycbcr422_10: Ra8VinInputFmt = 3;
        pub const k_ra8_vin_input_raw8: Ra8VinInputFmt = 4;
        pub const k_ra8_vin_input_rgb888: Ra8VinInputFmt = 6;

        pub const Ra8VinCaptureMode = u8;
        pub const k_ra8_vin_capture_single: Ra8VinCaptureMode = 0;
        pub const k_ra8_vin_capture_continuous: Ra8VinCaptureMode = 1;
        pub const k_ra8_vin_capture_continuous_field_skip: Ra8VinCaptureMode = 2;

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

        pub const Ra8VinEventFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;
        pub const Ra8VinFrameFn = ?*const fn (?*anyopaque, ?*anyopaque, u32) callconv(.c) void;

        pub extern fn ra8_vin_init(cfg: ?*const Ra8VinConfig) C.Ra8Err;
        pub extern fn ra8_vin_deinit() C.Ra8Err;
        pub extern fn ra8_vin_reset() C.Ra8Err;
        pub extern fn ra8_vin_capture_arm(mode: Ra8VinCaptureMode) C.Ra8Err;
        pub extern fn ra8_vin_capture_disarm() C.Ra8Err;
        pub extern fn ra8_vin_set_preclip(window: ?*const Ra8VinPreclip) C.Ra8Err;
        pub extern fn ra8_vin_set_uds_scale(scale: ?*const Ra8VinUdsScale) C.Ra8Err;
        pub extern fn ra8_vin_set_uds_passband(v_bwidth: u8, h_bwidth: u8) C.Ra8Err;
        pub extern fn ra8_vin_set_uds_clip(v_size: u16, h_size: u16) C.Ra8Err;
        pub extern fn ra8_vin_set_uds_ctrl(ctrl: ?*const Ra8VinUdsCtrl) C.Ra8Err;
        pub extern fn ra8_vin_enable_scaling(enable: bool) C.Ra8Err;
        pub extern fn ra8_vin_lut_program(
            y_table: ?[*]const u8,
            cb_table: ?[*]const u8,
            cr_table: ?[*]const u8,
            enable: bool,
        ) C.Ra8Err;
        pub extern fn ra8_vin_set_yc_to_rgb(coeffs: ?*const Ra8VinYcToRgb) C.Ra8Err;
        pub extern fn ra8_vin_set_rgb_to_yc(channel: u8, row: ?*const Ra8VinRgbToYcChan) C.Ra8Err;
        pub extern fn ra8_vin_set_dithering(mode: u8, direction: bool) C.Ra8Err;
        pub extern fn ra8_vin_set_yuv444_mode(mode: u8) C.Ra8Err;
        pub extern fn ra8_vin_set_interlace_mode(mode: u8) C.Ra8Err;
        pub extern fn ra8_vin_set_data_mode(mode: ?*const Ra8VinDataMode) C.Ra8Err;
        pub extern fn ra8_vin_set_csi_input(input: ?*const Ra8VinCsiInput) C.Ra8Err;
        pub extern fn ra8_vin_set_field_detect(detect: ?*const Ra8VinFieldDetect) C.Ra8Err;
        pub extern fn ra8_vin_set_framebuffers(mb1: u32, mb2: u32, mb3: u32) C.Ra8Err;
        pub extern fn ra8_vin_set_uv_offset(uv_addr: u32) C.Ra8Err;
        pub extern fn ra8_vin_get_status(out_mask: ?*u32) C.Ra8Err;
        pub extern fn ra8_vin_clear_status(mask: u32) C.Ra8Err;
        pub extern fn ra8_vin_get_module_status(out_status: ?*Ra8VinModuleStatus) C.Ra8Err;
        pub extern fn ra8_vin_get_line_count(out_count: ?*u16) C.Ra8Err;
        pub extern fn ra8_vin_get_active_buffer(out_id: ?*u8) C.Ra8Err;
        pub extern fn ra8_vin_set_interrupt_enable(mask: u32) C.Ra8Err;
        pub extern fn ra8_vin_set_scanline_compare(line: u16) C.Ra8Err;
        pub extern fn ra8_vin_attach_handler(fn_cb: Ra8VinEventFn, ctx: ?*anyopaque) C.Ra8Err;
        pub extern fn ra8_vin_dispatch() void;
        pub extern fn ra8_vin_enter_stop() C.Ra8Err;
        pub extern fn ra8_vin_exit_stop() C.Ra8Err;
        pub extern fn ra8_vin_capture_start(buf: ?*anyopaque, w: u16, h: u16, format: Ra8VinInputFmt) C.Ra8Err;
        pub extern fn ra8_vin_capture_stop() C.Ra8Err;
        pub extern fn ra8_vin_set_window(x: u16, y: u16, w: u16, h: u16) C.Ra8Err;
        pub extern fn ra8_vin_attach_frame_handler(fn_cb: Ra8VinFrameFn, ctx: ?*anyopaque) C.Ra8Err;
    };
}
