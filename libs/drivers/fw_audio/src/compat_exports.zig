//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary Wave 1 C-ABI bridge exports for `fw_audio`.
//! Delete once `libs/hal/ra8_hal/build.zig` + `tests/audio_source_pdm.zig`,
//! `examples/ek_ra8d2/common/c6_camera_server/src/c6_api.zig`, and
//! `tests/support/zig/hal_part2_api.zig` switch to direct `@import("fw_audio")`.

const facade = @import("fw_audio.zig");

pub export fn fw_audio_frame_validate(frame: ?*const facade.Frame) callconv(.c) u16 {
    return facade.fw_audio_frame_validate(frame);
}

pub export fn fw_audio_source_get_info(source: ?*facade.Source, out_info: ?*facade.Info) callconv(.c) u16 {
    return facade.fw_audio_source_get_info(source, out_info);
}

pub export fn fw_audio_source_capture(
    source: ?*facade.Source,
    buffer: ?*const facade.Buffer,
    out_frame: ?*facade.Frame,
) callconv(.c) u16 {
    return facade.fw_audio_source_capture(source, buffer, out_frame);
}

pub export fn fw_audio_source_stream_start(
    source: ?*facade.Source,
    buffer: ?*const facade.Buffer,
    callback: ?facade.FrameCallback,
    ctx: ?*anyopaque,
) callconv(.c) u16 {
    return facade.fw_audio_source_stream_start(source, buffer, callback, ctx);
}

pub export fn fw_audio_source_stop(source: ?*facade.Source) callconv(.c) u16 {
    return facade.fw_audio_source_stop(source);
}
