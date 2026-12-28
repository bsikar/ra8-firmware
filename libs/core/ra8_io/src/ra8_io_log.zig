//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_log` (RA8FW-654): forwards `ra8_log` bytes into a
//! bound ra8_io stream. fw_core
//! owns the sink callback type; this side implements it.

const io_hooks = @import("io_hooks.zig");
const io_stream = @import("ra8_io_stream.zig");

const tag = "ra8_io_log";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = 0;
pub const err_not_initialized: u16 = 0x10F;
pub const err_null_ptr: u16 = 0x504;

pub const Stream = @import("ra8_io_types.zig").stream.Stream;

/// ::ra8_log_byte_sink_fn_t.
pub const ByteSink = *const fn (ctx: ?*anyopaque, byte: u8) callconv(.c) void;

fn ra8_log_set_byte_sink(s: ?ByteSink, c: ?*anyopaque) void {
    io_hooks.log.set_byte_sink(s, c);
}
fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}

/// Best-effort byte sink: a write error is dropped so a failing log
/// destination never reaches the logging call site.
fn logByte(ctx: ?*anyopaque, byte: u8) callconv(.c) void {
    const stream: *Stream = @ptrCast(@alignCast(ctx orelse return));
    const one = [1]u8{byte};
    _ = io_stream.ra8_io_stream_write(stream, &one, 1, null);
}

pub const sink: ByteSink = &logByte;

pub fn ra8_io_log_attach(s: ?*Stream) u16 {
    const stream = s orelse {
        ra8_log_emit_error(tag, "s must not be nullptr");
        return err_null_ptr;
    };
    if (stream.iface == null) return err_not_initialized;
    ra8_log_set_byte_sink(sink, stream);
    return ok;
}

pub fn ra8_io_log_detach() void {
    ra8_log_set_byte_sink(null, null);
}
