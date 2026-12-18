// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_board_ek_ra8d2_camera_mode.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");

const k_camera_uyvy_bytes: u32 = 640 * 480 * 2;
const k_camera_jpeg_bytes: u32 = 512 * 1024;

test "camera mode: null out rejected" {
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_board_camera_get_ceu_config(c.k_ra8_board_camera_mode_vga_uyvy, k_camera_uyvy_bytes, null),
    );
}

test "camera mode: unknown mode rejected" {
    var cfg = std.mem.zeroes(c.ra8_board_camera_ceu_config_t);
    cfg.frame_bytes_max = 0xDEAD;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_board_camera_get_ceu_config(
            c.k_ra8_board_camera_mode_count,
            k_camera_uyvy_bytes,
            &cfg,
        ),
    );
    try std.testing.expectEqual(@as(u32, 0xDEAD), cfg.frame_bytes_max);
}

test "camera mode: zero capacity rejected" {
    var cfg = std.mem.zeroes(c.ra8_board_camera_ceu_config_t);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_board_camera_get_ceu_config(c.k_ra8_board_camera_mode_vga_jpeg, 0, &cfg),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_board_camera_get_ceu_config(c.k_ra8_board_camera_mode_vga_uyvy, 0, &cfg),
    );
}

test "camera mode: short packed buffer rejected" {
    var cfg = std.mem.zeroes(c.ra8_board_camera_ceu_config_t);
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_size,
        c.ra8_board_camera_get_ceu_config(c.k_ra8_board_camera_mode_vga_uyvy, k_camera_uyvy_bytes - 1, &cfg),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_board_camera_get_ceu_config(c.k_ra8_board_camera_mode_vga_uyvy, k_camera_uyvy_bytes, &cfg),
    );
}

test "camera mode: packed UYVY descriptor" {
    var cfg = std.mem.zeroes(c.ra8_board_camera_ceu_config_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_board_camera_get_ceu_config(c.k_ra8_board_camera_mode_vga_uyvy, k_camera_uyvy_bytes, &cfg),
    );
    try std.testing.expectEqual(@as(u16, 640), cfg.ceu.width_px);
    try std.testing.expectEqual(@as(u16, 480), cfg.ceu.height_px);
    try std.testing.expectEqual(@as(u16, 1280), cfg.ceu.x_capture_px);
    try std.testing.expectEqual(@as(u16, 480), cfg.ceu.y_capture_lines);
    try std.testing.expectEqual(@as(u16, 1280), cfg.ceu.dst_stride);
    try std.testing.expectEqual(@as(u8, 2), cfg.ceu.bytes_per_pixel);
    try std.testing.expectEqual(c.k_ra8_ceu_fmt_data_synchronous, cfg.ceu.capture_format);
    try std.testing.expectEqual(c.k_ra8_ceu_capture_single, cfg.ceu.capture_mode);
    try std.testing.expectEqual(c.k_ra8_ceu_bus_8_bit, cfg.ceu.data_bus);
    try std.testing.expectEqual(c.k_ra8_ceu_pol_high_active, cfg.ceu.hsync_polarity);
    try std.testing.expectEqual(c.k_ra8_ceu_pol_high_active, cfg.ceu.vsync_polarity);
    try std.testing.expectEqual(c.k_ra8_ceu_pol_high_active, cfg.ceu.field_polarity);
    try std.testing.expectEqual(c.k_ra8_ceu_input_cb0_y0_cr0_y1, cfg.ceu.input_order);
    try std.testing.expectEqual(c.k_ra8_ceu_output_ycbcr_422, cfg.ceu.output_format);
    try std.testing.expectEqual(c.k_ra8_ceu_burst_32, cfg.ceu.burst_mode);
    try std.testing.expectEqual(c.k_ra8_ceu_field_immediate, cfg.ceu.first_field);
    try std.testing.expectEqual(c.k_ra8_ceu_edge_rising, cfg.ceu.edge.data);
    try std.testing.expectEqual(c.k_ra8_ceu_edge_rising, cfg.ceu.edge.hsync);
    try std.testing.expectEqual(c.k_ra8_ceu_edge_rising, cfg.ceu.edge.vsync);
    try std.testing.expectEqual(c.k_ra8_ceu_edge_rising, cfg.ceu.edge.field);
    try std.testing.expect(!cfg.ceu.byte_swap.swap_8_bit);
    try std.testing.expect(cfg.ceu.byte_swap.swap_16_bit);
    try std.testing.expect(cfg.ceu.byte_swap.swap_32_bit);
    try std.testing.expectEqual(@as(u16, 640), cfg.ceu.scale.h_output_clip);
    try std.testing.expectEqual(@as(u16, 480), cfg.ceu.scale.v_output_clip);
    try std.testing.expectEqual(@as(u32, 0), cfg.ceu.image_area_size);
    try std.testing.expectEqual(@as(u32, 1280), cfg.stride_bytes);
    try std.testing.expectEqual(k_camera_uyvy_bytes, cfg.frame_bytes_max);
}

test "camera mode: sensor JPEG descriptor" {
    var cfg = std.mem.zeroes(c.ra8_board_camera_ceu_config_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_board_camera_get_ceu_config(c.k_ra8_board_camera_mode_vga_jpeg, k_camera_jpeg_bytes, &cfg),
    );
    try std.testing.expectEqual(c.k_ra8_ceu_fmt_data_enable, cfg.ceu.capture_format);
    try std.testing.expectEqual(c.k_ra8_ceu_burst_256, cfg.ceu.burst_mode);
    try std.testing.expectEqual(@as(u8, 1), cfg.ceu.bytes_per_pixel);
    try std.testing.expectEqual(@as(u16, 640), cfg.ceu.dst_stride);
    try std.testing.expect(cfg.ceu.byte_swap.swap_8_bit);
    try std.testing.expect(cfg.ceu.byte_swap.swap_16_bit);
    try std.testing.expect(cfg.ceu.byte_swap.swap_32_bit);
    try std.testing.expectEqual(k_camera_jpeg_bytes, cfg.ceu.image_area_size);
    try std.testing.expectEqual(@as(u32, 0), cfg.stride_bytes);
    try std.testing.expectEqual(k_camera_jpeg_bytes, cfg.frame_bytes_max);
    try std.testing.expectEqual(@as(u16, 0), cfg.ceu.scale.h_output_clip);
}

test "camera mode: shared sensor timing" {
    var packed_cfg = std.mem.zeroes(c.ra8_board_camera_ceu_config_t);
    var gated_cfg = std.mem.zeroes(c.ra8_board_camera_ceu_config_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_board_camera_get_ceu_config(c.k_ra8_board_camera_mode_vga_uyvy, k_camera_uyvy_bytes, &packed_cfg),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_board_camera_get_ceu_config(c.k_ra8_board_camera_mode_vga_jpeg, k_camera_jpeg_bytes, &gated_cfg),
    );
    try std.testing.expectEqual(@as(u32, 24000000), packed_cfg.xclk_hz);
    try std.testing.expectEqual(packed_cfg.xclk_hz, gated_cfg.xclk_hz);
    try std.testing.expectEqual(@as(u32, 100), packed_cfg.settle_ms);
    try std.testing.expectEqual(packed_cfg.settle_ms, gated_cfg.settle_ms);
    try std.testing.expectEqual(@as(u32, 5), packed_cfg.poll_interval_ms);
    try std.testing.expectEqual(@as(u32, 800), packed_cfg.poll_attempts);
    try std.testing.expectEqual(@as(u32, 2), gated_cfg.poll_interval_ms);
    try std.testing.expectEqual(@as(u32, 2000), gated_cfg.poll_attempts);
    try std.testing.expectEqual(@as(u16, 640), packed_cfg.width_px);
    try std.testing.expectEqual(@as(u16, 480), gated_cfg.height_px);
}
