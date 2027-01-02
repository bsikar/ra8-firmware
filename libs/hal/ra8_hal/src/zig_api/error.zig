//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical Zig error set and lossless `u16` status-code conversion helpers
//! for `ra8_hal`.

const std = @import("std");
const hal_common = @import("../hal_common.zig");

/// Raw HAL status code type (`0` = success). Preserved for ABI compatibility.
pub const StatusCode = u16;

/// Canonical `u16` status code constants unified across `ra8_hal`.
pub const codes = struct {
    pub const ok: u16 = hal_common.ok;
    pub const fail: u16 = hal_common.fail;
    pub const no_mem: u16 = hal_common.err_no_mem;
    pub const invalid_arg: u16 = hal_common.err_invalid_arg;
    pub const invalid_state: u16 = hal_common.err_invalid_state;
    pub const invalid_size: u16 = hal_common.err_invalid_size;
    pub const not_found: u16 = 0x0106;
    pub const not_supported: u16 = hal_common.err_not_supported;
    pub const timeout: u16 = 0x0108;
    pub const busy: u16 = 0x0109;
    pub const no_data: u16 = hal_common.err_no_data;
    pub const exists: u16 = hal_common.err_exists;
    pub const empty: u16 = 0x010D;
    pub const not_initialized: u16 = hal_common.err_not_initialized;
    pub const hw_init_failed: u16 = hal_common.err_hw_init_failed;
    pub const hw_timeout: u16 = hal_common.err_hw_timeout;
    pub const hw_error: u16 = hal_common.err_hw_error;
    pub const invalid_port: u16 = 0x0206;
    pub const invalid_pin: u16 = 0x0207;
    pub const out_of_range: u16 = hal_common.err_out_of_range;
    pub const crc_mismatch: u16 = 0x0405;
    pub const nack: u16 = 0x0407;
    pub const conflict: u16 = 0x0408;
    pub const validation_failed: u16 = hal_common.err_validation_failed;
    pub const checksum_mismatch: u16 = hal_common.err_checksum_mismatch;
    pub const null_ptr: u16 = hal_common.err_null_ptr;
};

/// Canonical Zig error set mapped losslessly from `ra8_hal` `u16` status codes.
pub const Error = error{
    Fail,
    NoMem,
    InvalidArg,
    InvalidState,
    InvalidSize,
    NotFound,
    NotSupported,
    Timeout,
    Busy,
    NoData,
    Exists,
    Empty,
    NotInitialized,
    HwInitFailed,
    HwTimeout,
    HwError,
    InvalidPort,
    InvalidPin,
    OutOfRange,
    CrcMismatch,
    Nack,
    Conflict,
    ValidationFailed,
    ChecksumMismatch,
    NullPtr,
    Unknown,
};

/// Convert a raw `ra8_hal` `u16` status code into `Error!void`.
pub inline fn toError(code: u16) Error!void {
    return switch (code) {
        codes.ok => {},
        codes.fail => error.Fail,
        codes.no_mem => error.NoMem,
        codes.invalid_arg => error.InvalidArg,
        codes.invalid_state => error.InvalidState,
        codes.invalid_size => error.InvalidSize,
        codes.not_found => error.NotFound,
        codes.not_supported => error.NotSupported,
        codes.timeout => error.Timeout,
        codes.busy => error.Busy,
        codes.no_data => error.NoData,
        codes.exists => error.Exists,
        codes.empty => error.Empty,
        codes.not_initialized => error.NotInitialized,
        codes.hw_init_failed => error.HwInitFailed,
        codes.hw_timeout => error.HwTimeout,
        codes.hw_error => error.HwError,
        codes.invalid_port => error.InvalidPort,
        codes.invalid_pin => error.InvalidPin,
        codes.out_of_range => error.OutOfRange,
        codes.crc_mismatch => error.CrcMismatch,
        codes.nack => error.Nack,
        codes.conflict => error.Conflict,
        codes.validation_failed => error.ValidationFailed,
        codes.checksum_mismatch => error.ChecksumMismatch,
        codes.null_ptr => error.NullPtr,
        else => error.Unknown,
    };
}

/// Alias for `toError`.
pub const check = toError;

/// Convert a canonical `Error` back to its `u16` HAL status code.
pub inline fn fromError(err: Error) u16 {
    return switch (err) {
        error.Fail => codes.fail,
        error.NoMem => codes.no_mem,
        error.InvalidArg => codes.invalid_arg,
        error.InvalidState => codes.invalid_state,
        error.InvalidSize => codes.invalid_size,
        error.NotFound => codes.not_found,
        error.NotSupported => codes.not_supported,
        error.Timeout => codes.timeout,
        error.Busy => codes.busy,
        error.NoData => codes.no_data,
        error.Exists => codes.exists,
        error.Empty => codes.empty,
        error.NotInitialized => codes.not_initialized,
        error.HwInitFailed => codes.hw_init_failed,
        error.HwTimeout => codes.hw_timeout,
        error.HwError => codes.hw_error,
        error.InvalidPort => codes.invalid_port,
        error.InvalidPin => codes.invalid_pin,
        error.OutOfRange => codes.out_of_range,
        error.CrcMismatch => codes.crc_mismatch,
        error.Nack => codes.nack,
        error.Conflict => codes.conflict,
        error.ValidationFailed => codes.validation_failed,
        error.ChecksumMismatch => codes.checksum_mismatch,
        error.NullPtr => codes.null_ptr,
        error.Unknown => codes.fail,
    };
}

test "toError and fromError round-trip every canonical status code" {
    try toError(codes.ok);
    const known = [_]u16{
        codes.fail,
        codes.no_mem,
        codes.invalid_arg,
        codes.invalid_state,
        codes.invalid_size,
        codes.not_found,
        codes.not_supported,
        codes.timeout,
        codes.busy,
        codes.no_data,
        codes.exists,
        codes.empty,
        codes.not_initialized,
        codes.hw_init_failed,
        codes.hw_timeout,
        codes.hw_error,
        codes.invalid_port,
        codes.invalid_pin,
        codes.out_of_range,
        codes.crc_mismatch,
        codes.nack,
        codes.conflict,
        codes.validation_failed,
        codes.checksum_mismatch,
        codes.null_ptr,
    };
    for (known) |code| {
        if (toError(code)) |_| {
            return error.TestExpectedError;
        } else |err| {
            try std.testing.expectEqual(code, fromError(err));
        }
    }
    try std.testing.expectError(error.Unknown, toError(0xFFFF));
    try std.testing.expectEqual(codes.fail, fromError(error.Unknown));
}
