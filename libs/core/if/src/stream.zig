//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Portable byte-stream sink seam (`ra8_io_stream_t`, `ra8_io_stream_iface`).
//! Centralized here in `libs/core/if` so portable bridges such as `fw_camera_io`
//! consume the stream seam without depending on `libs/core/ra8_io`.

const std = @import("std");

pub const err_ok: u16 = 0;
pub const err_not_initialized: u16 = 0x10F;
pub const err_null_ptr: u16 = 0x504;

pub const WriteFn = *const fn (
    ctx: ?*anyopaque,
    buf: ?[*]const u8,
    len: u32,
    out_written: ?*u32,
) callconv(.c) u16;

pub const FlushFn = *const fn (ctx: ?*anyopaque) callconv(.c) u16;

/// ABI layout of `struct ra8_io_stream_iface`.
pub const Iface = extern struct {
    write: ?WriteFn = null,
    flush: ?FlushFn = null,
};

/// ABI layout of `ra8_io_stream_t`.
pub const Stream = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
};

comptime {
    std.debug.assert(@offsetOf(Stream, "ctx") == @sizeOf(usize));
    std.debug.assert(@sizeOf(Stream) == 2 * @sizeOf(usize));
    std.debug.assert(@sizeOf(Iface) == 2 * @sizeOf(usize));
}

/// Dispatch one raw write through `stream`'s bound vtable without altering the
/// backend's return code or accepted byte count.
pub fn dispatchWrite(
    stream: ?*const Stream,
    buf: ?[*]const u8,
    len: u32,
    out_written: ?*u32,
) u16 {
    const s = stream orelse return err_null_ptr;
    const vtable = s.iface orelse return err_not_initialized;
    const op = vtable.write orelse return err_null_ptr;
    return op(s.ctx, buf, len, out_written);
}

/// Flush any sink buffering when the bound vtable provides `flush`.
pub fn dispatchFlush(stream: ?*const Stream) u16 {
    const s = stream orelse return err_null_ptr;
    const vtable = s.iface orelse return err_not_initialized;
    const op = vtable.flush orelse return err_ok;
    return op(s.ctx);
}
