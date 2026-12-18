//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Raw-descriptor implementation of the portable byte-stream backend
//! (was libs/ra8_posix/src/ra8_io_stream_posix.c).

const std = @import("std");
const t = @import("posix_types.zig");

const k_posix_write_interrupt_limit: u32 = 16;

fn mapErrno(error_number: c_int) t.ra8_err_t {
    const E = std.c.E;
    if (error_number == 0) return t.k_ra8_err_protocol_error;
    if (error_number == @backingInt(E.AGAIN) or
        (@hasField(E, "WOULDBLOCK") and error_number == @backingInt(E.WOULDBLOCK)))
    {
        return t.k_ra8_err_would_block;
    }
    if (error_number == @backingInt(E.BADF)) return t.k_ra8_err_invalid_state;
    if (error_number == @backingInt(E.NOSPC) or error_number == @backingInt(E.DQUOT)) return t.k_ra8_err_no_mem;
    if (error_number == @backingInt(E.ACCES) or error_number == @backingInt(E.PERM)) return t.k_ra8_err_access_denied;
    if (error_number == @backingInt(E.FBIG) or error_number == @backingInt(E.OVERFLOW)) return t.k_ra8_err_invalid_size;
    if (error_number == @backingInt(E.INVAL)) return t.k_ra8_err_invalid_arg;
    if (error_number == @backingInt(E.PIPE) or error_number == @backingInt(E.IO)) return t.k_ra8_err_comm_error;
    return t.k_ra8_fail;
}

fn writeLoopStep(
    fd: c_int,
    bytes: [*]const u8,
    length: u32,
    done: *u32,
    interrupts: *u32,
    writer: t.ra8_io_stream_posix_write_fn_t,
    writer_context: ?*anyopaque,
) t.ra8_err_t {
    var error_number: c_int = 0;
    const rem: u32 = length - done.*;
    const result: i64 = writer.?(writer_context, fd, bytes + done.*, rem, &error_number);
    if (result < 0) {
        if (error_number == @backingInt(std.c.E.INTR)) {
            interrupts.* += 1;
            if (interrupts.* > k_posix_write_interrupt_limit) {
                return t.k_ra8_err_retry_limit;
            }
            return t.k_ra8_ok;
        }
        return mapErrno(error_number);
    }
    if (result == 0 or @as(u64, @intCast(result)) > rem) {
        return t.k_ra8_err_protocol_error;
    }
    done.* += @as(u32, @intCast(result));
    return t.k_ra8_ok;
}

pub export fn priv_ra8_io_stream_posix_write_loop(
    fd: c_int,
    bytes: ?[*]const u8,
    length: u32,
    out_written: ?*u32,
    writer: t.ra8_io_stream_posix_write_fn_t,
    writer_context: ?*anyopaque,
) callconv(.c) t.ra8_err_t {
    if (bytes == null or out_written == null or writer == null) {
        return t.k_ra8_err_null_ptr;
    }
    out_written.?.* = 0;
    var done: u32 = 0;
    var interrupts: u32 = 0;
    while (done < length) {
        const err = writeLoopStep(fd, bytes.?, length, &done, &interrupts, writer, writer_context);
        if (err != t.k_ra8_ok) {
            out_written.?.* = done;
            return err;
        }
    }
    out_written.?.* = done;
    return t.k_ra8_ok;
}

fn nativeWrite(
    context: ?*anyopaque,
    fd: c_int,
    bytes: ?[*]const u8,
    length: u32,
    out_errno: ?*c_int,
) callconv(.c) i64 {
    _ = context;
    const ptr = bytes orelse return -1;
    const result = std.c.write(fd, ptr, @as(usize, length));
    out_errno.?.* = if (result < 0) std.c._errno().* else 0;
    return @as(i64, result);
}

fn posixWrite(
    context: ?*anyopaque,
    bytes: ?[*]const u8,
    length: u32,
    out_written: ?*u32,
) callconv(.c) t.ra8_err_t {
    const state: *const t.ra8_io_stream_posix_state_t = @ptrCast(@alignCast(context.?));
    return priv_ra8_io_stream_posix_write_loop(state.fd, bytes, length, out_written, nativeWrite, null);
}

const s_posix_stream_iface: t.ra8_io_stream_iface_t = .{
    .write = posixWrite,
    .flush = null,
};

pub export fn ra8_io_stream_posix_init(
    stream: ?*t.ra8_io_stream_t,
    state: ?*t.ra8_io_stream_posix_state_t,
    fd: c_int,
) callconv(.c) t.ra8_err_t {
    if (stream == null or state == null) {
        return t.k_ra8_err_null_ptr;
    }
    if (fd < 0) {
        return t.k_ra8_err_invalid_arg;
    }
    state.?.* = .{ .fd = fd };
    return t.ra8_io_stream_bind(stream.?, &s_posix_stream_iface, state.?);
}
