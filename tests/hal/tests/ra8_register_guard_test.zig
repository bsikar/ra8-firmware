//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_register_guard.h nesting semantics.

const c = @import("hal_part2_compat");

test "register guard enter and exit compiles" {
    var guard: c.ra8_register_guard_t = .{};
    c.ra8_register_guard_enter(&guard);
    c.ra8_register_guard_exit(&guard);
}

test "register guard nested enter and exit" {
    var outer: c.ra8_register_guard_t = .{};
    var inner: c.ra8_register_guard_t = .{};
    c.ra8_register_guard_enter(&outer);
    c.ra8_register_guard_enter(&inner);
    c.ra8_register_guard_exit(&inner);
    c.ra8_register_guard_exit(&outer);
}
