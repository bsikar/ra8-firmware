// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_ceu_cov.c`.

const std = @import("std");
const c = @import("c");
const soc = @import("soc_ra8");

const k_test_cov_buf_a: usize = 0x68000040;
const k_test_cov_buf_b: usize = 0x68001000;
const k_test_cov_buf_c: usize = 0x68002000;
const k_test_cov_buf_d: usize = 0x68003000;
const k_test_cov_buf_e: usize = 0x68004000;
const k_test_cov_buf_f: usize = 0x68005000;
const k_test_cov_buf_g: usize = 0x68006000;
const k_test_cov_buf_h: usize = 0x68007000;
const k_test_cov_unaligned: usize = 0x68000043;

const k_test_cov_bundle_sz: u32 = 1024;

const k_cam_frame_bytes: u32 = 512;
const k_cam_stride: u32 = 32;
const k_cam_jpeg_bytes: u32 = 256;
const k_cam_data_size: u32 = 200;
const k_cam_poll_ms: u32 = 1;
const k_cam_poll_attempts: u32 = 3;
const k_cam_poison_events: u32 = 0xA5A5A5A5;

const k_cam_width: u16 = 16;
const k_cam_height: u16 = 16;

fn prep() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    _ = c.ra8_mstp_init();
    _ = c.ra8_ceu_attach_handler(null, null);
}

fn makeCfg() c.ra8_ceu_config_t {
    var cfg = std.mem.zeroes(c.ra8_ceu_config_t);
    cfg.width_px = 640;
    cfg.height_px = 480;
    cfg.x_capture_px = 640;
    cfg.y_capture_lines = 480;
    cfg.dst_stride = 1280;
    cfg.bytes_per_pixel = 2;
    cfg.capture_format = c.k_ra8_ceu_fmt_image_capture;
    cfg.capture_mode = c.k_ra8_ceu_capture_single;
    cfg.data_bus = c.k_ra8_ceu_bus_8_bit;
    cfg.hsync_polarity = c.k_ra8_ceu_pol_high_active;
    cfg.vsync_polarity = c.k_ra8_ceu_pol_high_active;
    cfg.field_polarity = c.k_ra8_ceu_pol_high_active;
    cfg.input_order = c.k_ra8_ceu_input_cb0_y0_cr0_y1;
    cfg.output_format = c.k_ra8_ceu_output_ycbcr_422;
    cfg.burst_mode = c.k_ra8_ceu_burst_64;
    cfg.first_field = c.k_ra8_ceu_field_immediate;
    cfg.edge = .{
        .data = c.k_ra8_ceu_edge_rising,
        .hsync = c.k_ra8_ceu_edge_rising,
        .vsync = c.k_ra8_ceu_edge_rising,
        .field = c.k_ra8_ceu_edge_rising,
    };
    return cfg;
}

fn internalCamPrep() void {
    prep();
}

fn internalCamMakeCfg() c.ra8_camera_source_ceu_cfg_t {
    return .{
        .ceu = makeCfg(),
        .output = .{
            .frame_bytes_max = k_cam_frame_bytes,
            .stride_bytes = k_cam_stride,
            .width = k_cam_width,
            .height = k_cam_height,
            .format = c.k_ra8_camera_format_uyvy422,
        },
        .poll_interval_ms = k_cam_poll_ms,
        .poll_attempts = k_cam_poll_attempts,
    };
}

fn internalCamBareState(frame_bytes_max: u32, format: c.ra8_ceu_capture_format_t) c.ra8_camera_source_ceu_state_t {
    var state = std.mem.zeroes(c.ra8_camera_source_ceu_state_t);
    state.info.frame_bytes_max = frame_bytes_max;
    state.capture_format = format;
    state.poll_interval_ms = k_cam_poll_ms;
    state.poll_attempts = k_cam_poll_attempts;
    state.last_events = 0;
    state.initialized = true;
    return state;
}

fn internalTestCamInitRejectsNullAndBounds(
    source: *c.ra8_camera_source_t,
    state: *c.ra8_camera_source_ceu_state_t,
    cfg: *c.ra8_camera_source_ceu_cfg_t,
) !void {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_ceu_init(null, state, cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_ceu_init(source, null, cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_ceu_init(source, state, null));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_ceu_init(source, state, cfg));
    try std.testing.expect(source.iface != null);
    cfg.* = internalCamMakeCfg();
    cfg.output.frame_bytes_max = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_source_ceu_init(source, state, cfg));
    try std.testing.expectEqual(@as([*c]const c.ra8_camera_source_iface_t, null), source.iface);
    try std.testing.expect(!state.initialized);

    cfg.* = internalCamMakeCfg();
    cfg.output.width = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_source_ceu_init(source, state, cfg));

    cfg.* = internalCamMakeCfg();
    cfg.output.height = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_source_ceu_init(source, state, cfg));

    cfg.* = internalCamMakeCfg();
    cfg.poll_interval_ms = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_source_ceu_init(source, state, cfg));

    cfg.* = internalCamMakeCfg();
    cfg.poll_attempts = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_source_ceu_init(source, state, cfg));
}

fn internalTestCamInitRejectsFormatPairing(
    source: *c.ra8_camera_source_t,
    state: *c.ra8_camera_source_ceu_state_t,
    cfg: *c.ra8_camera_source_ceu_cfg_t,
) !void {
    cfg.* = internalCamMakeCfg();
    cfg.ceu.capture_format = c.k_ra8_ceu_fmt_data_enable;
    cfg.ceu.image_area_size = k_cam_frame_bytes;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_source_ceu_init(source, state, cfg));

    cfg.* = internalCamMakeCfg();
    cfg.output.format = c.k_ra8_camera_format_jpeg;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_source_ceu_init(source, state, cfg));

    cfg.* = internalCamMakeCfg();
    cfg.output.format = c.k_ra8_camera_format_jpeg;
    cfg.output.frame_bytes_max = k_cam_jpeg_bytes;
    cfg.ceu.capture_format = c.k_ra8_ceu_fmt_data_enable;
    cfg.ceu.image_area_size = k_cam_jpeg_bytes;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_source_ceu_init(source, state, cfg));

    cfg.output.stride_bytes = 0;
    cfg.ceu.image_area_size = k_cam_jpeg_bytes + 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_source_ceu_init(source, state, cfg));
}

fn internalTestCamSourceProductionCapture(
    source: *c.ra8_camera_source_t,
    state: *c.ra8_camera_source_ceu_state_t,
) !void {
    const data: [*c]u8 = @ptrFromInt(k_test_cov_buf_a);
    var frame = std.mem.zeroes(c.ra8_camera_frame_t);
    const small: c.ra8_camera_buffer_t = .{ .data = data, .capacity = k_cam_frame_bytes - 1 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_camera_source_capture(source, &small, &frame));

    const skewed: c.ra8_camera_buffer_t = .{ .data = @ptrFromInt(k_test_cov_unaligned), .capacity = k_cam_frame_bytes };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_source_capture(source, &skewed, &frame));

    const empty: c.ra8_camera_buffer_t = .{ .data = null, .capacity = k_cam_frame_bytes };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, source.iface.*.capture.?(source.ctx, &empty, &frame));

    const buffer: c.ra8_camera_buffer_t = .{ .data = data, .capacity = k_cam_frame_bytes };
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_camera_source_capture(source, &buffer, &frame));
    try std.testing.expectEqual(@as(u32, k_test_cov_buf_a), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdayr).*);
    try std.testing.expectEqual(@as([*c]const u8, null), frame.data);

    var events: u32 = k_cam_poison_events;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_ceu_get_last_events(null, &events));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_ceu_get_last_events(state, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_ceu_get_last_events(state, &events));
    try std.testing.expectEqual(@as(u32, 0), events);

    var unbound = source.*;
    var info = std.mem.zeroes(c.ra8_camera_source_info_t);
    unbound.ctx = null;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_get_info(&unbound, &info));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_capture(&unbound, &buffer, &frame));

    state.initialized = false;
    events = k_cam_poison_events;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_ceu_get_last_events(state, &events));
    try std.testing.expectEqual(@as(u32, 0), events);
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_get_info(source, &info));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_capture(source, &buffer, &frame));
}

test "ceu cov: validate_buffers y_bottom misaligned" {
    prep();
    var bufs = std.mem.zeroes(c.ra8_ceu_buffers_t);
    bufs.y_bottom = @ptrFromInt(k_test_cov_unaligned);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ceu_plane_b_program(&bufs));
}

test "ceu cov: validate_buffers c_bottom misaligned" {
    prep();
    var bufs = std.mem.zeroes(c.ra8_ceu_buffers_t);
    bufs.c_bottom = @ptrFromInt(k_test_cov_unaligned);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ceu_plane_b_program(&bufs));
}

test "ceu cov: validate_buffers y_top_2 misaligned" {
    prep();
    var bufs = std.mem.zeroes(c.ra8_ceu_buffers_t);
    bufs.y_top_2 = @ptrFromInt(k_test_cov_unaligned);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ceu_plane_b_program(&bufs));
}

test "ceu cov: validate_buffers c_top_2 misaligned" {
    prep();
    var bufs = std.mem.zeroes(c.ra8_ceu_buffers_t);
    bufs.y_top_2 = @ptrFromInt(k_test_cov_buf_e);
    bufs.c_top_2 = @ptrFromInt(k_test_cov_unaligned);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ceu_plane_b_program(&bufs));
}

test "ceu cov: validate_buffers y_bottom_2 misaligned" {
    prep();
    var bufs = std.mem.zeroes(c.ra8_ceu_buffers_t);
    bufs.y_top_2 = @ptrFromInt(k_test_cov_buf_e);
    bufs.c_top_2 = @ptrFromInt(k_test_cov_buf_f);
    bufs.y_bottom_2 = @ptrFromInt(k_test_cov_unaligned);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ceu_plane_b_program(&bufs));
}

test "ceu cov: validate_buffers c_bottom_2 misaligned" {
    prep();
    var bufs = std.mem.zeroes(c.ra8_ceu_buffers_t);
    bufs.y_top_2 = @ptrFromInt(k_test_cov_buf_e);
    bufs.c_top_2 = @ptrFromInt(k_test_cov_buf_f);
    bufs.y_bottom_2 = @ptrFromInt(k_test_cov_buf_g);
    bufs.c_bottom_2 = @ptrFromInt(k_test_cov_unaligned);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_ceu_plane_b_program(&bufs));
}

test "ceu cov: program_addresses bundle-2 writes" {
    prep();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_init(&cfg));

    const bufs: c.ra8_ceu_buffers_t = .{
        .y_top = @ptrFromInt(k_test_cov_buf_a),
        .c_top = @ptrFromInt(k_test_cov_buf_b),
        .y_bottom = @ptrFromInt(k_test_cov_buf_c),
        .c_bottom = @ptrFromInt(k_test_cov_buf_d),
        .y_top_2 = @ptrFromInt(k_test_cov_buf_e),
        .c_top_2 = @ptrFromInt(k_test_cov_buf_f),
        .y_bottom_2 = @ptrFromInt(k_test_cov_buf_g),
        .c_bottom_2 = @ptrFromInt(k_test_cov_buf_h),
        .bundle_size_bytes = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_capture_start_ex(&bufs));

    try std.testing.expectEqual(@as(u32, k_test_cov_buf_e), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdayr2).*);
    try std.testing.expectEqual(@as(u32, k_test_cov_buf_f), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdacr2).*);
    try std.testing.expectEqual(@as(u32, k_test_cov_buf_g), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdbyr2).*);
    try std.testing.expectEqual(@as(u32, k_test_cov_buf_h), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdbcr2).*);
}

test "ceu cov: plane_b_apply_overrides all fields non-null" {
    prep();
    const bufs: c.ra8_ceu_buffers_t = .{
        .y_top = @ptrFromInt(k_test_cov_buf_a),
        .c_top = @ptrFromInt(k_test_cov_buf_b),
        .y_bottom = @ptrFromInt(k_test_cov_buf_c),
        .c_bottom = @ptrFromInt(k_test_cov_buf_d),
        .y_top_2 = @ptrFromInt(k_test_cov_buf_e),
        .c_top_2 = @ptrFromInt(k_test_cov_buf_f),
        .y_bottom_2 = @ptrFromInt(k_test_cov_buf_g),
        .c_bottom_2 = @ptrFromInt(k_test_cov_buf_h),
        .bundle_size_bytes = k_test_cov_bundle_sz,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_plane_b_program(&bufs));

    try std.testing.expectEqual(@as(u32, k_test_cov_buf_a), soc.ceu.ra8_ceu_reg32_plane(soc.ceu.k_ra8_ceu_off_cdayr, soc.ceu.k_ra8_ceu_plane_b_off).*);
    try std.testing.expectEqual(@as(u32, k_test_cov_buf_b), soc.ceu.ra8_ceu_reg32_plane(soc.ceu.k_ra8_ceu_off_cdacr, soc.ceu.k_ra8_ceu_plane_b_off).*);
    try std.testing.expectEqual(@as(u32, k_test_cov_buf_c), soc.ceu.ra8_ceu_reg32_plane(soc.ceu.k_ra8_ceu_off_cdbyr, soc.ceu.k_ra8_ceu_plane_b_off).*);
    try std.testing.expectEqual(@as(u32, k_test_cov_buf_d), soc.ceu.ra8_ceu_reg32_plane(soc.ceu.k_ra8_ceu_off_cdbcr, soc.ceu.k_ra8_ceu_plane_b_off).*);
    try std.testing.expectEqual(@as(u32, k_test_cov_buf_e), soc.ceu.ra8_ceu_reg32_plane(soc.ceu.k_ra8_ceu_off_cdayr2, soc.ceu.k_ra8_ceu_plane_b_off).*);
    try std.testing.expectEqual(@as(u32, k_test_cov_buf_f), soc.ceu.ra8_ceu_reg32_plane(soc.ceu.k_ra8_ceu_off_cdacr2, soc.ceu.k_ra8_ceu_plane_b_off).*);
    try std.testing.expectEqual(@as(u32, k_test_cov_buf_g), soc.ceu.ra8_ceu_reg32_plane(soc.ceu.k_ra8_ceu_off_cdbyr2, soc.ceu.k_ra8_ceu_plane_b_off).*);
    try std.testing.expectEqual(@as(u32, k_test_cov_buf_h), soc.ceu.ra8_ceu_reg32_plane(soc.ceu.k_ra8_ceu_off_cdbcr2, soc.ceu.k_ra8_ceu_plane_b_off).*);
    try std.testing.expectEqual(k_test_cov_bundle_sz, soc.ceu.ra8_ceu_reg32_plane(soc.ceu.k_ra8_ceu_off_cbdsr, soc.ceu.k_ra8_ceu_plane_b_off).*);
}

test "ceu cov: byte_swap_set swap_16_bit true" {
    prep();
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdocr).* = 0;
    const sw: c.ra8_ceu_byte_swap_t = .{
        .swap_8_bit = false,
        .swap_16_bit = true,
        .swap_32_bit = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ceu_byte_swap_set(&sw));
    const cdocr = soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdocr).*;
    try std.testing.expect((cdocr & soc.ceu.k_ra8_ceu_cdocr_mask_cows) != 0);
    try std.testing.expectEqual(@as(u32, 0), cdocr & soc.ceu.k_ra8_ceu_cdocr_mask_cobs);
    try std.testing.expectEqual(@as(u32, 0), cdocr & soc.ceu.k_ra8_ceu_cdocr_mask_cols);
}

test "camera ceu: init rejects invalid configuration" {
    internalCamPrep();
    var source = std.mem.zeroes(c.ra8_camera_source_t);
    var state = std.mem.zeroes(c.ra8_camera_source_ceu_state_t);
    var cfg = internalCamMakeCfg();

    try internalTestCamInitRejectsNullAndBounds(&source, &state, &cfg);
    try internalTestCamInitRejectsFormatPairing(&source, &state, &cfg);

    cfg = internalCamMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_ceu_init(&source, &state, &cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cstsr)));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_camera_source_ceu_init(&source, &state, &cfg));
    try std.testing.expectEqual(@as([*c]const c.ra8_camera_source_iface_t, null), source.iface);
    try std.testing.expect(!state.initialized);
    c.ra8_fake_mmio_reset();
}

test "camera ceu: init binds source and reports info" {
    internalCamPrep();
    var source = std.mem.zeroes(c.ra8_camera_source_t);
    var state = std.mem.zeroes(c.ra8_camera_source_ceu_state_t);
    const cfg = internalCamMakeCfg();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_ceu_init(&source, &state, &cfg));
    try std.testing.expect(state.initialized);
    try std.testing.expectEqual(k_cam_poll_attempts, state.poll_attempts);
    try std.testing.expectEqual(k_cam_poll_ms, state.poll_interval_ms);
    try std.testing.expectEqual(c.k_ra8_ceu_fmt_image_capture, state.capture_format);
    try std.testing.expect(source.iface != null);
    try std.testing.expectEqual(@as(?*anyopaque, &state), source.ctx);
    try std.testing.expectEqual(@as(u32, cfg.ceu.dst_stride), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdwdr).*);

    var info = std.mem.zeroes(c.ra8_camera_source_info_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_get_info(&source, &info));
    try std.testing.expectEqual(k_cam_frame_bytes, info.frame_bytes_max);
    try std.testing.expectEqual(k_cam_stride, info.stride_bytes);
    try std.testing.expectEqual(k_cam_width, info.width);
    try std.testing.expectEqual(k_cam_height, info.height);
    try std.testing.expectEqual(c.k_ra8_camera_format_uyvy422, info.format);

    var events: u32 = k_cam_poison_events;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_ceu_get_last_events(null, &events));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_ceu_get_last_events(&state, null));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_ceu_get_last_events(&state, &events));
    try std.testing.expectEqual(@as(u32, 0), events);

    var unbound = source;
    unbound.ctx = null;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_get_info(&unbound, &info));
    try std.testing.expectEqual(@as(u32, 0), info.frame_bytes_max);

    state.initialized = false;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_get_info(&source, &info));
    events = k_cam_poison_events;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_ceu_get_last_events(&state, &events));
    try std.testing.expectEqual(@as(u32, 0), events);
}

test "camera ceu: capture rejects unusable storage" {
    internalCamPrep();
    var source = std.mem.zeroes(c.ra8_camera_source_t);
    var state = std.mem.zeroes(c.ra8_camera_source_ceu_state_t);
    const cfg = internalCamMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_ceu_init(&source, &state, &cfg));

    const data: [*c]u8 = @ptrFromInt(k_test_cov_buf_a);
    var frame = std.mem.zeroes(c.ra8_camera_frame_t);
    const small: c.ra8_camera_buffer_t = .{ .data = data, .capacity = k_cam_frame_bytes - 1 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_camera_source_capture(&source, &small, &frame));

    const skewed: c.ra8_camera_buffer_t = .{ .data = @ptrFromInt(k_test_cov_unaligned), .capacity = k_cam_frame_bytes };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_source_capture(&source, &skewed, &frame));

    const good: c.ra8_camera_buffer_t = .{ .data = data, .capacity = k_cam_frame_bytes };
    var unbound = source;
    unbound.ctx = null;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_capture(&unbound, &good, &frame));

    state.initialized = false;
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_capture(&source, &good, &frame));
    state.initialized = true;

    const empty: c.ra8_camera_buffer_t = .{ .data = null, .capacity = k_cam_frame_bytes };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, source.iface.*.capture.?(source.ctx, &empty, &frame));

    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdayr).*);
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capsr).*);
}

test "camera ceu: capture reports busy engine and poll expiry" {
    internalCamPrep();
    var source = std.mem.zeroes(c.ra8_camera_source_t);
    var state = std.mem.zeroes(c.ra8_camera_source_ceu_state_t);
    const cfg = internalCamMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_ceu_init(&source, &state, &cfg));

    const data: [*c]u8 = @ptrFromInt(k_test_cov_buf_a);
    const buffer: c.ra8_camera_buffer_t = .{ .data = data, .capacity = k_cam_frame_bytes };
    var frame = std.mem.zeroes(c.ra8_camera_frame_t);

    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cstsr).* = soc.ceu.k_ra8_ceu_cstsr_mask_cpton;
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_camera_source_capture(&source, &buffer, &frame));
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdayr).*);
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cstsr).* = 0;

    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_camera_source_capture(&source, &buffer, &frame));
    try std.testing.expectEqual(@as(u32, k_test_cov_buf_a), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdayr).*);
    try std.testing.expect((soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_capsr).* & soc.ceu.k_ra8_ceu_capsr_mask_cpkil) != 0);
    try std.testing.expectEqual(@as([*c]const u8, null), frame.data);
    try std.testing.expectEqual(@as(u32, 0), frame.bytes);

    var events: u32 = k_cam_poison_events;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_ceu_get_last_events(&state, &events));
    try std.testing.expectEqual(@as(u32, 0), events);
}

test "camera ceu: capture-end byte counts" {
    internalCamPrep();
    var state = internalCamBareState(k_cam_frame_bytes, c.k_ra8_ceu_fmt_image_capture);
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cetcr).* = soc.ceu.k_ra8_ceu_evt_cpe;
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdssr).* = k_cam_data_size;
    var bytes: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_cam_ceu_wait_for_frame(&state, &bytes));
    try std.testing.expectEqual(k_cam_frame_bytes, bytes);
    try std.testing.expectEqual(@as(u32, soc.ceu.k_ra8_ceu_evt_cpe), state.last_events);
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cetcr).*);

    internalCamPrep();
    state = internalCamBareState(k_cam_frame_bytes, c.k_ra8_ceu_fmt_data_enable);
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cetcr).* = soc.ceu.k_ra8_ceu_evt_cpe;
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdssr).* = k_cam_data_size;
    bytes = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_cam_ceu_wait_for_frame(&state, &bytes));
    try std.testing.expectEqual(k_cam_data_size, bytes);

    internalCamPrep();
    state = internalCamBareState(k_cam_frame_bytes, c.k_ra8_ceu_fmt_data_enable);
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cetcr).* = soc.ceu.k_ra8_ceu_evt_cpe;
    bytes = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.priv_cam_ceu_wait_for_frame(&state, &bytes));
    try std.testing.expectEqual(k_cam_frame_bytes, bytes);
}

test "camera ceu: fatal faults and reset failure" {
    internalCamPrep();
    var state = internalCamBareState(k_cam_frame_bytes, c.k_ra8_ceu_fmt_image_capture);
    const fatal: u32 = soc.ceu.k_ra8_ceu_evt_cram_overflow | soc.ceu.k_ra8_ceu_evt_cpe;
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cetcr).* = fatal;
    var bytes: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.priv_cam_ceu_wait_for_frame(&state, &bytes));
    try std.testing.expectEqual(@as(u32, 0), bytes);
    try std.testing.expectEqual(fatal, state.last_events);
    try std.testing.expectEqual(@as(u32, 0), soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cetcr).*);

    internalCamPrep();
    state = internalCamBareState(k_cam_frame_bytes, c.k_ra8_ceu_fmt_image_capture);
    const sync_ev: u32 = soc.ceu.k_ra8_ceu_evt_hd | soc.ceu.k_ra8_ceu_evt_vd;
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cetcr).* = sync_ev;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.priv_cam_ceu_wait_for_frame(&state, &bytes));
    try std.testing.expectEqual(sync_ev, state.last_events);

    internalCamPrep();
    state = internalCamBareState(k_cam_frame_bytes, c.k_ra8_ceu_fmt_image_capture);
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cetcr).* = soc.ceu.k_ra8_ceu_evt_firewall;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cstsr)));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.priv_cam_ceu_wait_for_frame(&state, &bytes));
    try std.testing.expectEqual(@as(u32, soc.ceu.k_ra8_ceu_evt_firewall), state.last_events);
    c.ra8_fake_mmio_reset();

    internalCamPrep();
    state = internalCamBareState(k_cam_frame_bytes, c.k_ra8_ceu_fmt_image_capture);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cstsr)));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.priv_cam_ceu_wait_for_frame(&state, &bytes));
    try std.testing.expectEqual(@as(u32, 0), state.last_events);
    c.ra8_fake_mmio_reset();
}

test "camera ceu: production source instance" {
    internalCamPrep();
    var source = std.mem.zeroes(c.ra8_camera_source_t);
    var state = std.mem.zeroes(c.ra8_camera_source_ceu_state_t);
    var cfg = internalCamMakeCfg();

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_ceu_init(null, &state, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_ceu_init(&source, null, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_ceu_init(&source, &state, null));
    cfg.poll_attempts = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_source_ceu_init(&source, &state, &cfg));

    cfg = internalCamMakeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_ceu_init(&source, &state, &cfg));
    var info = std.mem.zeroes(c.ra8_camera_source_info_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_get_info(&source, &info));
    try std.testing.expectEqual(k_cam_frame_bytes, info.frame_bytes_max);
    try std.testing.expectEqual(c.k_ra8_camera_format_uyvy422, info.format);

    try internalTestCamSourceProductionCapture(&source, &state);
}
