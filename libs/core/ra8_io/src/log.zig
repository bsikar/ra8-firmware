//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared log hook wrappers for `ra8_io` modules.

const io_err = @import("err.zig");
const io_hooks = @import("io_hooks.zig");

pub inline fn emitError(tag: []const u8, msg: []const u8) void {
    io_hooks.log.emit_error(tag, msg);
}

pub inline fn emitErrorVal(tag: []const u8, msg: []const u8, val: u32) void {
    io_hooks.log.emit_error_val(tag, msg, val);
}

pub inline fn nullPtr(tag: []const u8, msg: []const u8) io_err.Err {
    emitError(tag, msg);
    return io_err.null_ptr;
}
