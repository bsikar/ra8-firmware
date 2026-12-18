//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The `ra8_err_t` values this library returns, and nothing else.
//!
//!. The C header is the source of truth
//! for the numbering; these are the subset `fw_secure_app` actually hands
//! back, kept as a `u16` enum so the values cross the ABI unchanged.

/// The `ra8_err_t` subset this library returns.
pub const Err = enum(u16) {
    ok = 0,
    no_mem = 0x102,
    invalid_arg = 0x103,
    invalid_state = 0x104,
    invalid_size = 0x105,
    not_found = 0x106,
    not_supported = 0x107,
    no_data = 0x10A,
    null_ptr = 0x504,

    /// The wire value, for an `export fn` that has to hand back a bare `u16`.
    pub fn code(self: Err) u16 {
        return @backingInt(self);
    }
};

// --- tests ---

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const std = @import("std");
    const vocab = @import("vocab.zig");

    test "error codes match ra8_err.h" {
        try std.testing.expectEqual(@as(u16, 0), vocab.Err.ok.code());
        try std.testing.expectEqual(@as(u16, 0x103), vocab.Err.invalid_arg.code());
        try std.testing.expectEqual(@as(u16, 0x104), vocab.Err.invalid_state.code());
        try std.testing.expectEqual(@as(u16, 0x105), vocab.Err.invalid_size.code());
        try std.testing.expectEqual(@as(u16, 0x106), vocab.Err.not_found.code());
        try std.testing.expectEqual(@as(u16, 0x107), vocab.Err.not_supported.code());
        try std.testing.expectEqual(@as(u16, 0x10A), vocab.Err.no_data.code());
        try std.testing.expectEqual(@as(u16, 0x504), vocab.Err.null_ptr.code());
    }

    test "the enum crosses the ABI as uint16_t" {
        try std.testing.expectEqual(@as(usize, 2), @sizeOf(vocab.Err));
    }

    test "success is the only zero value" {
        try std.testing.expectEqual(@as(u16, 0), vocab.Err.ok.code());
        const info = @typeInfo(vocab.Err).@"enum";
        inline for (info.field_names, info.field_values) |name, value| {
            if (!std.mem.eql(u8, name, "ok")) {
                try std.testing.expect(value != 0);
            }
        }
    }
};
