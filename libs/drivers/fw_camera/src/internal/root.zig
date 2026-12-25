//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure camera policy, with no externs and no ABI surface: the frame geometry
//! rules the facade enforces, the post-dispatch capture contract, the
//! fixed-frame replay bound, the software-JPEG configuration bounds, BT.601
//! limited-range colour conversion, and nearest-neighbour sampling into a
//! caller-owned packed-RGB workspace.

const std = @import("std");

/// `fw_camera_format_t` values. Kept as raw bytes rather than a Zig enum: the
/// format arrives inside a caller-built descriptor, so an out-of-range byte
/// must stay rejectable instead of being undefined (the same rule the
/// `fw_batt`, `ra8_mpu` and `fw_lsm6dso` ports follow for enum-by-value).
pub const format = struct {
    pub const rgb888: u8 = 0;
    pub const uyvy422: u8 = 1;
    pub const jpeg: u8 = 2;
};

/// `fw_camera_buffer_t`: caller-owned writable byte span.
pub const Buffer = extern struct {
    data: ?[*]u8 = null,
    capacity: u32 = 0,
};

/// `fw_camera_frame_t`: immutable view of one captured or encoded image.
pub const Frame = extern struct {
    data: ?[*]const u8 = null,
    bytes: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
};

/// `fw_camera_source_info_t`: native geometry plus the worst-case capture bound.
pub const Info = extern struct {
    frame_bytes_max: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
};

const ptr_bytes = @sizeOf(usize);

comptime {
    // The C ABI layouts, asserted on every target the archive is built for.
    std.debug.assert(@offsetOf(Frame, "data") == 0);
    std.debug.assert(@offsetOf(Frame, "bytes") == ptr_bytes);
    std.debug.assert(@offsetOf(Frame, "stride_bytes") == ptr_bytes + 4);
    std.debug.assert(@offsetOf(Frame, "width") == ptr_bytes + 8);
    std.debug.assert(@offsetOf(Frame, "height") == ptr_bytes + 10);
    std.debug.assert(@offsetOf(Frame, "format") == ptr_bytes + 12);
    std.debug.assert(@sizeOf(Frame) == std.mem.alignForward(usize, ptr_bytes + 13, ptr_bytes));

    std.debug.assert(@offsetOf(Buffer, "data") == 0);
    std.debug.assert(@offsetOf(Buffer, "capacity") == ptr_bytes);
    std.debug.assert(@sizeOf(Buffer) == ptr_bytes * 2);

    std.debug.assert(@offsetOf(Info, "frame_bytes_max") == 0);
    std.debug.assert(@offsetOf(Info, "stride_bytes") == 4);
    std.debug.assert(@offsetOf(Info, "width") == 8);
    std.debug.assert(@offsetOf(Info, "height") == 10);
    std.debug.assert(@offsetOf(Info, "format") == 12);
    std.debug.assert(@sizeOf(Info) == 16);
}

/// Outcome of the packed-row-size lookup. The two rejections share one
/// `ra8_err_t` in the C, but stay separate here so each is independently
/// reachable in a test.
const RowBytes = union(enum) {
    bytes: u32,
    unsupported_format,
    odd_uyvy_width,
};

/// Minimum bytes in one tightly packed uncompressed row.
///
/// JPEG is not a row format and is reported as unsupported: the caller reaches
/// this only after the compressed branch has been taken.
fn rowBytesOf(pixel_format: u8, width: u16) RowBytes {
    if (pixel_format == format.rgb888) {
        return .{ .bytes = @as(u32, width) * 3 };
    }
    if (pixel_format == format.uyvy422) {
        if ((width & 1) != 0) {
            return .odd_uyvy_width;
        }
        return .{ .bytes = @as(u32, width) * 2 };
    }
    return .unsupported_format;
}

/// Every way a frame view can fail validation, in the order the C tests them.
pub const FrameFault = enum {
    ok,
    null_data,
    zero_width,
    zero_height,
    jpeg_zero_bytes,
    jpeg_stride_set,
    unsupported_format,
    odd_uyvy_width,
    stride_short,
    height_overflows_stride,
    bytes_short,
};

/// `fw_camera_frame_validate` minus its NULL-handle guard, which the ABI owns.
pub fn validateFrame(frame: Frame) FrameFault {
    if (frame.data == null) {
        return .null_data;
    }
    if (frame.width == 0) {
        return .zero_width;
    }
    if (frame.height == 0) {
        return .zero_height;
    }
    if (frame.format == format.jpeg) {
        if (frame.bytes == 0) {
            return .jpeg_zero_bytes;
        }
        if (frame.stride_bytes != 0) {
            return .jpeg_stride_set;
        }
        return .ok;
    }
    const row = switch (rowBytesOf(frame.format, frame.width)) {
        .bytes => |value| value,
        .unsupported_format => return .unsupported_format,
        .odd_uyvy_width => return .odd_uyvy_width,
    };
    if (frame.stride_bytes < row) {
        return .stride_short;
    }
    // `row` is at least 3 for any accepted format and width, so the stride is
    // never zero here and the division below cannot fault.
    if (@as(u32, frame.height) > std.math.maxInt(u32) / frame.stride_bytes) {
        return .height_overflows_stride;
    }
    if (frame.bytes < frame.stride_bytes * @as(u32, frame.height)) {
        return .bytes_short;
    }
    return .ok;
}

/// Capture-buffer rejections, judged after the source handle and before dispatch.
pub const BufferFault = enum { ok, null_data, zero_capacity };

/// The two capture-buffer guards `fw_camera_source_capture` applies.
pub fn captureBufferFault(has_data: bool, capacity: u32) BufferFault {
    if (!has_data) {
        return .null_data;
    }
    if (capacity == 0) {
        return .zero_capacity;
    }
    return .ok;
}

/// Contract violations only a misbehaving source backend can produce.
pub const CaptureFault = enum { ok, alias_mismatch, bytes_exceed_capacity };

/// The post-dispatch contract: a capture must alias the supplied buffer and
/// must not claim more bytes than the buffer holds.
pub fn capturePostFault(out_addr: usize, buffer_addr: usize, out_bytes: u32, capacity: u32) CaptureFault {
    if (out_addr != buffer_addr) {
        return .alias_mismatch;
    }
    if (out_bytes > capacity) {
        return .bytes_exceed_capacity;
    }
    return .ok;
}

/// Whether a capture buffer can hold the fixed frame a memory source replays.
pub fn memoryCapacityFits(capacity: u32, frame_bytes: u32) bool {
    return capacity >= frame_bytes;
}

/// Legal `fw_jpeg_sw` quality bounds, mirrored from `fw_jpeg_sw`.
const jpeg_quality_min: u8 = 1;
const jpeg_quality_max: u8 = 100;

/// Every way a software-JPEG configuration can be rejected, in the C's order.
pub const JpegCfgFault = enum {
    ok,
    null_workspace,
    quality_below_min,
    quality_above_max,
    zero_output_width,
    zero_output_height,
    geometry_overflows,
    workspace_short,
};

/// `fw_camera_codec_jpeg_sw_init`'s configuration rules.
///
/// The overflow guard is not redundant with the capacity guard: for a 23307 by
/// 61426 output the packed size passes 2^32 by 50 bytes, so a wrapped product
/// would be compared against 50 and accepted.
pub fn validateJpegCfg(
    has_workspace: bool,
    quality: u8,
    output_width: u16,
    output_height: u16,
    workspace_capacity: u32,
) JpegCfgFault {
    if (!has_workspace) {
        return .null_workspace;
    }
    if (quality < jpeg_quality_min) {
        return .quality_below_min;
    }
    if (quality > jpeg_quality_max) {
        return .quality_above_max;
    }
    if (output_width == 0) {
        return .zero_output_width;
    }
    if (output_height == 0) {
        return .zero_output_height;
    }
    const row_bytes = @as(u32, output_width) * 3;
    if (@as(u32, output_height) > std.math.maxInt(u32) / row_bytes) {
        return .geometry_overflows;
    }
    if (workspace_capacity < row_bytes * @as(u32, output_height)) {
        return .workspace_short;
    }
    return .ok;
}

/// Packed-RGB bytes one configured output image occupies. Only meaningful for
/// a configuration ::validateJpegCfg accepted, where it cannot overflow.
fn jpegWorkspaceBytes(output_width: u16, output_height: u16) u32 {
    return @as(u32, output_width) * 3 * @as(u32, output_height);
}

/// BT.601 limited-range fixed-point conversion constants.
const color = struct {
    pub const luma_black: i32 = 16;
    pub const chroma_mid: i32 = 128;
    pub const luma_scale: i32 = 298;
    pub const red_cr: i32 = 409;
    pub const green_cb: i32 = 100;
    pub const green_cr: i32 = 208;
    pub const blue_cb: i32 = 516;
    pub const rounding: i32 = 128;
    pub const shift: u5 = 8;
    pub const u8_max: i32 = 255;
};

/// Saturate a completed fixed-point channel calculation into one byte.
fn clampByte(component: i32) u8 {
    if (component < 0) {
        return 0;
    }
    if (component > color.u8_max) {
        return @intCast(color.u8_max);
    }
    return @intCast(component);
}

/// Convert one limited-range YCbCr pixel to packed RGB888.
fn ycbcrToRgb(y: u8, cb: u8, cr: u8) [3]u8 {
    var luma = @as(i32, y) - color.luma_black;
    if (luma < 0) {
        luma = 0;
    }
    const blue_delta = @as(i32, cb) - color.chroma_mid;
    const red_delta = @as(i32, cr) - color.chroma_mid;
    return .{
        clampByte((color.luma_scale * luma + color.red_cr * red_delta + color.rounding) >> color.shift),
        clampByte((color.luma_scale * luma - color.green_cb * blue_delta -
            color.green_cr * red_delta + color.rounding) >> color.shift),
        clampByte((color.luma_scale * luma + color.blue_cb * blue_delta + color.rounding) >> color.shift),
    };
}

/// Byte offset of one packed RGB888 pixel.
///
/// Wrapping arithmetic throughout, because the C's `uint32_t` address maths
/// wraps and a validated frame is what keeps it in range; plain Zig operators
/// would panic instead of reproducing that.
fn rgbOffset(stride_bytes: u32, x: u32, y: u32) u32 {
    return (y *% stride_bytes) +% (x *% 3);
}

/// Byte offset of the UYVY chroma pair holding column `x`.
fn uyvyPairOffset(stride_bytes: u32, x: u32, y: u32) u32 {
    return (y *% stride_bytes) +% ((x & ~@as(u32, 1)) *% 2);
}

/// Offset of the luma byte inside a UYVY chroma pair: Y0 for an even column,
/// Y1 for an odd one.
fn uyvyLumaOffset(x: u32) u32 {
    return if ((x & 1) == 0) 1 else 3;
}

/// Nearest-neighbour source coordinate for one configured output coordinate.
fn sourceCoord(out_index: u32, source_extent: u16, out_extent: u32) u32 {
    if (out_extent == 0) return 0;
    return @intCast((@as(u64, out_index) * @as(u64, source_extent)) / @as(u64, out_extent));
}

/// Byte offset of one pixel in the packed-RGB workspace.
fn workspaceOffset(x: u32, y: u32, out_width: u32) usize {
    return ((@as(usize, y) * @as(usize, out_width)) + @as(usize, x)) * 3;
}

/// Read one source pixel as packed RGB888, decoding UYVY through its shared
/// chroma pair when the input is not already RGB.
fn readRgb(data: [*]const u8, pixel_format: u8, stride_bytes: u32, x: u32, y: u32) [3]u8 {
    if (pixel_format == format.rgb888) {
        const offset = rgbOffset(stride_bytes, x, y);
        return .{ data[offset], data[offset + 1], data[offset + 2] };
    }
    const pair = uyvyPairOffset(stride_bytes, x, y);
    const luma = uyvyLumaOffset(x);
    return ycbcrToRgb(data[pair + luma], data[pair], data[pair + 2]);
}

/// Nearest-neighbour sample a whole input frame into the packed-RGB workspace.
pub fn prepareRgb(
    data: [*]const u8,
    pixel_format: u8,
    stride_bytes: u32,
    in_width: u16,
    in_height: u16,
    workspace: [*]u8,
    out_width: u16,
    out_height: u16,
) void {
    const columns: u32 = out_width;
    const rows: u32 = out_height;
    var y: u32 = 0;
    while (y < rows) : (y += 1) {
        const source_y = sourceCoord(y, in_height, rows);
        var x: u32 = 0;
        while (x < columns) : (x += 1) {
            const source_x = sourceCoord(x, in_width, columns);
            const pixel = readRgb(data, pixel_format, stride_bytes, source_x, source_y);
            const offset = workspaceOffset(x, y, columns);
            workspace[offset] = pixel[0];
            workspace[offset + 1] = pixel[1];
            workspace[offset + 2] = pixel[2];
        }
    }
}

const core = @This();

const rgb888 = core.format.rgb888;
const uyvy422 = core.format.uyvy422;
const jpeg = core.format.jpeg;

var pixels: [16 * 16 * 3]u8 = undefined;

fn rgbFrame() core.Frame {
    return .{
        .data = &pixels,
        .bytes = 16 * 16 * 3,
        .stride_bytes = 16 * 3,
        .width = 16,
        .height = 16,
        .format = rgb888,
    };
}

test "row bytes: rgb888 is three bytes per pixel" {
    try std.testing.expectEqual(@as(u32, 48), core.rowBytesOf(rgb888, 16).bytes);
    try std.testing.expectEqual(@as(u32, 3), core.rowBytesOf(rgb888, 1).bytes);
}

test "row bytes: uyvy422 is two bytes per pixel and needs an even width" {
    try std.testing.expectEqual(@as(u32, 32), core.rowBytesOf(uyvy422, 16).bytes);
    try std.testing.expectEqual(core.RowBytes.odd_uyvy_width, core.rowBytesOf(uyvy422, 15));
    try std.testing.expectEqual(core.RowBytes.odd_uyvy_width, core.rowBytesOf(uyvy422, 1));
}

test "row bytes: jpeg and every unknown byte are unsupported row formats" {
    try std.testing.expectEqual(core.RowBytes.unsupported_format, core.rowBytesOf(jpeg, 16));
    var value: u8 = 3;
    while (value < 255) : (value += 1) {
        try std.testing.expectEqual(core.RowBytes.unsupported_format, core.rowBytesOf(value, 16));
    }
    try std.testing.expectEqual(core.RowBytes.unsupported_format, core.rowBytesOf(255, 16));
}

test "row bytes: widest uyvy and rgb rows do not overflow" {
    try std.testing.expectEqual(@as(u32, 65534 * 2), core.rowBytesOf(uyvy422, 65534).bytes);
    try std.testing.expectEqual(@as(u32, 65535 * 3), core.rowBytesOf(rgb888, 65535).bytes);
}

test "validate: the packed rgb fixture is the accepted baseline" {
    try std.testing.expectEqual(core.FrameFault.ok, core.validateFrame(rgbFrame()));
}

test "validate: absent bytes are the first rejection" {
    var frame = rgbFrame();
    frame.data = null;
    try std.testing.expectEqual(core.FrameFault.null_data, core.validateFrame(frame));
    // Absent bytes are judged before zero geometry.
    frame.width = 0;
    frame.height = 0;
    try std.testing.expectEqual(core.FrameFault.null_data, core.validateFrame(frame));
}

test "validate: zero width is judged before zero height" {
    var frame = rgbFrame();
    frame.width = 0;
    try std.testing.expectEqual(core.FrameFault.zero_width, core.validateFrame(frame));
    frame.height = 0;
    try std.testing.expectEqual(core.FrameFault.zero_width, core.validateFrame(frame));
    frame = rgbFrame();
    frame.height = 0;
    try std.testing.expectEqual(core.FrameFault.zero_height, core.validateFrame(frame));
}

test "validate: a jpeg frame needs bytes and no stride" {
    var frame = core.Frame{
        .data = &pixels,
        .bytes = 2,
        .stride_bytes = 0,
        .width = 1,
        .height = 1,
        .format = jpeg,
    };
    try std.testing.expectEqual(core.FrameFault.ok, core.validateFrame(frame));
    frame.bytes = 0;
    try std.testing.expectEqual(core.FrameFault.jpeg_zero_bytes, core.validateFrame(frame));
    frame.bytes = 2;
    frame.stride_bytes = 1;
    try std.testing.expectEqual(core.FrameFault.jpeg_stride_set, core.validateFrame(frame));
    // A zero byte count is judged before a set stride.
    frame.bytes = 0;
    try std.testing.expectEqual(core.FrameFault.jpeg_zero_bytes, core.validateFrame(frame));
}

test "validate: an unknown format is rejected only after the geometry guards" {
    var frame = rgbFrame();
    frame.format = 99;
    try std.testing.expectEqual(core.FrameFault.unsupported_format, core.validateFrame(frame));
    frame.width = 0;
    try std.testing.expectEqual(core.FrameFault.zero_width, core.validateFrame(frame));
}

test "validate: an odd uyvy width is its own rejection" {
    const frame = core.Frame{
        .data = &pixels,
        .bytes = 16 * 16 * 2,
        .stride_bytes = 16 * 2,
        .width = 15,
        .height = 16,
        .format = uyvy422,
    };
    try std.testing.expectEqual(core.FrameFault.odd_uyvy_width, core.validateFrame(frame));
}

test "validate: a stride shorter than one packed row is rejected" {
    var frame = rgbFrame();
    frame.stride_bytes -= 1;
    try std.testing.expectEqual(core.FrameFault.stride_short, core.validateFrame(frame));
    frame.stride_bytes = 0;
    try std.testing.expectEqual(core.FrameFault.stride_short, core.validateFrame(frame));
}

test "validate: a stride whose row product wraps is rejected before the byte check" {
    const frame = core.Frame{
        .data = &pixels,
        .bytes = std.math.maxInt(u32),
        .stride_bytes = 0x80000000,
        .width = 16,
        .height = 4,
        .format = rgb888,
    };
    try std.testing.expectEqual(core.FrameFault.height_overflows_stride, core.validateFrame(frame));
    // maxInt(u32) / 0x80000000 is 1, so a single row is the whole budget: at
    // the boundary the product still fits and the byte count decides instead.
    const edge = core.Frame{
        .data = &pixels,
        .bytes = std.math.maxInt(u32),
        .stride_bytes = 0x80000000,
        .width = 16,
        .height = 1,
        .format = rgb888,
    };
    try std.testing.expectEqual(core.FrameFault.ok, core.validateFrame(edge));
    var short = edge;
    short.bytes = 0x7FFFFFFF;
    try std.testing.expectEqual(core.FrameFault.bytes_short, core.validateFrame(short));
}

test "validate: the byte count must cover every row" {
    var frame = rgbFrame();
    frame.bytes -= 1;
    try std.testing.expectEqual(core.FrameFault.bytes_short, core.validateFrame(frame));
    frame = rgbFrame();
    frame.bytes += 1;
    try std.testing.expectEqual(core.FrameFault.ok, core.validateFrame(frame));
}

test "validate: a uyvy frame with a generous stride is accepted" {
    const frame = core.Frame{
        .data = &pixels,
        .bytes = 16 * 40,
        .stride_bytes = 40,
        .width = 16,
        .height = 16,
        .format = uyvy422,
    };
    try std.testing.expectEqual(core.FrameFault.ok, core.validateFrame(frame));
}

test "capture buffer: absent bytes are judged before a zero capacity" {
    try std.testing.expectEqual(core.BufferFault.ok, core.captureBufferFault(true, 1));
    try std.testing.expectEqual(core.BufferFault.null_data, core.captureBufferFault(false, 16));
    try std.testing.expectEqual(core.BufferFault.null_data, core.captureBufferFault(false, 0));
    try std.testing.expectEqual(core.BufferFault.zero_capacity, core.captureBufferFault(true, 0));
}

test "capture contract: the frame must alias the buffer and fit inside it" {
    try std.testing.expectEqual(core.CaptureFault.ok, core.capturePostFault(0x1000, 0x1000, 16, 16));
    try std.testing.expectEqual(core.CaptureFault.alias_mismatch, core.capturePostFault(0x1004, 0x1000, 16, 16));
    try std.testing.expectEqual(core.CaptureFault.bytes_exceed_capacity, core.capturePostFault(0x1000, 0x1000, 17, 16));
    // The alias is judged first, so a doubly-faulty capture reports it.
    try std.testing.expectEqual(core.CaptureFault.alias_mismatch, core.capturePostFault(0, 0x1000, 17, 16));
}

test "memory source: the capture buffer must hold the whole fixed frame" {
    try std.testing.expect(core.memoryCapacityFits(36, 36));
    try std.testing.expect(core.memoryCapacityFits(40, 36));
    try std.testing.expect(!core.memoryCapacityFits(35, 36));
}

test "jpeg cfg: a valid configuration is the accepted baseline" {
    try std.testing.expectEqual(core.JpegCfgFault.ok, core.validateJpegCfg(true, 75, 8, 8, 8 * 8 * 3));
}

test "jpeg cfg: the workspace pointer is judged first" {
    try std.testing.expectEqual(core.JpegCfgFault.null_workspace, core.validateJpegCfg(false, 75, 8, 8, 192));
    try std.testing.expectEqual(core.JpegCfgFault.null_workspace, core.validateJpegCfg(false, 0, 0, 0, 0));
}

test "jpeg cfg: both quality bounds are enforced" {
    try std.testing.expectEqual(core.JpegCfgFault.quality_below_min, core.validateJpegCfg(true, 0, 8, 8, 192));
    try std.testing.expectEqual(core.JpegCfgFault.ok, core.validateJpegCfg(true, core.jpeg_quality_min, 8, 8, 192));
    try std.testing.expectEqual(core.JpegCfgFault.ok, core.validateJpegCfg(true, core.jpeg_quality_max, 8, 8, 192));
    try std.testing.expectEqual(core.JpegCfgFault.quality_above_max, core.validateJpegCfg(true, 101, 8, 8, 192));
    try std.testing.expectEqual(core.JpegCfgFault.quality_above_max, core.validateJpegCfg(true, 255, 8, 8, 192));
}

test "jpeg cfg: zero output width is judged before zero height" {
    try std.testing.expectEqual(core.JpegCfgFault.zero_output_width, core.validateJpegCfg(true, 75, 0, 8, 192));
    try std.testing.expectEqual(core.JpegCfgFault.zero_output_width, core.validateJpegCfg(true, 75, 0, 0, 192));
    try std.testing.expectEqual(core.JpegCfgFault.zero_output_height, core.validateJpegCfg(true, 75, 8, 0, 192));
}

test "jpeg cfg: the overflow guard catches geometry the capacity check would accept" {
    // 23307 * 3 * 61426 passes 2^32 by 50 bytes, so a wrapped product would be
    // compared against 50 and a 192-byte workspace would look sufficient.
    try std.testing.expectEqual(
        core.JpegCfgFault.geometry_overflows,
        core.validateJpegCfg(true, 75, 23307, 61426, 192),
    );
    try std.testing.expectEqual(
        core.JpegCfgFault.workspace_short,
        core.validateJpegCfg(true, 75, 23307, 61425, 192),
    );
}

test "jpeg cfg: the workspace must cover the packed output image" {
    try std.testing.expectEqual(core.JpegCfgFault.workspace_short, core.validateJpegCfg(true, 75, 8, 8, 191));
    try std.testing.expectEqual(core.JpegCfgFault.ok, core.validateJpegCfg(true, 75, 8, 8, 191 + 1));
    try std.testing.expectEqual(@as(u32, 192), core.jpegWorkspaceBytes(8, 8));
}

test "clamp: saturates below zero and above 255 and passes the range through" {
    try std.testing.expectEqual(@as(u8, 0), core.clampByte(-1));
    try std.testing.expectEqual(@as(u8, 0), core.clampByte(std.math.minInt(i32)));
    try std.testing.expectEqual(@as(u8, 0), core.clampByte(0));
    try std.testing.expectEqual(@as(u8, 255), core.clampByte(255));
    try std.testing.expectEqual(@as(u8, 255), core.clampByte(256));
    try std.testing.expectEqual(@as(u8, 255), core.clampByte(std.math.maxInt(i32)));
    var value: i32 = 0;
    while (value <= 255) : (value += 1) {
        try std.testing.expectEqual(@as(u8, @intCast(value)), core.clampByte(value));
    }
}

test "ycbcr: neutral chroma reproduces the limited-range luma ramp" {
    try std.testing.expectEqual([3]u8{ 0, 0, 0 }, core.ycbcrToRgb(16, 128, 128));
    try std.testing.expectEqual([3]u8{ 255, 255, 255 }, core.ycbcrToRgb(235, 128, 128));
    const mid = core.ycbcrToRgb(126, 128, 128);
    try std.testing.expectEqual(mid[0], mid[1]);
    try std.testing.expectEqual(mid[1], mid[2]);
}

test "ycbcr: the clamp fixture saturates in all three directions at once" {
    // Luma below the limited-range floor with both chroma samples at maximum:
    // the luma floor, the low green clamp, and the high blue clamp all fire.
    try std.testing.expectEqual([3]u8{ 203, 0, 255 }, core.ycbcrToRgb(0, 255, 255));
    // The floor means every sub-black luma produces the same pixel.
    try std.testing.expectEqual(core.ycbcrToRgb(0, 255, 255), core.ycbcrToRgb(16, 255, 255));
}

test "ycbcr: minimum chroma drives green high and blue to the floor" {
    // Full luma with both chroma samples at zero: green saturates high, blue
    // clamps at the floor, and red keeps its unsaturated fixed-point value.
    try std.testing.expectEqual([3]u8{ 50, 255, 0 }, core.ycbcrToRgb(235, 0, 0));
}

test "offsets: rgb, uyvy pair, and luma selection" {
    try std.testing.expectEqual(@as(u32, 0), core.rgbOffset(48, 0, 0));
    try std.testing.expectEqual(@as(u32, 51), core.rgbOffset(48, 1, 1));
    try std.testing.expectEqual(@as(u32, 0), core.uyvyPairOffset(32, 0, 0));
    try std.testing.expectEqual(@as(u32, 0), core.uyvyPairOffset(32, 1, 0));
    try std.testing.expectEqual(@as(u32, 4), core.uyvyPairOffset(32, 2, 0));
    try std.testing.expectEqual(@as(u32, 36), core.uyvyPairOffset(32, 2, 1));
    try std.testing.expectEqual(@as(u32, 1), core.uyvyLumaOffset(0));
    try std.testing.expectEqual(@as(u32, 3), core.uyvyLumaOffset(1));
    try std.testing.expectEqual(@as(u32, 1), core.uyvyLumaOffset(2));
    try std.testing.expectEqual(@as(u32, 3), core.uyvyLumaOffset(3));
}

test "offsets: address arithmetic wraps instead of trapping" {
    try std.testing.expectEqual(@as(u32, 0), core.rgbOffset(0x80000000, 0, 2));
    try std.testing.expectEqual(@as(u32, 6), core.rgbOffset(0x80000000, 2, 2));
    try std.testing.expectEqual(@as(u32, 0), core.uyvyPairOffset(0x80000000, 0, 2));
}

test "sampling: nearest-neighbour source coordinates and workspace offsets" {
    try std.testing.expectEqual(@as(u32, 0), core.sourceCoord(0, 16, 8));
    try std.testing.expectEqual(@as(u32, 2), core.sourceCoord(1, 16, 8));
    try std.testing.expectEqual(@as(u32, 14), core.sourceCoord(7, 16, 8));
    // A non-multiple input width is what makes a sampled column odd, the only
    // route to the second luma of a UYVY chroma pair.
    try std.testing.expectEqual(@as(u32, 1), core.sourceCoord(1, 12, 8));
    try std.testing.expectEqual(@as(u32, 3), core.sourceCoord(2, 12, 8));
    try std.testing.expectEqual(@as(usize, 0), core.workspaceOffset(0, 0, 8));
    try std.testing.expectEqual(@as(usize, 3), core.workspaceOffset(1, 0, 8));
    try std.testing.expectEqual(@as(usize, 24), core.workspaceOffset(0, 1, 8));
    try std.testing.expectEqual(@as(usize, 189), core.workspaceOffset(7, 7, 8));
}

test "read: rgb888 returns the packed triple at the row offset" {
    var bytes = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12 };
    try std.testing.expectEqual([3]u8{ 1, 2, 3 }, core.readRgb(&bytes, rgb888, 6, 0, 0));
    try std.testing.expectEqual([3]u8{ 4, 5, 6 }, core.readRgb(&bytes, rgb888, 6, 1, 0));
    try std.testing.expectEqual([3]u8{ 7, 8, 9 }, core.readRgb(&bytes, rgb888, 6, 0, 1));
}

test "read: uyvy selects y0 for even columns and y1 for odd ones" {
    // Cb Y0 Cr Y1 with neutral chroma, so the result is the luma ramp.
    var bytes = [_]u8{ 128, 16, 128, 235 };
    try std.testing.expectEqual([3]u8{ 0, 0, 0 }, core.readRgb(&bytes, uyvy422, 4, 0, 0));
    try std.testing.expectEqual([3]u8{ 255, 255, 255 }, core.readRgb(&bytes, uyvy422, 4, 1, 0));
}

test "prepare: a flat rgb input fills the whole workspace with one pixel" {
    var source: [4 * 4 * 3]u8 = undefined;
    var index: usize = 0;
    while (index < source.len) : (index += 3) {
        source[index] = 10;
        source[index + 1] = 20;
        source[index + 2] = 30;
    }
    var workspace: [2 * 2 * 3]u8 = @splat(0);
    core.prepareRgb(&source, rgb888, 4 * 3, 4, 4, &workspace, 2, 2);
    var offset: usize = 0;
    while (offset < workspace.len) : (offset += 3) {
        try std.testing.expectEqual(@as(u8, 10), workspace[offset]);
        try std.testing.expectEqual(@as(u8, 20), workspace[offset + 1]);
        try std.testing.expectEqual(@as(u8, 30), workspace[offset + 2]);
    }
}

test "prepare: downscaling picks the nearest source pixel per output pixel" {
    // Four distinct 2x2 quadrants in a 4x4 RGB source; a 2x2 output must land
    // exactly one pixel from each.
    var source: [4 * 4 * 3]u8 = undefined;
    var y: usize = 0;
    while (y < 4) : (y += 1) {
        var x: usize = 0;
        while (x < 4) : (x += 1) {
            const quadrant: u8 = @intCast(((y / 2) * 2) + (x / 2));
            const at = (y * 12) + (x * 3);
            source[at] = quadrant;
            source[at + 1] = quadrant + 100;
            source[at + 2] = quadrant + 200;
        }
    }
    var workspace: [2 * 2 * 3]u8 = @splat(0);
    core.prepareRgb(&source, rgb888, 12, 4, 4, &workspace, 2, 2);
    var slot: u8 = 0;
    while (slot < 4) : (slot += 1) {
        const at = @as(usize, slot) * 3;
        try std.testing.expectEqual(slot, workspace[at]);
        try std.testing.expectEqual(slot + 100, workspace[at + 1]);
        try std.testing.expectEqual(slot + 200, workspace[at + 2]);
    }
}

test "prepare: upscaling repeats source pixels and writes every output byte" {
    var source = [_]u8{ 1, 2, 3, 250, 251, 252 };
    var workspace: [4 * 1 * 3]u8 = @splat(0xAA);
    core.prepareRgb(&source, rgb888, 6, 2, 1, &workspace, 4, 1);
    try std.testing.expectEqual([3]u8{ 1, 2, 3 }, workspace[0..3].*);
    try std.testing.expectEqual([3]u8{ 1, 2, 3 }, workspace[3..6].*);
    try std.testing.expectEqual([3]u8{ 250, 251, 252 }, workspace[6..9].*);
    try std.testing.expectEqual([3]u8{ 250, 251, 252 }, workspace[9..12].*);
}

test "prepare: a uyvy source sampled at an odd width saturates every pixel" {
    // Colour-clamp vector: every pair is Cb/Cr 255 with sub-black
    // luma, and width 12 into an 8-wide output makes some sampled columns odd.
    var source: [12 * 16 * 2]u8 = @splat(0);
    var index: usize = 0;
    while (index < source.len) : (index += 2) {
        source[index] = 255;
        source[index + 1] = 0;
    }
    var workspace: [8 * 8 * 3]u8 = @splat(0);
    core.prepareRgb(&source, uyvy422, 12 * 2, 12, 16, &workspace, 8, 8);
    var offset: usize = 0;
    while (offset < workspace.len) : (offset += 3) {
        try std.testing.expectEqual(@as(u8, 203), workspace[offset]);
        try std.testing.expectEqual(@as(u8, 0), workspace[offset + 1]);
        try std.testing.expectEqual(@as(u8, 255), workspace[offset + 2]);
    }
}

test "layouts: the C ABI structs keep their documented shape" {
    try std.testing.expectEqual(ptr_bytes * 2, @sizeOf(core.Buffer));
    try std.testing.expectEqual(@as(usize, 16), @sizeOf(core.Info));
    try std.testing.expectEqual(ptr_bytes, @offsetOf(core.Frame, "bytes"));
    try std.testing.expectEqual(ptr_bytes + 12, @offsetOf(core.Frame, "format"));
    // A zeroed descriptor is the documented initial value on both sides.
    const zeroed = core.Frame{};
    try std.testing.expect(zeroed.data == null);
    try std.testing.expectEqual(@as(u8, core.format.rgb888), zeroed.format);
}

test "sourceCoord guards zero out_extent and large coordinate products without u32 wrap" {
    try std.testing.expectEqual(@as(u32, 0), sourceCoord(10, 640, 0));
    try std.testing.expectEqual(@as(u32, 65_534), sourceCoord(65_535, 65_535, 65_536));
}
