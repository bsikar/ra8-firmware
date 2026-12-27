//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared ABI constants, error codes, logging helpers, and extern struct
//! layouts used across the `libs/security/ra8_nsc` veneer modules.

const std = @import("std");

pub const Err = u16;

pub const k_ra8_ok: Err = 0x0;
pub const k_ra8_err_invalid_arg: Err = 0x103;
pub const k_ra8_err_not_supported: Err = 0x107;
pub const k_ra8_err_busy: Err = 0x109;
pub const k_ra8_err_not_initialized: Err = 0x10f;
pub const k_ra8_err_hw_init_failed: Err = 0x201;
pub const k_ra8_err_null_ptr: Err = 0x504;

const core_log = @import("fw_core").log;
pub const ra8_log_emit_info = core_log.emitInfo;
pub const ra8_log_emit_error = core_log.emitError;
pub const ra8_log_emit_error_val = core_log.emitErrorVal;

pub inline fn checkNullPtr(ptr: anytype, tag: [:0]const u8, msg: [:0]const u8) ?Err {
    if (ptr == null) {
        ra8_log_emit_error(tag.ptr, msg.ptr);
        return k_ra8_err_null_ptr;
    }
    return null;
}

pub const SciCfg = extern struct {
    words: [3]u32 = @splat(0),
};

pub const I3cCfg = extern struct {
    mode: u8 = 0,
    _pad: [3]u8 = @splat(0),
    _words: [2]u32 = @splat(0),
};

pub const SpiCfg = extern struct {
    words: [3]u32 = @splat(0),
};

pub const GptCfg = extern struct {
    words: [5]u32 = @splat(0),
};

pub const GlcdcConfig = extern struct {
    framebuffer_addr: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    format: u8 = 0,
    _pad0: u8 = 0,
    _timing: [8]u16 = @splat(0),
    _pad1: u16 = 0,
};

pub const DrwConfig = extern struct {
    framebuffer_addr: usize = 0,
    pitch_px: u16 = 0,
    format: u8 = 0,
    enable_caches: bool = false,
    enable_buffered_writes: bool = false,
};

pub const DrwRect = extern struct {
    x: i16 = 0,
    y: i16 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    color_argb8888: u32 = 0,
};

pub const LpmConfig = extern struct {
    io_port_keep: bool = false,
    opa_bus_keep: bool = false,
    sscr_fast_return: bool = false,
    dcdc_softstart: u8 = 0,
    sscr_low_power: u8 = 0,
};

pub const IpcConfig = extern struct {
    channel: u8 = 0,
    reset_fifo: bool = false,
    clear_status: bool = false,
    event_mask: u32 = 0,
};

pub const WdtCfg = extern struct {
    timeout: u8 = 0,
    clock_div: u8 = 0,
    window_start: u8 = 0,
    window_end: u8 = 0,
    on_expiry: u8 = 0,
    stop_in_sleep: u8 = 0,
};

pub const BacklightCaps = extern struct {
    min_pct: u8 = 0,
    max_pct: u8 = 0,
    supports_pwm: bool = false,
};

pub const TouchCfg = extern struct {
    max_points: u8 = 0,
    irq_pin: u8 = 0,
};

pub const TouchPoint = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    track_id: u8 = 0,
    pressure: u8 = 0,
};

comptime {
    std.debug.assert(@sizeOf(SciCfg) == 12);
    std.debug.assert(@sizeOf(I3cCfg) == 12);
    std.debug.assert(@offsetOf(I3cCfg, "mode") == 0);
    std.debug.assert(@sizeOf(SpiCfg) == 12);
    std.debug.assert(@sizeOf(GptCfg) == 20);
    std.debug.assert(@sizeOf(GlcdcConfig) == 28);
    std.debug.assert(@offsetOf(GlcdcConfig, "framebuffer_addr") == 0);
    std.debug.assert(@offsetOf(GlcdcConfig, "width_px") == 4);
    std.debug.assert(@offsetOf(GlcdcConfig, "height_px") == 6);
    std.debug.assert(@offsetOf(GlcdcConfig, "format") == 8);
    std.debug.assert(@offsetOf(GlcdcConfig, "_timing") == 10);
    std.debug.assert(@sizeOf(DrwConfig) == (if (@sizeOf(usize) == 8) 16 else 12));
    std.debug.assert(@offsetOf(DrwConfig, "enable_caches") == @sizeOf(usize) + 3);
    std.debug.assert(@offsetOf(DrwConfig, "enable_buffered_writes") == @sizeOf(usize) + 4);
    std.debug.assert(@sizeOf(DrwRect) == 12);
    std.debug.assert(@sizeOf(LpmConfig) == 5);
    std.debug.assert(@sizeOf(IpcConfig) == 8);
    std.debug.assert(@sizeOf(WdtCfg) == 6);
    std.debug.assert(@sizeOf(BacklightCaps) == 3);
    std.debug.assert(@sizeOf(TouchCfg) == 2);
    std.debug.assert(@sizeOf(TouchPoint) == 6);
}
