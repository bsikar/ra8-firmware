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
    writer: t.IoStreamPosixWriteFn,
    writer_context: ?*anyopaque,
) callconv(.c) t.Ra8Err {
    return impl.writeLoop(fd, bytes, length, out_written, writer, writer_context);
}

pub export fn ra8_io_stream_posix_init(
    stream: ?*t.IoStream,
    state: ?*t.IoStreamPosixState,
    fd: c_int,
) callconv(.c) t.Ra8Err {
    return impl.init(stream, state, fd);
}
