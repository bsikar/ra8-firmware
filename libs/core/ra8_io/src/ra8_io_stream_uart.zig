//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_stream_uart` (RA8FW-699): a stream backend that
//! writes to an SCI channel with ra8_sci_write_polling and flushes with
//! ra8_sci_flush. The
//! vtable is bound through ra8_io_stream_bind, in
//! ra8_io_stream.zig.

const io_hooks = @import("io_hooks.zig");
const log = @import("ra8_io_log.zig");
const io_stream = @import("ra8_io_stream.zig");
const ram = @import("ra8_io_stream_ram.zig");
const Stream = log.Stream;
const Iface = ram.Iface;

const tag = "ra8_io_stream_uart";

pub const ok: u16 = 0;
pub const err_null_ptr: u16 = 0x504;

/// ::ra8_io_stream_uart_state_t: the SCI channel index.
pub const State = extern struct {
    channel: u8,
};

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}
fn ra8_sci_write_polling(ch: u8, data: [*]const u8, len: u32) u16 {
    return io_hooks.uart.write_polling(ch, data, len);
}
fn ra8_sci_flush(ch: u8) u16 {
    return io_hooks.uart.flush(ch);
}

fn nullPtr(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return err_null_ptr;
}

/// Publishes len only when the SCI write succeeds; its error passes through.
fn uartWrite(ctx: ?*anyopaque, buf: ?[*]const u8, len: u32, out_written: ?*u32) callconv(.c) u16 {
    const raw = ctx orelse return nullPtr("ctx must not be nullptr");
    const src = buf orelse return nullPtr("buf must not be nullptr");
    const st: *const State = @ptrCast(raw);
    const e = ra8_sci_write_polling(st.channel, src, len);
    if (e != ok) return e;
    if (out_written) |out| out.* = len;
    return ok;
}

fn uartFlush(ctx: ?*anyopaque) callconv(.c) u16 {
    const raw = ctx orelse return nullPtr("ctx must not be nullptr");
    const st: *const State = @ptrCast(raw);
    return ra8_sci_flush(st.channel);
}

pub const iface = Iface{ .write = &uartWrite, .flush = &uartFlush };

pub fn ra8_io_stream_uart_init(s: ?*Stream, state: ?*State, channel: u8) u16 {
    const stream = s orelse return nullPtr("s must not be nullptr");
    const st = state orelse return nullPtr("state must not be nullptr");
    st.channel = channel;
    return io_stream.ra8_io_stream_bind(stream, &iface, st);
}
