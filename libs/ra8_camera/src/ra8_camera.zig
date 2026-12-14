//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_camera` (zero `export fn` emissions).

pub const abi = struct {
    pub extern fn ra8_camera_source_ceu_init(source: ?*anyopaque, state: ?*anyopaque, cfg: ?*const anyopaque) callconv(.c) u16;
    pub extern fn ra8_camera_codec_encode(codec: ?*anyopaque, input: ?*const anyopaque, output_buffer: ?*const anyopaque, out_frame: ?*anyopaque) callconv(.c) u16;
};
