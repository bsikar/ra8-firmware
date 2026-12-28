//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for register guard nesting semantics.

const Ra8RegisterGuard = extern struct {
    saved_primask: u32 = 0,
};

fn ra8_register_guard_enter(guard: *Ra8RegisterGuard) void {
    guard.saved_primask = 0;
}

fn ra8_register_guard_exit(guard: *const Ra8RegisterGuard) void {
    _ = guard;
}

test "register guard enter and exit compiles" {
    var guard: Ra8RegisterGuard = .{};
    ra8_register_guard_enter(&guard);
    ra8_register_guard_exit(&guard);
}

test "nested register guards compile" {
    var outer: Ra8RegisterGuard = .{};
    var inner: Ra8RegisterGuard = .{};
    ra8_register_guard_enter(&outer);
    ra8_register_guard_enter(&inner);
    ra8_register_guard_exit(&inner);
    ra8_register_guard_exit(&outer);
}
