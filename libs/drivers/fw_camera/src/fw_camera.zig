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

pub const compat = @import("compat_exports.zig");
pub const CeuHooks = compat.CeuHooks;
pub const setCeuHooks = compat.setCeuHooks;
pub const resetCeuHooks = compat.resetCeuHooks;
pub const ceuWaitForFrame = compat.ceuWaitForFrame;
pub const fw_camera_source_ceu_init = compat.ceuSourceInit;
// Temporary compat alias for W5B tests/misc/tests/{ra8_camera,ra8_ceu_cov}.zig.
pub const priv_cam_ceu_wait_for_frame = compat.ceuWaitForFrame;

test "fw_camera facade matches internal ABI layout" {
    const testing = @import("std").testing;
    try testing.expectEqual(@sizeOf(core.Buffer), @sizeOf(Buffer));
    try testing.expectEqual(@sizeOf(core.Frame), @sizeOf(Frame));
    try testing.expectEqual(@sizeOf(core.Info), @sizeOf(Info));
}
