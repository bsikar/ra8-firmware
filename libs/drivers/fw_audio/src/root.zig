//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig root module for `fw_audio`.
//! Preserves the 5 `fw_audio_*` C-ABI symbols needed by untouched `ra8_hal` tests
//! while exposing the native Zig audio facade and memory source directly.

pub const core = @import("internal/root.zig");
pub const facade = @import("fw_audio.zig");
pub const source_memory = @import("source_memory.zig");
pub const abi_types = @import("abi_types.zig");

pub const Frame = core.Frame;
pub const Info = core.Info;
pub const Buffer = core.Buffer;
pub const Source = abi_types.Source;
pub const SourceIface = abi_types.SourceIface;
pub const FrameCallback = abi_types.FrameCallback;
pub const MemoryState = source_memory.MemoryState;

pub const validateFrame = core.validateFrame;
pub const frameValidate = facade.fw_audio_frame_validate;
pub const sourceGetInfo = facade.fw_audio_source_get_info;
pub const sourceCapture = facade.fw_audio_source_capture;
pub const sourceStreamStart = facade.fw_audio_source_stream_start;
pub const sourceStop = facade.fw_audio_source_stop;
pub const sourceMemoryInit = source_memory.fw_audio_source_memory_init;

comptime {
    _ = facade;
    _ = source_memory;
    if (!@import("builtin").is_test) {
        _ = @import("compat_exports.zig");
    }
}
