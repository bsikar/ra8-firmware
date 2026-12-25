//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `fw_camera` (zero `export fn` emissions).

pub const format = struct {
    pub const rgb888: u8 = 0;
    pub const uyvy422: u8 = 1;
    pub const jpeg: u8 = 2;
};

pub const core = struct {
    pub const format = format_ns;
    const format_ns = struct {
        pub const rgb888: u8 = 0;
        pub const uyvy422: u8 = 1;
        pub const jpeg: u8 = 2;
    };
};

pub const Buffer = extern struct {
    data: ?[*]u8 = null,
    capacity: u32 = 0,
};

pub const Frame = extern struct {
    data: ?[*]const u8 = null,
    bytes: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
};

pub const Info = extern struct {
    frame_bytes_max: u32 = 0,
    stride_bytes: u32 = 0,
    width: u16 = 0,
    height: u16 = 0,
    format: u8 = 0,
};

pub const err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const invalid_size: u16 = 0x105;
    pub const not_supported: u16 = 0x107;
    pub const not_initialized: u16 = 0x10F;
    pub const null_ptr: u16 = 0x504;
};

pub const GetInfoFn = *const fn (?*anyopaque, ?*Info) callconv(.c) u16;
pub const CaptureFn = *const fn (?*anyopaque, ?*const Buffer, ?*Frame) callconv(.c) u16;
pub const StopFn = *const fn (?*anyopaque) callconv(.c) u16;
pub const EncodeFn = *const fn (?*anyopaque, ?*const Frame, ?*const Buffer, ?*Frame) callconv(.c) u16;

pub const SourceIface = extern struct {
    get_info: ?GetInfoFn = null,
    capture: ?CaptureFn = null,
    stop: ?StopFn = null,
};

pub const CodecIface = extern struct {
    encode: ?EncodeFn = null,
};

pub const Source = extern struct {
    iface: ?*const SourceIface = null,
    ctx: ?*anyopaque = null,
};

pub const Codec = extern struct {
    iface: ?*const CodecIface = null,
    ctx: ?*anyopaque = null,
};

/// `fw_camera_source_memory_state_t` (ABI-locked to `source_memory.State`).
pub const MemorySourceState = extern struct {
    frame: Frame = .{},
};

pub extern fn fw_camera_frame_validate(frame: ?*const Frame) callconv(.c) u16;
pub extern fn fw_camera_source_get_info(source: ?*Source, out_info: ?*Info) callconv(.c) u16;
pub extern fn fw_camera_source_capture(
    source: ?*Source,
    buffer: ?*const Buffer,
    out_frame: ?*Frame,
) callconv(.c) u16;
pub extern fn fw_camera_source_stop(source: ?*Source) callconv(.c) u16;
pub extern fn fw_camera_codec_encode(
    codec: ?*Codec,
    input: ?*const Frame,
    output_buffer: ?*const Buffer,
    out_frame: ?*Frame,
) callconv(.c) u16;
pub extern fn fw_camera_source_memory_init(
    source: ?*Source,
    state: ?*MemorySourceState,
    fixed_frame: ?*const Frame,
) callconv(.c) u16;
pub extern fn fw_camera_codec_passthrough_init(codec: ?*Codec) callconv(.c) u16;
pub extern fn fw_camera_codec_jpeg_sw_init(
    codec: ?*Codec,
    state: ?*anyopaque,
    cfg: ?*const anyopaque,
) callconv(.c) u16;
pub extern fn fw_camera_source_ceu_init(
    source: ?*Source,
    state: ?*anyopaque,
    cfg: ?*const anyopaque,
) callconv(.c) u16;
const priv_cam_ceu_extern = struct {
    extern fn priv_cam_ceu_wait_for_frame(state: ?*anyopaque, out_bytes: ?*u32) callconv(.c) u16;
    extern fn priv_cam_ceu_capture(
        state: ?*anyopaque,
        buffer: ?*const Buffer,
        out_frame: ?*Frame,
    ) callconv(.c) u16;
};

pub fn priv_cam_ceu_wait_for_frame(state: ?*anyopaque, out_bytes: ?*u32) callconv(.c) u16 {
    if (!@import("builtin").is_test) @compileError("priv_cam_ceu_wait_for_frame is test-only");
    return priv_cam_ceu_extern.priv_cam_ceu_wait_for_frame(state, out_bytes);
}

pub fn priv_cam_ceu_capture(
    state: ?*anyopaque,
    buffer: ?*const Buffer,
    out_frame: ?*Frame,
) callconv(.c) u16 {
    if (!@import("builtin").is_test) @compileError("priv_cam_ceu_capture is test-only");
    return priv_cam_ceu_extern.priv_cam_ceu_capture(state, buffer, out_frame);
}

pub const abi = struct {
    pub extern fn fw_camera_source_ceu_init(source: ?*anyopaque, state: ?*anyopaque, cfg: ?*const anyopaque) callconv(.c) u16;
    pub extern fn fw_camera_codec_encode(codec: ?*anyopaque, input: ?*const anyopaque, output_buffer: ?*const anyopaque, out_frame: ?*anyopaque) callconv(.c) u16;
};

test "fw_camera ABI struct sizes and error codes stay locked" {
    const testing = @import("std").testing;
    try testing.expectEqual(@as(u16, 0), err.ok);
    try testing.expectEqual(@as(u16, 0x504), err.null_ptr);
    try testing.expectEqual(@sizeOf(Frame), @sizeOf(MemorySourceState));
    try testing.expectEqual(@as(usize, @sizeOf(usize) * 2), @sizeOf(Source));
    try testing.expectEqual(@as(usize, @sizeOf(usize) * 2), @sizeOf(Codec));
}
