//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ABI layer for `fw_clock_ra8_resolve`.
//!
//! This file owns what the pure table in `internal/clock_map.zig` refuses to
//! know about: an out-parameter that may be null, and the two `has_` flags the
//! C row carries in place of Zig's optionals. It makes no mapping decision of
//! its own.

const std = @import("std");
const map = @import("clock_map");

/// `ra8_err_t`, which is `enum : uint16_t`, so every C return of it is 16 bits.
pub const ErrCode = u16;

/// `ra8_err.h` codes this membrane can return.
pub const Err = struct {
    pub const ok: ErrCode = 0;
    pub const invalid_arg: ErrCode = 0x103;
    pub const not_found: ErrCode = 0x106;
    pub const not_supported: ErrCode = 0x107;
};

/// `fw_clock_module_t`.
pub const Module = @import("fw_if_api").clock.Module;

/// `fw_clock_ra8_row_t`.
pub const Row = extern struct {
    domain: u8,
    gate: u16,
    has_domain: bool,
    has_gate: bool,
};

// The C header's placeholders for a row that carries no domain and no gate.
// A caller reading `domain` without checking `has_domain` gets these, exactly
// as it did from the C.
const no_domain: u8 = @backingInt(map.Domain.cpuclk0);
const no_gate: u16 = map.Mstp.sram0;

comptime {
    std.debug.assert(@sizeOf(ErrCode) == @sizeOf(u16));
    std.debug.assert(@sizeOf(bool) == 1);
    std.debug.assert(@offsetOf(Row, "domain") == 0);
    std.debug.assert(@offsetOf(Row, "gate") == 2);
    std.debug.assert(@offsetOf(Row, "has_domain") == 4);
    std.debug.assert(@offsetOf(Row, "has_gate") == 5);
}

/// Fill a C row from the table's answer, or leave it blank and say why.
pub fn fill(module: Module, out_row: ?*Row) ErrCode {
    const row = out_row orelse return Err.invalid_arg;

    row.* = .{
        .domain = no_domain,
        .gate = no_gate,
        .has_domain = false,
        .has_gate = false,
    };

    const resolved = map.resolve(module.kind, module.index) catch |fault| return switch (fault) {
        error.BadKind => Err.invalid_arg,
        error.NotFound => Err.not_found,
    };

    if (resolved.domain) |domain| {
        row.domain = @backingInt(domain);
        row.has_domain = true;
    }
    if (resolved.gate) |gate| {
        row.gate = gate;
        row.has_gate = true;
    }

    return Err.ok;
}

pub export fn fw_clock_ra8_resolve(module: Module, out_row: ?*Row) callconv(.c) ErrCode {
    return fill(module, out_row);
}

test "fw_clock_ra8_resolve rejects null out_row and resets row on unknown kind or index" {
    try std.testing.expectEqual(Err.invalid_arg, fw_clock_ra8_resolve(.{ .kind = 1, .index = 0 }, null));

    var row: Row = .{ .domain = 99, .gate = 0x1234, .has_domain = true, .has_gate = true };
    try std.testing.expectEqual(Err.invalid_arg, fw_clock_ra8_resolve(.{ .kind = 255, .index = 0 }, &row));
    try std.testing.expect(!row.has_domain);
    try std.testing.expect(!row.has_gate);
    try std.testing.expectEqual(no_domain, row.domain);
    try std.testing.expectEqual(no_gate, row.gate);

    try std.testing.expectEqual(Err.not_found, fw_clock_ra8_resolve(.{ .kind = 1, .index = 99 }, &row));
    try std.testing.expect(!row.has_domain);
    try std.testing.expect(!row.has_gate);
}

test "fw_clock_ra8_resolve fills domain-only and gated rows from table" {
    var core_row: Row = undefined;
    try std.testing.expectEqual(Err.ok, fw_clock_ra8_resolve(.{ .kind = 1, .index = 0 }, &core_row));
    try std.testing.expect(core_row.has_domain);
    try std.testing.expect(!core_row.has_gate);
    try std.testing.expectEqual(@backingInt(map.Domain.cpuclk0), core_row.domain);

    var uart_row: Row = undefined;
    try std.testing.expectEqual(Err.ok, fw_clock_ra8_resolve(.{ .kind = 2, .index = 0 }, &uart_row));
    try std.testing.expect(uart_row.has_domain);
    try std.testing.expect(uart_row.has_gate);
}
