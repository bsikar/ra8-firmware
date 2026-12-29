//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared internal error-logging helpers for `ra8_io` units, delegating
//! through `io_hooks.log` (backed by `fw_core.log` in workspace builds).

const io_hooks = @import("io_hooks.zig");
const io_err = @import("err.zig");

pub inline fn emitError(tag: [*:0]const u8, msg: [*:0]const u8) void {
    io_hooks.log.emit_error(tag, msg);
}

pub inline fn emitErrorVal(tag: [*:0]const u8, msg: [*:0]const u8, val: u32) void {
    io_hooks.log.emit_error_val(tag, msg, val);
}

pub inline fn nullPtr(tag: [*:0]const u8, msg: [*:0]const u8) io_err.Err {
    emitError(tag, msg);
    return io_err.null_ptr;
}
