//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Idiomatic Zig error set for portable interface seams (`BlockDevice`,
//! `ByteStream`, `Vfs`) with lossless conversion to/from wire/ABI `u16` status
//! codes.

const core = @import("internal/root.zig");

pub const Code = core.Err;

pub const code_ok: Code = core.ok;
pub const code_fail: Code = core.err_fail;
pub const code_no_mem: Code = core.err_no_mem;
pub const code_invalid_arg: Code = core.err_invalid_arg;
pub const code_invalid_state: Code = core.err_invalid_state;
pub const code_invalid_size: Code = core.err_invalid_size;
pub const code_not_found: Code = core.err_not_found;
pub const code_not_supported: Code = core.err_not_supported;
pub const code_timeout: Code = core.err_timeout;
pub const code_busy: Code = core.err_busy;
pub const code_no_data: Code = core.err_no_data;
pub const code_would_block: Code = core.err_would_block;
pub const code_exists: Code = core.err_exists;
pub const code_not_initialized: Code = core.err_not_initialized;
pub const code_not_empty: Code = core.err_not_empty;
pub const code_access_denied: Code = core.err_access_denied;
pub const code_hw_init_failed: Code = core.err_hw_init_failed;
pub const code_hw_error: Code = core.err_hw_error;
pub const code_out_of_range: Code = core.err_out_of_range;
pub const code_comm_error: Code = core.err_comm_error;
pub const code_protocol_error: Code = core.err_protocol_error;
pub const code_validation_failed: Code = core.err_validation_failed;
pub const code_null_ptr: Code = core.err_null_ptr;

pub const Error = error{
    NoMem,
    InvalidArg,
    InvalidState,
    InvalidSize,
    NotFound,
    NotSupported,
    Busy,
    Exists,
    NotInitialized,
    NotEmpty,
    AccessDenied,
    HwError,
    OutOfRange,
    ProtocolError,
    ValidationFailed,
    NullPtr,
    Unknown,
};

pub fn fromCode(code: Code) Error!void {
    return switch (code) {
        code_ok => {},
        code_no_mem => error.NoMem,
        code_invalid_arg => error.InvalidArg,
        code_invalid_state => error.InvalidState,
        code_invalid_size => error.InvalidSize,
        code_not_found => error.NotFound,
        code_not_supported => error.NotSupported,
        code_busy => error.Busy,
        code_exists => error.Exists,
        code_not_initialized => error.NotInitialized,
        code_not_empty => error.NotEmpty,
        code_access_denied => error.AccessDenied,
        code_hw_error => error.HwError,
        code_out_of_range => error.OutOfRange,
        code_protocol_error => error.ProtocolError,
        code_validation_failed => error.ValidationFailed,
        code_null_ptr => error.NullPtr,
        else => error.Unknown,
    };
}

pub fn toCode(err: Error) Code {
    return switch (err) {
        error.NoMem => code_no_mem,
        error.InvalidArg => code_invalid_arg,
        error.InvalidState => code_invalid_state,
        error.InvalidSize => code_invalid_size,
        error.NotFound => code_not_found,
        error.NotSupported => code_not_supported,
        error.Busy => code_busy,
        error.Exists => code_exists,
        error.NotInitialized => code_not_initialized,
        error.NotEmpty => code_not_empty,
        error.AccessDenied => code_access_denied,
        error.HwError => code_hw_error,
        error.OutOfRange => code_out_of_range,
        error.ProtocolError => code_protocol_error,
        error.ValidationFailed => code_validation_failed,
        error.NullPtr => code_null_ptr,
        error.Unknown => code_invalid_state,
    };
}

test "error code roundtrip" {
    const std = @import("std");
    try fromCode(code_ok);
    const cases = [_]struct { e: Error, c: Code }{
        .{ .e = error.NoMem, .c = code_no_mem },
        .{ .e = error.InvalidArg, .c = code_invalid_arg },
        .{ .e = error.InvalidState, .c = code_invalid_state },
        .{ .e = error.InvalidSize, .c = code_invalid_size },
        .{ .e = error.NotFound, .c = code_not_found },
        .{ .e = error.NotSupported, .c = code_not_supported },
        .{ .e = error.Busy, .c = code_busy },
        .{ .e = error.Exists, .c = code_exists },
        .{ .e = error.NotInitialized, .c = code_not_initialized },
        .{ .e = error.NotEmpty, .c = code_not_empty },
        .{ .e = error.AccessDenied, .c = code_access_denied },
        .{ .e = error.HwError, .c = code_hw_error },
        .{ .e = error.OutOfRange, .c = code_out_of_range },
        .{ .e = error.ProtocolError, .c = code_protocol_error },
        .{ .e = error.ValidationFailed, .c = code_validation_failed },
        .{ .e = error.NullPtr, .c = code_null_ptr },
    };
    for (cases) |tc| {
        try std.testing.expectEqual(tc.c, toCode(tc.e));
        try std.testing.expectError(tc.e, fromCode(tc.c));
    }
    try std.testing.expectError(error.Unknown, fromCode(0x9999));
}
