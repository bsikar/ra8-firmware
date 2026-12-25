//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig implementation of the raw-descriptor byte-stream backend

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
    writer: *const fn (?*anyopaque, c_int, ?[*]const u8, u32, ?*c_int) callconv(.c) i64,
    writer_context: ?*anyopaque,
) t.ra8_err_t {
    if (done.* > length) return t.k_ra8_err_protocol_error;
    var error_number: c_int = 0;
    const rem: u32 = length - done.*;
    const result: i64 = writer(writer_context, fd, bytes + done.*, rem, &error_number);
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

pub fn writeLoop(
    fd: c_int,
    bytes: ?[*]const u8,
    length: u32,
    out_written: ?*u32,
    writer: t.ra8_io_stream_posix_write_fn_t,
    writer_context: ?*anyopaque,
) t.ra8_err_t {
    const src = bytes orelse return t.k_ra8_err_null_ptr;
    const written = out_written orelse return t.k_ra8_err_null_ptr;
    const write_fn = writer orelse return t.k_ra8_err_null_ptr;
    written.* = 0;
    var done: u32 = 0;
    var interrupts: u32 = 0;
    while (done < length) {
        const err = writeLoopStep(fd, src, length, &done, &interrupts, write_fn, writer_context);
        if (err != t.k_ra8_ok) {
            written.* = done;
            return err;
        }
    }
    written.* = done;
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
    if (out_errno) |e| e.* = if (result < 0) std.c._errno().* else 0;
    return @as(i64, result);
}

fn posixWrite(
    context: ?*anyopaque,
    bytes: ?[*]const u8,
    length: u32,
    out_written: ?*u32,
) callconv(.c) t.ra8_err_t {
    const raw_ctx = context orelse return t.k_ra8_err_null_ptr;
    const state: *const t.ra8_io_stream_posix_state_t = @ptrCast(@alignCast(raw_ctx));
    return writeLoop(state.fd, bytes, length, out_written, nativeWrite, null);
}

const s_posix_stream_iface: t.ra8_io_stream_iface_t = .{
    .write = posixWrite,
    .flush = null,
};

pub fn init(
    stream: ?*t.ra8_io_stream_t,
    state: ?*t.ra8_io_stream_posix_state_t,
    fd: c_int,
) t.ra8_err_t {
    const s = stream orelse return t.k_ra8_err_null_ptr;
    const st = state orelse return t.k_ra8_err_null_ptr;
    if (fd < 0) {
        return t.k_ra8_err_invalid_arg;
    }
    st.* = .{ .fd = fd };
    return t.ra8_io_stream_bind(s, &s_posix_stream_iface, st);
}
