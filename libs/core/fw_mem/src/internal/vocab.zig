//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The vocabulary of the Zig side of `fw_mem`: the error codes and slab allocator limits. Named once here so the
//! membrane and the implementation cannot drift apart from the headers.

const std = @import("std");

/// Wire/ABI status code (`u16`).
pub const Err = enum(u16) {
    ok = 0,
    no_mem = 0x102,
    invalid_arg = 0x103,
    invalid_state = 0x104,
    invalid_size = 0x105,
    not_found = 0x106,
    not_supported = 0x107,
    busy = 0x109,
    out_of_range = 0x208,
    null_ptr = 0x504,
    /// Other modules publish additional codes than this library raises, and the page
    /// cache hands its own back through `fw_vmem_get`. They pass through
    /// untouched rather than being collapsed into one of the names above.
    _,

    /// The value the C membrane returns.
    pub fn code(self: Err) u16 {
        return @backingInt(self);
    }

    /// A code arriving from C.
    pub fn from(code_value: u16) Err {
        return @fromBackingInt(@intCast(code_value));
    }
};

/// ABI type `Error`.
pub const Error = error{
    NoMem,
    InvalidArg,
    InvalidState,
    InvalidSize,
    NotFound,
    NotSupported,
    Busy,
    OutOfRange,
    NullPtr,
    Unknown,
};

pub fn toError(e: Err) Error!void {
    return switch (e) {
        .ok => {},
        .no_mem => error.NoMem,
        .invalid_arg => error.InvalidArg,
        .invalid_state => error.InvalidState,
        .invalid_size => error.InvalidSize,
        .not_found => error.NotFound,
        .not_supported => error.NotSupported,
        .busy => error.Busy,
        .out_of_range => error.OutOfRange,
        .null_ptr => error.NullPtr,
        else => error.Unknown,
    };
}

pub fn fromError(err: Error) Err {
    return switch (err) {
        error.NoMem => .no_mem,
        error.InvalidArg => .invalid_arg,
        error.InvalidState => .invalid_state,
        error.InvalidSize => .invalid_size,
        error.NotFound => .not_found,
        error.NotSupported => .not_supported,
        error.Busy => .busy,
        error.OutOfRange => .out_of_range,
        error.NullPtr => .null_ptr,
        error.Unknown => .invalid_state,
    };
}

pub const SlabLimits = struct {
    /// `SlabLimits.nil`: freelist terminator.
    pub const nil: u32 = 0xFFFF_FFFF;
    /// `SlabLimits.min_cell_bytes`: a cell must hold one index.
    pub const min_cell_bytes: u32 = 4;
    /// `SlabLimits.align_bytes`: required cell-size and buffer alignment.
    pub const align_bytes: u32 = 4;
};

comptime {
    std.debug.assert(@sizeOf(Err) == 2);
    std.debug.assert(SlabLimits.min_cell_bytes == @sizeOf(u32));
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const vocab = @import("vocab.zig");

    test "error codes match ra8_err numeric contract" {
        try std.testing.expectEqual(@as(u16, 0), vocab.Err.ok.code());
        try std.testing.expectEqual(@as(u16, 0x102), vocab.Err.no_mem.code());
        try std.testing.expectEqual(@as(u16, 0x103), vocab.Err.invalid_arg.code());
        try std.testing.expectEqual(@as(u16, 0x104), vocab.Err.invalid_state.code());
        try std.testing.expectEqual(@as(u16, 0x105), vocab.Err.invalid_size.code());
        try std.testing.expectEqual(@as(u16, 0x504), vocab.Err.null_ptr.code());
    }

    test "published limits match the headers" {
        try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), vocab.SlabLimits.nil);
        try std.testing.expectEqual(@as(u32, 4), vocab.SlabLimits.min_cell_bytes);
        try std.testing.expectEqual(@as(u32, 4), vocab.SlabLimits.align_bytes);
    }
};
