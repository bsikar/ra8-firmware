// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig C ABI bindings for `ra8_vin` (`libra8_hal.a`).

pub fn forC(comptime C: type) type {
    return struct {
        pub const ra8_vin_input_fmt_t = u8;
        pub const k_ra8_vin_input_ycbcr422_8: ra8_vin_input_fmt_t = 1;
        pub const k_ra8_vin_input_ycbcr422_10: ra8_vin_input_fmt_t = 3;
        pub const k_ra8_vin_input_raw8: ra8_vin_input_fmt_t = 4;
        pub const k_ra8_vin_input_rgb888: ra8_vin_input_fmt_t = 6;

        pub const ra8_vin_capture_mode_t = u8;
        pub const k_ra8_vin_capture_single: ra8_vin_capture_mode_t = 0;
        pub const k_ra8_vin_capture_continuous: ra8_vin_capture_mode_t = 1;
        pub const k_ra8_vin_capture_continuous_field_skip: ra8_vin_capture_mode_t = 2;

        pub const ra8_vin_config_t = extern struct {
            input_fmt: ra8_vin_input_fmt_t = 0,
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

        pub const ra8_vin_preclip_t = extern struct {
            line_start: u16 = 0,
            line_end: u16 = 0,
            pixel_start: u16 = 0,
            pixel_end: u16 = 0,
        };

        pub const ra8_vin_uds_scale_t = extern struct {
            v_mantissa: u8 = 0,
            v_fraction: u16 = 0,
            h_mantissa: u8 = 0,
            h_fraction: u16 = 0,
        };

        pub const ra8_vin_uds_ctrl_t = extern struct {
            b_cb_nearest: bool = false,
            g_y_nearest: bool = false,
            r_cr_nearest: bool = false,
            multitap: bool = false,
            advanced_bl: bool = false,
            advanced_amd: bool = false,
        };

        pub const ra8_vin_yc_to_rgb_t = extern struct {
            y_multiplier: u16 = 0,
            enable_round: bool = false,
            y_sub: u16 = 0,
            cbcr_sub: u16 = 0,
            cr_mul_lo: u16 = 0,
            cr_mul_hi: u16 = 0,
            cb_mul_lo: u16 = 0,
            cb_mul_hi: u16 = 0,
        };

        pub const ra8_vin_rgb_to_yc_chan_t = extern struct {
            r_coeff: u16 = 0,
            g_coeff: u16 = 0,
            b_coeff: u16 = 0,
            add_offset: u16 = 0,
            enable_hen: bool = false,
            shift_down: u8 = 0,
        };

        pub const ra8_vin_data_mode_t = extern struct {
            conv_mode: u8 = 0,
            alpha_bit: bool = false,
            byte_swap: bool = false,
            extend_rgb: bool = false,
            yc_through: bool = false,
            y_mode: u8 = 0,
            alpha_byte: u8 = 0,
        };

        pub const ra8_vin_csi_input_t = extern struct {
            virtual_channel: u8 = 0,
            data_type: u8 = 0,
            zero_extend: bool = false,
        };

        pub const ra8_vin_field_detect_t = extern struct {
            enable: bool = false,
            even_field_sel: bool = false,
            even_field_num: u8 = 0,
        };

        pub const ra8_vin_module_status_t = extern struct {
            capture_active: bool = false,
            active_video: bool = false,
            even_field: bool = false,
            frame_buffer_id: u8 = 0,
            memory_active: bool = false,
            latest_frame_buffer: u8 = 0,
        };

        pub const ra8_vin_event_fn_t = ?*const fn (?*anyopaque, u32) callconv(.c) void;
        pub const ra8_vin_frame_fn_t = ?*const fn (?*anyopaque, ?*anyopaque, u32) callconv(.c) void;

        pub extern fn ra8_vin_init(cfg: [*c]const ra8_vin_config_t) C.ra8_err_t;
        pub extern fn ra8_vin_deinit() C.ra8_err_t;
        pub extern fn ra8_vin_reset() C.ra8_err_t;
        pub extern fn ra8_vin_capture_arm(mode: ra8_vin_capture_mode_t) C.ra8_err_t;
        pub extern fn ra8_vin_capture_disarm() C.ra8_err_t;
        pub extern fn ra8_vin_set_preclip(window: [*c]const ra8_vin_preclip_t) C.ra8_err_t;
        pub extern fn ra8_vin_set_uds_scale(scale: [*c]const ra8_vin_uds_scale_t) C.ra8_err_t;
        pub extern fn ra8_vin_set_uds_passband(v_bwidth: u8, h_bwidth: u8) C.ra8_err_t;
        pub extern fn ra8_vin_set_uds_clip(v_size: u16, h_size: u16) C.ra8_err_t;
        pub extern fn ra8_vin_set_uds_ctrl(ctrl: [*c]const ra8_vin_uds_ctrl_t) C.ra8_err_t;
        pub extern fn ra8_vin_enable_scaling(enable: bool) C.ra8_err_t;
        pub extern fn ra8_vin_lut_program(
            y_table: [*c]const u8,
            cb_table: [*c]const u8,
            cr_table: [*c]const u8,
            enable: bool,
        ) C.ra8_err_t;
        pub extern fn ra8_vin_set_yc_to_rgb(coeffs: [*c]const ra8_vin_yc_to_rgb_t) C.ra8_err_t;
        pub extern fn ra8_vin_set_rgb_to_yc(channel: u8, row: [*c]const ra8_vin_rgb_to_yc_chan_t) C.ra8_err_t;
        pub extern fn ra8_vin_set_dithering(mode: u8, direction: bool) C.ra8_err_t;
        pub extern fn ra8_vin_set_yuv444_mode(mode: u8) C.ra8_err_t;
        pub extern fn ra8_vin_set_interlace_mode(mode: u8) C.ra8_err_t;
        pub extern fn ra8_vin_set_data_mode(mode: [*c]const ra8_vin_data_mode_t) C.ra8_err_t;
        pub extern fn ra8_vin_set_csi_input(input: [*c]const ra8_vin_csi_input_t) C.ra8_err_t;
        pub extern fn ra8_vin_set_field_detect(detect: [*c]const ra8_vin_field_detect_t) C.ra8_err_t;
        pub extern fn ra8_vin_set_framebuffers(mb1: u32, mb2: u32, mb3: u32) C.ra8_err_t;
        pub extern fn ra8_vin_set_uv_offset(uv_addr: u32) C.ra8_err_t;
        pub extern fn ra8_vin_get_status(out_mask: [*c]u32) C.ra8_err_t;
        pub extern fn ra8_vin_clear_status(mask: u32) C.ra8_err_t;
        pub extern fn ra8_vin_get_module_status(out_status: [*c]ra8_vin_module_status_t) C.ra8_err_t;
        pub extern fn ra8_vin_get_line_count(out_count: [*c]u16) C.ra8_err_t;
        pub extern fn ra8_vin_get_active_buffer(out_id: [*c]u8) C.ra8_err_t;
        pub extern fn ra8_vin_set_interrupt_enable(mask: u32) C.ra8_err_t;
        pub extern fn ra8_vin_set_scanline_compare(line: u16) C.ra8_err_t;
        pub extern fn ra8_vin_attach_handler(fn_cb: ra8_vin_event_fn_t, ctx: ?*anyopaque) C.ra8_err_t;
        pub extern fn ra8_vin_dispatch() void;
        pub extern fn ra8_vin_enter_stop() C.ra8_err_t;
        pub extern fn ra8_vin_exit_stop() C.ra8_err_t;
        pub extern fn ra8_vin_capture_start(buf: ?*anyopaque, w: u16, h: u16, format: ra8_vin_input_fmt_t) C.ra8_err_t;
        pub extern fn ra8_vin_capture_stop() C.ra8_err_t;
        pub extern fn ra8_vin_set_window(x: u16, y: u16, w: u16, h: u16) C.ra8_err_t;
        pub extern fn ra8_vin_attach_frame_handler(fn_cb: ra8_vin_frame_fn_t, ctx: ?*anyopaque) C.ra8_err_t;
    };
}
