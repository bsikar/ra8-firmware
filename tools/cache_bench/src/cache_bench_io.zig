//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded formatting and complete-write helpers for cache_bench.

const std = @import("std");
const c = @import("c");
const internal = @import("internal_types");

const k_cb_format_capacity: usize = 512;
const k_cb_write_limit: usize = 1048576;

const VaListParam = @typeInfo(@TypeOf(c.vsnprintf)).@"fn".param_types[3].?;

export fn cb_sink_write_all(
    sink: [*c]internal.cb_sink_t,
    data: ?*const anyopaque,
    length: usize,
) callconv(.c) internal.cb_io_status_t {
    if (sink == null or sink.*.write == null or (data == null and length != 0)) {
        return internal.k_cb_io_fault;
    }
    const write_fn = sink.*.write.?;
    const bytes: [*c]const u8 = if (data) |ptr| @ptrCast(ptr) else null;
    var offset: usize = 0;
    var calls: usize = 0;
    while (offset < length) {
        var written: usize = 0;
        const status = write_fn(sink.*.ctx, bytes + offset, length - offset, &written);
        if (status != internal.k_cb_io_ok or written == 0 or written > (length - offset)) {
            return if (status == internal.k_cb_io_ok) internal.k_cb_io_fault else status;
        }
        offset += written;
        calls += 1;
        if (calls > k_cb_write_limit) {
            return internal.k_cb_io_fault;
        }
    }
    return internal.k_cb_io_ok;
}

export fn cb_sink_vformat(
    sink: [*c]internal.cb_sink_t,
    format: [*c]const u8,
    args: VaListParam,
) callconv(.c) internal.cb_io_status_t {
    if (sink == null or format == null) {
        return internal.k_cb_io_fault;
    }
    var buffer: [k_cb_format_capacity]u8 = undefined;
    const length = c.vsnprintf(&buffer, buffer.len, format, args);
    if (length < 0 or @as(usize, @intCast(length)) >= buffer.len) {
        return internal.k_cb_io_capacity;
    }
    return cb_sink_write_all(sink, &buffer, @intCast(length));
}

export fn cb_sink_format(
    sink: [*c]internal.cb_sink_t,
    format: [*c]const u8,
    ...,
) callconv(.c) internal.cb_io_status_t {
    var ap = @cVaStart();
    defer @cVaEnd(&ap);
    const va_arg: VaListParam = if (@typeInfo(std.builtin.VaList) == .pointer)
        @ptrCast(ap)
    else switch (@typeInfo(VaListParam)) {
        .pointer => @ptrCast(&ap),
        else => @bitCast(ap),
    };
    return cb_sink_vformat(sink, format, va_arg);
}
