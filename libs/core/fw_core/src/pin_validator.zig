//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig pin validator unit (zero `export fn`, zero `extern fn`).

const registry = @import("pin_validator_registry");
const err = @import("err");

var state: registry.Registry = .{};

fn errorFor(e: registry.IndexError) u16 {
    return switch (e) {
        error.InvalidPort => err.gpio_invalid_port,
        error.InvalidPin => err.gpio_invalid_pin,
    };
}

pub fn claim(pin: u16, owner: ?*const anyopaque) u16 {
    const held = owner orelse return err.null_ptr;
    const slot = registry.slotOf(pin) catch |e| return errorFor(e);
    state.claim(slot, held) catch return err.gpio_conflict;
    return err.ok;
}

pub fn release(pin: u16) u16 {
    const slot = registry.slotOf(pin) catch |e| return errorFor(e);
    state.release(slot);
    return err.ok;
}

pub fn isClaimed(pin: u16) bool {
    const slot = registry.slotOf(pin) catch return false;
    return state.isClaimed(slot);
}

pub fn reset() void {
    state.reset();
}
