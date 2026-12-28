//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_stream_usbcdc` (RA8FW-700): a write-only stream
//! backend that sends on a USB CDC bulk-IN endpoint through
//! ra8_usb_pal_ep_send.
//! The vtable is bound through ra8_io_stream_bind, in
//! ra8_io_stream.zig.

const builtin = @import("builtin");
const usb_pal = @import("ra8_usb_pal");
const log = @import("ra8_io_log.zig");
const io_stream = @import("ra8_io_stream.zig");
const ram = @import("ra8_io_stream_ram.zig");
const Stream = log.Stream;
const Iface = ram.Iface;

const tag = "ra8_io_stream_usbcdc";

pub const ok: u16 = 0;
pub const err_null_ptr: u16 = 0x504;

/// Largest single ra8_usb_pal_ep_send length (its len is a u16).
pub const max_chunk: u32 = 65535;

/// ::ra8_io_stream_usbcdc_state_t: the bulk-IN endpoint address.
pub const State = extern struct {
    ep_addr: u8,
};

extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) void;
const test_usb_pal_stubs = struct {
    extern fn ra8_usb_pal_ep_send(ep_addr: u8, data: [*]const u8, len: u16) u16;
};
const ra8_usb_pal_ep_send = if (builtin.is_test) test_usb_pal_stubs.ra8_usb_pal_ep_send else usb_pal.abi.ra8_usb_pal_ep_send;

fn nullPtr(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return err_null_ptr;
}

/// Sends in chunks of at most max_chunk. A send error publishes the bytes
/// already sent and returns that error; success publishes len.
fn usbcdcWrite(ctx: ?*anyopaque, buf: ?[*]const u8, len: u32, out_written: ?*u32) callconv(.c) u16 {
    const raw = ctx orelse return nullPtr("ctx must not be nullptr");
    const src = buf orelse return nullPtr("buf must not be nullptr");
    const st: *const State = @ptrCast(raw);
    var done: u32 = 0;
    while (done < len) {
        const chunk = @min(len - done, max_chunk);
        const e = ra8_usb_pal_ep_send(st.ep_addr, src + done, @intCast(chunk));
        if (e != ok) {
            if (out_written) |out| out.* = done;
            return e;
        }
        done += chunk;
    }
    if (out_written) |out| out.* = len;
    return ok;
}

pub const iface = Iface{ .write = &usbcdcWrite, .flush = null };

pub export fn ra8_io_stream_usbcdc_init(s: ?*Stream, state: ?*State, ep_addr: u8) u16 {
    const stream = s orelse return nullPtr("s must not be nullptr");
    const st = state orelse return nullPtr("state must not be nullptr");
    st.ep_addr = ep_addr;
    return io_stream.ra8_io_stream_bind(stream, &iface, st);
}
