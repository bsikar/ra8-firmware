//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared C ABI types for `ra8_audio` kept free of exported symbols so
//! hardware source adapters in `libs/ra8_hal` can bind `ra8_audio_source_t`
//! without duplicating `ra8_audio_*` archive exports.

const std = @import("std");
pub const core = @import("internal/root.zig");

pub const Frame = core.Frame;
pub const Info = core.Info;
pub const Buffer = core.Buffer;

/// `ra8_err_t` values this library can produce or forward.
pub const err = struct {
    pub const ok: u16 = 0;
    pub const invalid_arg: u16 = 0x103;
    pub const invalid_state: u16 = 0x104;
    pub const invalid_size: u16 = 0x105;
    pub const not_supported: u16 = 0x107;
    pub const exists: u16 = 0x10C;
    pub const not_initialized: u16 = 0x10F;
    pub const hw_timeout: u16 = 0x203;
    pub const null_ptr: u16 = 0x504;
};

/// `ra8_audio_frame_callback_t`.
pub const FrameCallback = *const fn (?*anyopaque, ?*const Frame) callconv(.c) void;

pub const GetInfoFn = *const fn (?*anyopaque, ?*Info) callconv(.c) u16;
pub const CaptureFn = *const fn (?*anyopaque, ?*const Buffer, ?*Frame) callconv(.c) u16;
pub const StreamStartFn = *const fn (?*anyopaque, ?*const Buffer, ?FrameCallback, ?*anyopaque) callconv(.c) u16;
pub const StopFn = *const fn (?*anyopaque) callconv(.c) u16;

/// `struct ra8_audio_source_iface`: the private backend vtable.
pub const SourceIface = extern struct {
    get_info: ?GetInfoFn = null,
    capture: ?CaptureFn = null,
    stream_start: ?StreamStartFn = null,
    stop: ?StopFn = null,
};

/// `ra8_audio_source_t`: caller-owned handle binding a backend to its state.
pub const Source = extern struct {
    iface: ?*const SourceIface = null,
    ctx: ?*anyopaque = null,
};
