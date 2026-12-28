//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for register guard nesting semantics.

const c = @import("hal_part2_api");

test "register guard enter and exit compiles" {
    var guard: c.Ra8RegisterGuard = .{};
    c.ra8_register_guard_enter(&guard);
    c.ra8_register_guard_exit(&guard);
}

test "register guard nested enter and exit" {
    var outer: c.Ra8RegisterGuard = .{};
    var inner: c.Ra8RegisterGuard = .{};
    c.ra8_register_guard_enter(&outer);
    c.ra8_register_guard_enter(&inner);
    c.ra8_register_guard_exit(&inner);
    c.ra8_register_guard_exit(&outer);
}
