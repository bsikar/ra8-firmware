// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_camera.c`.

const std = @import("std");
const c = @import("c");
const soc = @import("soc_ra8");

const k_t_width: u32 = 16;
const k_t_height: u32 = 16;
const k_t_output_width: u16 = 8;
const k_t_output_height: u16 = 8;
const k_t_output_rgb_bytes: usize = 8 * 8 * 3;
const k_t_rgb_bytes: usize = 16 * 16 * 3;
const k_t_uyvy_bytes: usize = 16 * 16 * 2;
const k_t_jpeg_cap: usize = 8192;
const k_t_stream_tiny: u32 = 8;
const k_t_byte_mod: u32 = 251;
const k_t_ceu_events: u32 = 0x12000001;
const k_t_small_bytes: usize = 8;
const k_t_tiny_frame: u32 = 3;
const k_t_wrap_width: u16 = 23307;
const k_t_wrap_height: u16 = 61426;
const k_t_bad_quality: u8 = 101;
const k_t_odd_sample_width: u32 = 12;
const k_t_chroma_extreme: u8 = 255;
const k_t_luma_sub_black: u8 = 0;
const k_t_clamp_red: u8 = 203;
const k_t_clamp_green: u8 = 0;
const k_t_clamp_blue: u8 = 255;
const k_t_rgb_triple: usize = 3;
const k_t_written_sentinel: u32 = 77;

const TFaultCtx = struct {
    frame: c.ra8_camera_frame_t = std.mem.zeroes(c.ra8_camera_frame_t),
    result: c.ra8_err_t = 0,
    calls: u32 = 0,
};

fn tFaultGetInfo(ctx: ?*anyopaque, out_info: [*c]c.ra8_camera_source_info_t) callconv(.c) c.ra8_err_t {
    _ = ctx;
    out_info.* = .{
        .frame_bytes_max = k_t_tiny_frame,
        .stride_bytes = k_t_tiny_frame,
        .width = 1,
        .height = 1,
        .format = c.k_ra8_camera_format_rgb888,
    };
    return c.k_ra8_ok;
}

fn tFaultCapture(
    ctx: ?*anyopaque,
    buffer: [*c]const c.ra8_camera_buffer_t,
    out_frame: [*c]c.ra8_camera_frame_t,
) callconv(.c) c.ra8_err_t {
    _ = buffer;
    const fault: *TFaultCtx = @ptrCast(@alignCast(ctx.?));
    fault.calls += 1;
    out_frame.* = fault.frame;
    return fault.result;
}

fn tFaultEncode(
    ctx: ?*anyopaque,
    input: [*c]const c.ra8_camera_frame_t,
    output_buffer: [*c]const c.ra8_camera_buffer_t,
    out_frame: [*c]c.ra8_camera_frame_t,
) callconv(.c) c.ra8_err_t {
    _ = input;
    _ = output_buffer;
    const fault: *TFaultCtx = @ptrCast(@alignCast(ctx.?));
    fault.calls += 1;
    out_frame.* = fault.frame;
    return fault.result;
}

const s_t_fault_source_iface: c.ra8_camera_source_iface_t = .{
    .get_info = tFaultGetInfo,
    .capture = tFaultCapture,
    .stop = null,
};

const s_t_no_get_info_iface: c.ra8_camera_source_iface_t = .{
    .get_info = null,
    .capture = tFaultCapture,
    .stop = null,
};

const s_t_no_capture_iface: c.ra8_camera_source_iface_t = .{
    .get_info = tFaultGetInfo,
    .capture = null,
    .stop = null,
};

const s_t_fault_codec_iface: c.ra8_camera_codec_iface_t = .{
    .encode = tFaultEncode,
};

const s_t_no_encode_iface: c.ra8_camera_codec_iface_t = .{
    .encode = null,
};

fn fillRgb(pixels: []u8) void {
    for (0..pixels.len) |i| {
        pixels[i] = @intCast((@as(u32, @intCast(i)) * 17) % k_t_byte_mod);
    }
}

fn rgbFrame(pixels: [*]const u8) c.ra8_camera_frame_t {
    return .{
        .data = pixels,
        .bytes = k_t_rgb_bytes,
        .stride_bytes = k_t_width * 3,
        .width = @intCast(k_t_width),
        .height = @intCast(k_t_height),
        .format = c.k_ra8_camera_format_rgb888,
    };
}

fn jpegCfg(workspace: ?[*]u8, capacity: u32) c.ra8_camera_codec_jpeg_sw_cfg_t {
    return .{
        .rgb_workspace = workspace,
        .rgb_workspace_capacity = capacity,
        .output_width = k_t_output_width,
        .output_height = k_t_output_height,
        .quality = c.k_ra8_jpeg_sw_quality_default,
    };
}

fn internalTestJpegSwBackendMore(
    codec: *c.ra8_camera_codec_t,
    input: *const c.ra8_camera_frame_t,
    output: *const c.ra8_camera_buffer_t,
    jpeg: [*]u8,
) !void {
    var encoded = std.mem.zeroes(c.ra8_camera_frame_t);
    var width: u16 = 0;
    var height: u16 = 0;

    var uyvy: [k_t_uyvy_bytes]u8 = @splat(0);
    var i: u32 = 0;
    while (i < uyvy.len) : (i += 4) {
        uyvy[i] = 128;
        uyvy[i + 1] = @intCast(32 + (i % 192));
        uyvy[i + 2] = 128;
        uyvy[i + 3] = @intCast(48 + (i % 176));
    }
    const uyvy_input: c.ra8_camera_frame_t = .{
        .data = &uyvy,
        .bytes = uyvy.len,
        .stride_bytes = k_t_width * 2,
        .width = @intCast(k_t_width),
        .height = @intCast(k_t_height),
        .format = c.k_ra8_camera_format_uyvy422,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_codec_encode(codec, &uyvy_input, output, &encoded));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_jpeg_sw_get_dimensions(jpeg, encoded.bytes, &width, &height));
    try std.testing.expectEqual(k_t_output_width, width);
    try std.testing.expectEqual(k_t_output_height, height);

    const tiny: c.ra8_camera_buffer_t = .{ .data = jpeg, .capacity = 4 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_camera_codec_encode(codec, input, &tiny, &encoded));
    try std.testing.expectEqual(@as([*c]const u8, null), encoded.data);
}

test "camera frame validation" {
    var rgb: [k_t_rgb_bytes]u8 = @splat(0);
    var frame = rgbFrame(&rgb);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_frame_validate(&frame));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_frame_validate(null));

    frame.data = null;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_frame_validate(&frame));
    frame = rgbFrame(&rgb);
    frame.width = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_frame_validate(&frame));
    frame = rgbFrame(&rgb);
    frame.stride_bytes -= 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_camera_frame_validate(&frame));

    frame = .{
        .data = &rgb,
        .bytes = k_t_uyvy_bytes,
        .stride_bytes = k_t_width * 2,
        .width = @intCast(k_t_width),
        .height = @intCast(k_t_height),
        .format = c.k_ra8_camera_format_uyvy422,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_frame_validate(&frame));
    frame.width = 15;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_frame_validate(&frame));

    frame = .{
        .data = &rgb,
        .bytes = 2,
        .stride_bytes = 0,
        .width = 1,
        .height = 1,
        .format = c.k_ra8_camera_format_jpeg,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_frame_validate(&frame));
    frame.stride_bytes = 1;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_camera_frame_validate(&frame));
    frame.format = 99;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_frame_validate(&frame));
}

test "camera fixed memory source" {
    var source_bytes: [k_t_rgb_bytes]u8 = @splat(0);
    var capture_bytes: [k_t_rgb_bytes]u8 = @splat(0);
    fillRgb(&source_bytes);
    const fixed = rgbFrame(&source_bytes);
    var source = std.mem.zeroes(c.ra8_camera_source_t);
    var state = std.mem.zeroes(c.ra8_camera_source_memory_state_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_memory_init(&source, &state, &fixed));

    var info = std.mem.zeroes(c.ra8_camera_source_info_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_get_info(&source, &info));
    try std.testing.expectEqual(@as(u32, k_t_rgb_bytes), info.frame_bytes_max);
    try std.testing.expectEqual(@as(u16, @intCast(k_t_width)), info.width);
    try std.testing.expectEqual(c.k_ra8_camera_format_rgb888, info.format);

    const capture: c.ra8_camera_buffer_t = .{ .data = &capture_bytes, .capacity = capture_bytes.len };
    var out = std.mem.zeroes(c.ra8_camera_frame_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_capture(&source, &capture, &out));
    try std.testing.expectEqual(@as([*c]const u8, &capture_bytes), out.data);
    try std.testing.expectEqual(@as(u32, k_t_rgb_bytes), out.bytes);
    try std.testing.expectEqualSlices(u8, &source_bytes, &capture_bytes);

    const tiny: c.ra8_camera_buffer_t = .{ .data = &capture_bytes, .capacity = capture_bytes.len - 1 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_camera_source_capture(&source, &tiny, &out));
    try std.testing.expectEqual(@as([*c]const u8, null), out.data);
}

test "camera facade guards" {
    var bytes: [3]u8 = @splat(0);
    const frame: c.ra8_camera_frame_t = .{
        .data = &bytes,
        .bytes = 3,
        .stride_bytes = 3,
        .width = 1,
        .height = 1,
        .format = c.k_ra8_camera_format_rgb888,
    };
    const buffer: c.ra8_camera_buffer_t = .{ .data = &bytes, .capacity = bytes.len };
    var source = std.mem.zeroes(c.ra8_camera_source_t);
    var codec = std.mem.zeroes(c.ra8_camera_codec_t);
    var info = std.mem.zeroes(c.ra8_camera_source_info_t);
    var out = std.mem.zeroes(c.ra8_camera_frame_t);

    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_get_info(&source, &info));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_capture(&source, &buffer, &out));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_codec_encode(&codec, &frame, &buffer, &out));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_get_info(&source, null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_capture(&source, null, &out));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_get_info(null, &info));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_capture(&source, &buffer, null));

    var half_info: c.ra8_camera_source_t = .{ .iface = &s_t_no_get_info_iface, .ctx = null };
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_get_info(&half_info, &info));
    var half_capture: c.ra8_camera_source_t = .{ .iface = &s_t_no_capture_iface, .ctx = null };
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_capture(&half_capture, &buffer, &out));

    var fault: TFaultCtx = .{};
    var bound: c.ra8_camera_source_t = .{ .iface = &s_t_fault_source_iface, .ctx = &fault };
    const no_data: c.ra8_camera_buffer_t = .{ .data = null, .capacity = bytes.len };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_capture(&bound, &no_data, &out));
    const empty: c.ra8_camera_buffer_t = .{ .data = &bytes, .capacity = 0 };
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_camera_source_capture(&bound, &empty, &out));
    try std.testing.expectEqual(@as(u32, 0), fault.calls);
}

test "camera codec encode guards" {
    var bytes: [k_t_small_bytes]u8 = @splat(0);
    const frame: c.ra8_camera_frame_t = .{
        .data = &bytes,
        .bytes = k_t_tiny_frame,
        .stride_bytes = k_t_tiny_frame,
        .width = 1,
        .height = 1,
        .format = c.k_ra8_camera_format_rgb888,
    };
    const buffer: c.ra8_camera_buffer_t = .{ .data = &bytes, .capacity = bytes.len };
    var codec = std.mem.zeroes(c.ra8_camera_codec_t);
    var out = std.mem.zeroes(c.ra8_camera_frame_t);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_codec_encode(null, &frame, &buffer, &out));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_codec_encode(&codec, null, &buffer, &out));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_codec_encode(&codec, &frame, null, &out));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_codec_encode(&codec, &frame, &buffer, null));

    var half_codec: c.ra8_camera_codec_t = .{ .iface = &s_t_no_encode_iface, .ctx = null };
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_codec_encode(&half_codec, &frame, &buffer, &out));

    var fault: TFaultCtx = .{};
    var fault_codec: c.ra8_camera_codec_t = .{ .iface = &s_t_fault_codec_iface, .ctx = &fault };
    const bad_input: c.ra8_camera_frame_t = .{
        .data = null,
        .bytes = k_t_tiny_frame,
        .stride_bytes = 0,
        .width = 1,
        .height = 1,
        .format = c.k_ra8_camera_format_jpeg,
    };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_codec_encode(&fault_codec, &bad_input, &buffer, &out));
    try std.testing.expectEqual(@as(u32, 0), fault.calls);

    fault.result = c.k_ra8_err_busy;
    try std.testing.expectEqual(c.k_ra8_err_busy, c.ra8_camera_codec_encode(&fault_codec, &frame, &buffer, &out));
    try std.testing.expectEqual(@as([*c]const u8, null), out.data);

    fault.result = c.k_ra8_ok;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_codec_encode(&fault_codec, &frame, &buffer, &out));
    try std.testing.expectEqual(@as([*c]const u8, null), out.data);
    try std.testing.expectEqual(@as(u32, 2), fault.calls);
}

test "camera CEU diagnostic state" {
    var events: u32 = std.math.maxInt(u32);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_ceu_get_last_events(null, &events));
    var state = std.mem.zeroes(c.ra8_camera_source_ceu_state_t);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_source_ceu_get_last_events(&state, null));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_camera_source_ceu_get_last_events(&state, &events));
    try std.testing.expectEqual(@as(u32, 0), events);
    state.initialized = true;
    state.last_events = k_t_ceu_events;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_source_ceu_get_last_events(&state, &events));
    try std.testing.expectEqual(state.last_events, events);
}

test "camera CEU VBP overrides CPE" {
    c.ra8_fake_mmap_reset();
    const events: u32 = soc.ceu.k_ra8_ceu_evt_vd_error | soc.ceu.k_ra8_ceu_evt_cpe;
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cetcr).* = events;
    soc.ceu.ra8_ceu_reg32(soc.ceu.k_ra8_ceu_off_cdssr).* = 64;

    var state = std.mem.zeroes(c.ra8_camera_source_ceu_state_t);
    state.info.frame_bytes_max = 128;
    state.capture_format = c.k_ra8_ceu_fmt_data_enable;
    state.poll_interval_ms = 1;
    state.poll_attempts = 1;
    state.initialized = true;

    var captured_bytes: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_hw_error, c.priv_cam_ceu_wait_for_frame(&state, &captured_bytes));
    try std.testing.expectEqual(@as(u32, 0), captured_bytes);
    try std.testing.expectEqual(events, state.last_events);
}

test "camera JPEG passthrough" {
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_codec_passthrough_init(null));
    var jpeg = [_]u8{ 0xFF, 0xD8, 0xFF, 0xD9 };
    const input: c.ra8_camera_frame_t = .{
        .data = &jpeg,
        .bytes = jpeg.len,
        .stride_bytes = 0,
        .width = 2,
        .height = 3,
        .format = c.k_ra8_camera_format_jpeg,
    };
    const unused = std.mem.zeroes(c.ra8_camera_buffer_t);
    var codec = std.mem.zeroes(c.ra8_camera_codec_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_codec_passthrough_init(&codec));
    var out = std.mem.zeroes(c.ra8_camera_frame_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_codec_encode(&codec, &input, &unused, &out));
    try std.testing.expectEqual(input.data, out.data);
    try std.testing.expectEqual(input.bytes, out.bytes);

    var rgb: [3]u8 = @splat(0);
    const raw: c.ra8_camera_frame_t = .{
        .data = &rgb,
        .bytes = 3,
        .stride_bytes = 3,
        .width = 1,
        .height = 1,
        .format = c.k_ra8_camera_format_rgb888,
    };
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_camera_codec_encode(&codec, &raw, &unused, &out));
    try std.testing.expectEqual(@as([*c]const u8, null), out.data);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, codec.iface.*.encode.?(codec.ctx, null, &unused, &out));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, codec.iface.*.encode.?(codec.ctx, &input, &unused, null));
    try std.testing.expectEqual(c.k_ra8_ok, codec.iface.*.encode.?(codec.ctx, &input, &unused, &out));
    try std.testing.expectEqual(@as([*c]const u8, &jpeg), out.data);
    try std.testing.expectEqual(input.bytes, out.bytes);
}

test "camera software JPEG backend" {
    var rgb: [k_t_rgb_bytes]u8 = @splat(0);
    var workspace: [k_t_output_rgb_bytes]u8 = @splat(0);
    var jpeg: [k_t_jpeg_cap]u8 = @splat(0);
    fillRgb(&rgb);
    const input = rgbFrame(&rgb);
    const output: c.ra8_camera_buffer_t = .{ .data = &jpeg, .capacity = jpeg.len };
    var codec = std.mem.zeroes(c.ra8_camera_codec_t);
    var state = std.mem.zeroes(c.ra8_camera_codec_jpeg_sw_state_t);
    const cfg = jpegCfg(&workspace, workspace.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_codec_jpeg_sw_init(&codec, &state, &cfg));
    var encoded = std.mem.zeroes(c.ra8_camera_frame_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_codec_encode(&codec, &input, &output, &encoded));
    try std.testing.expectEqual(@as([*c]const u8, &jpeg), encoded.data);
    try std.testing.expectEqual(c.k_ra8_camera_format_jpeg, encoded.format);
    try std.testing.expect(encoded.bytes > 4);
    try std.testing.expectEqual(@as(u8, 0xFF), jpeg[0]);
    try std.testing.expectEqual(@as(u8, 0xD8), jpeg[1]);
    var width: u16 = 0;
    var height: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_jpeg_sw_get_dimensions(&jpeg, encoded.bytes, &width, &height));
    try std.testing.expectEqual(k_t_output_width, width);
    try std.testing.expectEqual(k_t_output_height, height);

    try internalTestJpegSwBackendMore(&codec, &input, &output, &jpeg);
}

test "camera software JPEG guards" {
    var codec = std.mem.zeroes(c.ra8_camera_codec_t);
    var state = std.mem.zeroes(c.ra8_camera_codec_jpeg_sw_state_t);
    var workspace: [k_t_output_rgb_bytes]u8 = @splat(0);
    var cfg = jpegCfg(&workspace, workspace.len);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_codec_jpeg_sw_init(null, &state, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_codec_jpeg_sw_init(&codec, &state, null));
    cfg.quality = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_codec_jpeg_sw_init(&codec, &state, &cfg));
    cfg = jpegCfg(&workspace, workspace.len - 1);
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_camera_codec_jpeg_sw_init(&codec, &state, &cfg));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_codec_jpeg_sw_init(&codec, null, &cfg));
    cfg = jpegCfg(null, workspace.len);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_codec_jpeg_sw_init(&codec, &state, &cfg));
    cfg = jpegCfg(&workspace, workspace.len);
    cfg.quality = k_t_bad_quality;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_codec_jpeg_sw_init(&codec, &state, &cfg));
    cfg = jpegCfg(&workspace, workspace.len);
    cfg.output_width = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_codec_jpeg_sw_init(&codec, &state, &cfg));
    cfg = jpegCfg(&workspace, workspace.len);
    cfg.output_height = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_camera_codec_jpeg_sw_init(&codec, &state, &cfg));

    cfg = jpegCfg(&workspace, workspace.len);
    cfg.output_width = k_t_wrap_width;
    cfg.output_height = k_t_wrap_height;
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_camera_codec_jpeg_sw_init(&codec, &state, &cfg));
    try std.testing.expectEqual(@as([*c]const c.ra8_camera_codec_iface_t, null), codec.iface);

    cfg = jpegCfg(&workspace, workspace.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_codec_jpeg_sw_init(&codec, &state, &cfg));

    var raw: [k_t_rgb_bytes]u8 = @splat(0);
    var jpeg: [k_t_jpeg_cap]u8 = @splat(0);
    const output: c.ra8_camera_buffer_t = .{ .data = &jpeg, .capacity = jpeg.len };
    const input: c.ra8_camera_frame_t = .{
        .data = &raw,
        .bytes = 4,
        .stride_bytes = 0,
        .width = 1,
        .height = 1,
        .format = c.k_ra8_camera_format_jpeg,
    };
    var encoded = std.mem.zeroes(c.ra8_camera_frame_t);
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_camera_codec_encode(&codec, &input, &output, &encoded));
}

test "camera software JPEG encode guards" {
    var rgb: [k_t_rgb_bytes]u8 = @splat(0);
    var workspace: [k_t_output_rgb_bytes]u8 = @splat(0);
    var jpeg: [k_t_jpeg_cap]u8 = @splat(0);
    fillRgb(&rgb);
    const input = rgbFrame(&rgb);
    const output: c.ra8_camera_buffer_t = .{ .data = &jpeg, .capacity = jpeg.len };
    var codec = std.mem.zeroes(c.ra8_camera_codec_t);
    var state = std.mem.zeroes(c.ra8_camera_codec_jpeg_sw_state_t);
    const cfg = jpegCfg(&workspace, workspace.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_codec_jpeg_sw_init(&codec, &state, &cfg));

    var out = std.mem.zeroes(c.ra8_camera_frame_t);
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, codec.iface.*.encode.?(null, &input, &output, &out));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, codec.iface.*.encode.?(codec.ctx, null, &output, &out));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, codec.iface.*.encode.?(codec.ctx, &input, null, &out));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, codec.iface.*.encode.?(codec.ctx, &input, &output, null));

    const no_data: c.ra8_camera_buffer_t = .{ .data = null, .capacity = jpeg.len };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_codec_encode(&codec, &input, &no_data, &out));
    const empty: c.ra8_camera_buffer_t = .{ .data = &jpeg, .capacity = 0 };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_camera_codec_encode(&codec, &input, &empty, &out));
    try std.testing.expectEqual(@as([*c]const u8, null), out.data);
    try std.testing.expectEqual(@as(u8, 0), workspace[1]);
}

test "camera software JPEG colour clamp" {
    var uyvy: [k_t_uyvy_bytes]u8 = @splat(0);
    var workspace: [k_t_output_rgb_bytes]u8 = @splat(0);
    var jpeg: [k_t_jpeg_cap]u8 = @splat(0);
    var i: usize = 0;
    while (i < uyvy.len) : (i += 2) {
        uyvy[i] = k_t_chroma_extreme;
        uyvy[i + 1] = k_t_luma_sub_black;
    }
    const stride: u32 = k_t_odd_sample_width * 2;
    const input: c.ra8_camera_frame_t = .{
        .data = &uyvy,
        .bytes = stride * k_t_height,
        .stride_bytes = stride,
        .width = @intCast(k_t_odd_sample_width),
        .height = @intCast(k_t_height),
        .format = c.k_ra8_camera_format_uyvy422,
    };
    const output: c.ra8_camera_buffer_t = .{ .data = &jpeg, .capacity = jpeg.len };
    var codec = std.mem.zeroes(c.ra8_camera_codec_t);
    var state = std.mem.zeroes(c.ra8_camera_codec_jpeg_sw_state_t);
    const cfg = jpegCfg(&workspace, workspace.len);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_codec_jpeg_sw_init(&codec, &state, &cfg));

    var encoded = std.mem.zeroes(c.ra8_camera_frame_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_codec_encode(&codec, &input, &output, &encoded));
    i = 0;
    while (i < k_t_output_rgb_bytes) : (i += k_t_rgb_triple) {
        try std.testing.expectEqual(k_t_clamp_red, workspace[i]);
        try std.testing.expectEqual(k_t_clamp_green, workspace[i + 1]);
        try std.testing.expectEqual(k_t_clamp_blue, workspace[i + 2]);
    }
}

test "camera stream bridge" {
    var jpeg = [_]u8{ 0xFF, 0xD8, 1, 2, 3, 4, 0xFF, 0xD9, 9 };
    const input: c.ra8_camera_frame_t = .{
        .data = &jpeg,
        .bytes = jpeg.len,
        .stride_bytes = 0,
        .width = 4,
        .height = 4,
        .format = c.k_ra8_camera_format_jpeg,
    };
    const unused = std.mem.zeroes(c.ra8_camera_buffer_t);
    var codec = std.mem.zeroes(c.ra8_camera_codec_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_camera_codec_passthrough_init(&codec));

    var sink_bytes: [32]u8 = @splat(0);
    var sink_state = std.mem.zeroes(c.ra8_io_stream_ram_state_t);
    var stream = std.mem.zeroes(c.ra8_io_stream_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_stream_ram_init(&stream, &sink_state, &sink_bytes, sink_bytes.len),
    );
    var written: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_camera_codec_encode_to_stream(&codec, &input, &unused, &stream, &written),
    );
    try std.testing.expectEqual(@as(u32, jpeg.len), written);
    try std.testing.expectEqualSlices(u8, &jpeg, sink_bytes[0..jpeg.len]);

    var tiny_bytes: [k_t_stream_tiny]u8 = @splat(0);
    var tiny_state = std.mem.zeroes(c.ra8_io_stream_ram_state_t);
    var tiny_stream = std.mem.zeroes(c.ra8_io_stream_t);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_io_stream_ram_init(&tiny_stream, &tiny_state, &tiny_bytes, tiny_bytes.len),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_camera_codec_encode_to_stream(&codec, &input, &unused, &tiny_stream, &written),
    );
    try std.testing.expectEqual(k_t_stream_tiny, written);

    written = k_t_written_sentinel;
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_camera_codec_encode_to_stream(&codec, &input, &unused, null, &written),
    );
    try std.testing.expectEqual(k_t_written_sentinel, written);

    var unbound = std.mem.zeroes(c.ra8_camera_codec_t);
    try std.testing.expectEqual(
        c.k_ra8_err_not_initialized,
        c.ra8_camera_codec_encode_to_stream(&unbound, &input, &unused, &stream, &written),
    );
    try std.testing.expectEqual(@as(u32, 0), written);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_camera_codec_encode_to_stream(&codec, &input, &unused, &stream, null),
    );
    try std.testing.expectEqualSlices(u8, &jpeg, sink_bytes[jpeg.len..][0..jpeg.len]);
}
