//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The pin-claim registry: one bit per port/pin, so two drivers cannot
//! configure the same physical pin without the second one being told.
//!
//! Pure logic. No MMIO, no logging, no C types. The membrane in
//! `src/pin_validator_abi.zig` puts the `ra8_err_t` contract back on and
//! does the logging the C did.

const std = @import("std");

/// Geometry of the packed `ra8_port_pin_t` id and the tables behind it.
pub const limits = struct {
    /// Ports 0..14 on the RA8 package.
    pub const port_count: u8 = 15;
    /// Pins per port.
    pub const pin_count: u8 = 16;
    /// Every port/pin pair that can be claimed.
    pub const slot_count: u16 = @as(u16, port_count) * @as(u16, pin_count);
    /// The port index lives in the high byte of the packed id.
    pub const port_shift: u4 = 8;
};

/// Why a packed pin id could not be turned into a slot.
pub const IndexError = error{
    /// The port half is past the last port on the package.
    InvalidPort,
    /// The pin half is past the last pin on a port.
    InvalidPin,
};

/// The slot a packed `ra8_port_pin_t` names, or why it names none.
pub fn slotOf(packed_pin: u16) IndexError!u16 {
    const port: u8 = @truncate(packed_pin >> limits.port_shift);
    const pin: u8 = @truncate(packed_pin);

    if (port >= limits.port_count) return IndexError.InvalidPort;
    if (pin >= limits.pin_count) return IndexError.InvalidPin;

    return (@as(u16, port) * @as(u16, limits.pin_count)) + @as(u16, pin);
}

/// One owner tag per slot, and one claimed bit per slot.
///
/// The owner tags are write-only by design: the C kept the same table and
/// nothing in the tree ever read it back. It is there to be legible in a
/// debugger when two drivers fight over a pin, so it is kept as the opaque
/// pointer the caller handed over and never dereferenced. That is also why
/// it is not a slice: forming one would mean reading a string this module
/// has no business reading.
pub const Registry = struct {
    claimed: std.StaticBitSet(limits.slot_count) = .empty,
    owners: [limits.slot_count]?*const anyopaque = @splat(null),

    /// A slot that is already claimed cannot be claimed again.
    pub const ClaimError = error{AlreadyClaimed};

    pub fn claim(self: *Registry, slot: u16, owner: *const anyopaque) ClaimError!void {
        if (self.claimed.isSet(slot)) return ClaimError.AlreadyClaimed;
        self.claimed.set(slot);
        self.owners[slot] = owner;
    }

    /// Releasing a slot nobody holds is not an error, as it was not in the C.
    pub fn release(self: *Registry, slot: u16) void {
        self.claimed.unset(slot);
        self.owners[slot] = null;
    }

    pub fn isClaimed(self: *const Registry, slot: u16) bool {
        return self.claimed.isSet(slot);
    }

    pub fn reset(self: *Registry) void {
        self.claimed = .empty;
        self.owners = @splat(null);
    }
};

// --- tests ---

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const registry = @import("registry.zig");

    const led1: u16 = 0x0600;
    const led2: u16 = 0x0303;
    const led3: u16 = 0x0A07;

    test "slotOf packs port and pin the way the C header documents" {
        try std.testing.expectEqual(@as(u16, 6 * 16 + 0), try registry.slotOf(led1));
        try std.testing.expectEqual(@as(u16, 3 * 16 + 3), try registry.slotOf(led2));
        try std.testing.expectEqual(@as(u16, 10 * 16 + 7), try registry.slotOf(led3));
        try std.testing.expectEqual(@as(u16, 0), try registry.slotOf(0x0000));
    }

    test "slotOf rejects a port past the package" {
        try std.testing.expectError(registry.IndexError.InvalidPort, registry.slotOf(0x0F00));
        try std.testing.expectError(registry.IndexError.InvalidPort, registry.slotOf(0xFFFE));
    }

    test "slotOf rejects a pin past the port" {
        try std.testing.expectError(registry.IndexError.InvalidPin, registry.slotOf(0x0010));
        try std.testing.expectError(registry.IndexError.InvalidPin, registry.slotOf(0x00FE));
    }

    test "the last legal slot is the last entry of the table" {
        const last = (@as(u16, registry.limits.port_count - 1) << registry.limits.port_shift) |
            @as(u16, registry.limits.pin_count - 1);
        try std.testing.expectEqual(registry.limits.slot_count - 1, try registry.slotOf(last));
    }

    test "a fresh registry claims nothing" {
        var state: registry.Registry = .{};
        for (0..registry.limits.slot_count) |slot| {
            try std.testing.expect(!state.isClaimed(@intCast(slot)));
        }
    }

    test "claim then query" {
        var state: registry.Registry = .{};
        const owner: []const u8 = "TEST";
        try state.claim(try registry.slotOf(led1), owner.ptr);
        try std.testing.expect(state.isClaimed(try registry.slotOf(led1)));
        try std.testing.expect(!state.isClaimed(try registry.slotOf(led2)));
    }

    test "a second claim on the same slot is refused and leaves the first owner" {
        var state: registry.Registry = .{};
        const first: []const u8 = "FIRST";
        const second: []const u8 = "SECOND";
        const slot = try registry.slotOf(led1);

        try state.claim(slot, first.ptr);
        try std.testing.expectError(registry.Registry.ClaimError.AlreadyClaimed, state.claim(slot, second.ptr));
        try std.testing.expectEqual(@as(?*const anyopaque, first.ptr), state.owners[slot]);
    }

    test "release allows reclaim and clears the owner" {
        var state: registry.Registry = .{};
        const owner: []const u8 = "TEST";
        const slot = try registry.slotOf(led1);

        try state.claim(slot, owner.ptr);
        state.release(slot);
        try std.testing.expect(!state.isClaimed(slot));
        try std.testing.expectEqual(@as(?*const anyopaque, null), state.owners[slot]);
        try state.claim(slot, owner.ptr);
    }

    test "releasing a slot nobody holds is not an error, as in the C" {
        var state: registry.Registry = .{};
        const slot = try registry.slotOf(led2);
        state.release(slot);
        try std.testing.expect(!state.isClaimed(slot));
    }

    test "neighbouring slots are independent bits" {
        var state: registry.Registry = .{};
        const owner: []const u8 = "TEST";
        try state.claim(try registry.slotOf(0x0300), owner.ptr);
        try state.claim(try registry.slotOf(0x0302), owner.ptr);

        try std.testing.expect(state.isClaimed(try registry.slotOf(0x0300)));
        try std.testing.expect(!state.isClaimed(try registry.slotOf(0x0301)));
        try std.testing.expect(state.isClaimed(try registry.slotOf(0x0302)));
    }

    test "reset clears every claim and every owner" {
        var state: registry.Registry = .{};
        const owner: []const u8 = "TEST";
        for (0..registry.limits.slot_count) |slot| {
            try state.claim(@intCast(slot), owner.ptr);
        }
        state.reset();
        for (0..registry.limits.slot_count) |slot| {
            try std.testing.expect(!state.isClaimed(@intCast(slot)));
            try std.testing.expectEqual(@as(?*const anyopaque, null), state.owners[slot]);
        }
    }
};
