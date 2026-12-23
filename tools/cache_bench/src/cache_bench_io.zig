//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Complete-write helper for cache_bench.

const internal = @import("internal_types.zig");

const k_cb_write_limit: usize = 1048576;

pub fn cb_sink_write_all(
    sink: ?*internal.cb_sink_t,
    data: ?*const anyopaque,
    length: usize,
) internal.cb_io_status_t {
    const s = sink orelse return internal.k_cb_io_fault;
    const write_fn = s.write orelse return internal.k_cb_io_fault;
    if (data == null and length != 0) {
        return internal.k_cb_io_fault;
    }
    const bytes: [*]const u8 = if (data) |ptr| @ptrCast(ptr) else undefined;
    var offset: usize = 0;
    var calls: usize = 0;
    while (offset < length) {
        var written: usize = 0;
        const status = write_fn(s.ctx, bytes + offset, length - offset, &written);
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
