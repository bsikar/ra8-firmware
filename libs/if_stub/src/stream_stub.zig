//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Proof/host stub binding for `fw_if.stream.{Stream, Iface}`.

const fw_if = @import("fw_if");

pub const st = fw_if.stream;

const err_invalid_arg: u16 = 0x103;

fn stubWrite(
    ctx: ?*anyopaque,
    buf: ?[*]const u8,
    len: u32,
    out_written: ?*u32,
) callconv(.c) u16 {
    _ = ctx;
    if (len > 0 and buf == null) return st.err_null_ptr;
    if (out_written) |slot| slot.* = len;
    return st.err_ok;
}

fn stubFlush(ctx: ?*anyopaque) callconv(.c) u16 {
    _ = ctx;
    return st.err_ok;
}

pub const iface: st.Iface = .{
    .write = &stubWrite,
    .flush = &stubFlush,
};

pub fn stream() st.Stream {
    return .{ .iface = &iface, .ctx = null };
}

pub export fn fw_stream_stub_iface() callconv(.c) *const st.Iface {
    return &iface;
}

pub export fn fw_stream_stub_bind(out: ?*st.Stream) callconv(.c) u16 {
    const slot = out orelse return err_invalid_arg;
    slot.* = stream();
    return st.err_ok;
}
