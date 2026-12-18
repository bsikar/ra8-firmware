//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Which port owns each GPT channel. The timer and PWM adapters drive the
//! same ten GPT32 channels, so a channel opened through one port reads busy
//! to the other until it is closed. Pure state, so it is the part with a host
//! unit test; the ops over it are covered by the host integration suites.

const Err = @import("err").Err;

/// GPT320..GPT329, the channel count both adapters expose.
pub const channel_count: u8 = 10;

/// `fw_gpt_ra8_owner_t`.
pub const Owner = enum(u8) {
    none = 0,
    timer = 1,
    pwm = 2,
};

var owners: [channel_count]Owner = @splat(.none);

/// Take a free channel for `owner`.
pub fn claim(channel: u8, owner: Owner) u16 {
    if (channel >= channel_count or owner == .none) return Err.invalid_arg;
    if (owners[channel] != .none) return Err.busy;
    owners[channel] = owner;
    return Err.ok;
}

/// Whether `owner` currently holds `channel`.
pub fn ownedBy(channel: u8, owner: Owner) bool {
    return channel < channel_count and owner != .none and owners[channel] == owner;
}

/// Free `channel` if, and only if, `owner` holds it.
pub fn release(channel: u8, owner: Owner) void {
    if (ownedBy(channel, owner)) owners[channel] = .none;
}

/// Free every channel. Test-only: the adapters have no global reset.
fn resetForTest() void {
    owners = @splat(.none);
}

// --- tests ---

const std = @import("std");
test "a free channel is claimed once, then reads busy to either port" {
    resetForTest();
    try std.testing.expectEqual(Err.ok, claim(3, .timer));
    try std.testing.expectEqual(Err.busy, claim(3, .timer));
    try std.testing.expectEqual(Err.busy, claim(3, .pwm));
    try std.testing.expect(ownedBy(3, .timer));
    try std.testing.expect(!ownedBy(3, .pwm));
}

test "release frees only for the holder" {
    resetForTest();
    try std.testing.expectEqual(Err.ok, claim(0, .pwm));
    release(0, .timer);
    try std.testing.expect(ownedBy(0, .pwm));
    release(0, .pwm);
    try std.testing.expect(!ownedBy(0, .pwm));
    try std.testing.expectEqual(Err.ok, claim(0, .timer));
}

test "out-of-range channel and the none owner are rejected" {
    resetForTest();
    try std.testing.expectEqual(Err.invalid_arg, claim(channel_count, .timer));
    try std.testing.expectEqual(Err.invalid_arg, claim(0, .none));
    try std.testing.expect(!ownedBy(channel_count, .timer));
    try std.testing.expect(!ownedBy(0, .none));
}

test "every channel can be held at once" {
    resetForTest();
    var ch: u8 = 0;
    while (ch < channel_count) : (ch += 1) {
        const owner: Owner = if (ch % 2 == 0) .timer else .pwm;
        try std.testing.expectEqual(Err.ok, claim(ch, owner));
    }
}
