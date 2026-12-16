//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Complete-write helper for cache_bench.

const internal = @import("internal_types");

const k_cb_write_limit: usize = 1048576;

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
