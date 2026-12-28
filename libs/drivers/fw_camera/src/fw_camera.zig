//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module root for `fw_camera` (zero `export fn` emissions).

pub const core = @import("internal/root.zig");
pub const abi_types = @import("abi_types.zig");
pub const camera = @import("camera.zig");
pub const source_memory = @import("source_memory.zig");
pub const codec_passthrough = @import("codec_passthrough.zig");
pub const codec_jpeg_sw = @import("codec_jpeg_sw.zig");

pub const Format = abi_types.Format;
pub const err = core.err;
pub const Buffer = abi_types.Buffer;
pub const Frame = abi_types.Frame;
pub const Info = abi_types.Info;
pub const GetInfoFn = abi_types.GetInfoFn;
pub const CaptureFn = abi_types.CaptureFn;
pub const StopFn = abi_types.StopFn;
pub const EncodeFn = abi_types.EncodeFn;
pub const SourceIface = abi_types.SourceIface;
pub const CodecIface = abi_types.CodecIface;
pub const Source = abi_types.Source;
pub const Codec = abi_types.Codec;
pub const MemorySourceState = source_memory.State;
pub const JpegSwCfg = codec_jpeg_sw.Cfg;
pub const JpegSwState = codec_jpeg_sw.State;

pub const fw_camera_frame_validate = camera.fw_camera_frame_validate;
pub const fw_camera_source_get_info = camera.fw_camera_source_get_info;
pub const fw_camera_source_capture = camera.fw_camera_source_capture;
pub const fw_camera_source_stop = camera.fw_camera_source_stop;
pub const fw_camera_codec_encode = camera.fw_camera_codec_encode;
pub const fw_camera_source_memory_init = source_memory.fw_camera_source_memory_init;
pub const fw_camera_codec_passthrough_init = codec_passthrough.fw_camera_codec_passthrough_init;
pub const fw_camera_codec_jpeg_sw_init = codec_jpeg_sw.fw_camera_codec_jpeg_sw_init;

// CEU source lives in untouched `ra8_hal`.
pub extern fn fw_camera_source_ceu_init(
    source: ?*Source,
    state: ?*anyopaque,
    cfg: ?*const anyopaque,
) callconv(.c) u16;
const cam_ceu_extern = struct {
    extern fn priv_cam_ceu_wait_for_frame(state: ?*anyopaque, out_bytes: ?*u32) callconv(.c) u16;
};
pub fn priv_cam_ceu_wait_for_frame(state: ?*anyopaque, out_bytes: ?*u32) u16 {
    return cam_ceu_extern.priv_cam_ceu_wait_for_frame(state, out_bytes);
}

test "fw_camera facade matches internal ABI layout" {
    const testing = @import("std").testing;
    try testing.expectEqual(@sizeOf(core.Buffer), @sizeOf(Buffer));
    try testing.expectEqual(@sizeOf(core.Frame), @sizeOf(Frame));
    try testing.expectEqual(@sizeOf(core.Info), @sizeOf(Info));
}
