//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI entry points for the raw-descriptor byte-stream archive member.

const impl = @import("io_stream_posix_impl.zig");
const t = @import("posix_types.zig");

pub export fn priv_ra8_io_stream_posix_write_loop(
    fd: c_int,
    bytes: ?[*]const u8,
    length: u32,
    out_written: ?*u32,
    writer: t.ra8_io_stream_posix_write_fn_t,
    writer_context: ?*anyopaque,
) callconv(.c) t.ra8_err_t {
    return impl.writeLoop(fd, bytes, length, out_written, writer, writer_context);
}

pub export fn ra8_io_stream_posix_init(
    stream: ?*t.ra8_io_stream_t,
    state: ?*t.ra8_io_stream_posix_state_t,
    fd: c_int,
) callconv(.c) t.ra8_err_t {
    return impl.init(stream, state, fd);
}
