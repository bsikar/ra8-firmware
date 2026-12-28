//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_stream_ram` (RA8FW-698): a stream backend that
//! captures written bytes into a caller-owned buffer. Replaces
//! ra8_io_stream_ram, which is deleted. The vtable is bound through
//! ra8_io_stream_bind in ra8_io_stream.zig.

const io_hooks = @import("io_hooks.zig");
const io_stream = @import("ra8_io_stream.zig");

const Stream = @import("ra8_io_log.zig").Stream;

const tag = "ra8_io_stream_ram";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = 0;
pub const err_no_mem: u16 = 0x102;
pub const err_invalid_size: u16 = 0x105;
pub const err_null_ptr: u16 = 0x504;

/// ::ra8_io_stream_ram_state_t: buffer, capacity, bytes captured.
pub const State = extern struct {
    buf: ?[*]u8,
    cap: u32,
    len: u32,
};

const stream_if = @import("ra8_io_types.zig").stream;

const WriteFn = stream_if.WriteFn;
pub const Iface = stream_if.Iface;

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}

fn nullPtr(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return err_null_ptr;
}

/// Accepts what fits; a short write publishes the accepted count and
/// returns err_no_mem, as the C backend did.
fn ramWrite(ctx: ?*anyopaque, buf: ?[*]const u8, len: u32, out_written: ?*u32) callconv(.c) u16 {
    const raw = ctx orelse return nullPtr("ctx must not be nullptr");
    const src = buf orelse return nullPtr("buf must not be nullptr");
    const st: *State = @ptrCast(@alignCast(raw));
    if (st.len > st.cap) return err_invalid_size;
    const room = st.cap - st.len;
    const fits = len <= room;
    const accepted = if (fits) len else room;
    if (accepted != 0) {
        const dst = st.buf orelse return nullPtr("state.buf must not be nullptr");
        @memcpy(dst[st.len..][0..accepted], src[0..accepted]);
    }
    st.len += accepted;
    if (out_written) |out| out.* = accepted;
    return if (fits) ok else err_no_mem;
}

pub const iface = Iface{ .write = &ramWrite, .flush = null };

pub fn ra8_io_stream_ram_init(s: ?*Stream, state: ?*State, buf: ?[*]u8, cap: u32) u16 {
    const stream = s orelse return nullPtr("s must not be nullptr");
    const st = state orelse return nullPtr("state must not be nullptr");
    const mem = buf orelse return nullPtr("buf must not be nullptr");
    if (cap == 0) return err_invalid_size;
    st.* = .{ .buf = mem, .cap = cap, .len = 0 };
    return io_stream.ra8_io_stream_bind(stream, &iface, st);
}

pub fn ra8_io_stream_ram_used(state: ?*const State, out_used: ?*u32) u16 {
    const st = state orelse return nullPtr("state must not be nullptr");
    const out = out_used orelse return nullPtr("out_used must not be nullptr");
    out.* = st.len;
    return ok;
}
