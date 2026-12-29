//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The peripheral security attribution gate, decided before it is driven.
//!
//! Opening PRC4 and spinning on a read-back is MMIO the ABI layer performs;
//! what a given address and mask actually ask for is decided here.

const regs = @import("regs.zig");

/// What a caller's request amounts to.
pub const Plan = union(enum) {
    /// The address is not a register; refuse before touching the gate.
    reject: regs.ErrCode,
    /// An empty mask asks for nothing: report success and the current value
    /// without ever opening the gate.
    observe,
    /// OR `bits` into the register behind the protection gate.
    apply: u32,
};

/// Valid RA8D2 PSCU peripheral security attribution registers (PSARB..PSARE).
/// Mirrors `libs/hal/ra8_hal/src/internal/mstp.zig` `psar_addrs`.
const allowed_psar_addrs = [_]usize{
    0x4020_4004, // PSARB
    0x4020_4008, // PSARC
    0x4020_400C, // PSARD
    0x4020_4010, // PSARE
};

/// True when `addr` is word-aligned and names a documented PSCU PSAR register.
pub fn isAllowedAddr(addr: usize) bool {
    if (addr == 0 or (addr & 3) != 0) return false;
    for (allowed_psar_addrs) |allowed| {
        if (addr == allowed) return true;
    }
    return false;
}

/// Decide what a `set_ns` request should do.
pub fn plan(addr: usize, ns_mask: u32) Plan {
    if (!isAllowedAddr(addr)) return .{ .reject = regs.Err.invalid_arg };
    if (ns_mask == 0) return .observe;
    return .{ .apply = ns_mask };
}

/// The value a masked write should leave behind. Bits already handed to the
/// Non-Secure world stay handed over; the gate only ever opens access.
pub fn merged(current: u32, ns_mask: u32) u32 {
    return current | ns_mask;
}

/// Whether a read-back shows the write landed.
pub fn settled(seen: u32, ns_mask: u32) bool {
    return seen & ns_mask == ns_mask;
}

test "psar: a null address is refused before the gate opens" {
    const std = @import("std");
    try std.testing.expectEqual(Plan{ .reject = regs.Err.invalid_arg }, plan(0, 0xF));
}

test "psar: an empty mask observes without opening the gate" {
    const std = @import("std");
    try std.testing.expectEqual(Plan.observe, plan(0x4020_4004, 0));
}

test "psar: a real request carries its bits through" {
    const std = @import("std");
    try std.testing.expectEqual(Plan{ .apply = 0xF0 }, plan(0x4020_4004, 0xF0));
    try std.testing.expectEqual(Plan{ .reject = regs.Err.invalid_arg }, plan(0x4000_0000, 0xF0));
    try std.testing.expectEqual(Plan{ .reject = regs.Err.invalid_arg }, plan(0x4020_4005, 0xF0));
}

test "psar: merging only ever adds bits" {
    const std = @import("std");
    try std.testing.expectEqual(@as(u32, 0b1111), merged(0b1100, 0b0011));
    try std.testing.expectEqual(@as(u32, 0b1100), merged(0b1100, 0b1100));
}

test "psar: a read-back settles only once every requested bit is set" {
    const std = @import("std");
    try std.testing.expect(settled(0b1111, 0b0011));
    try std.testing.expect(!settled(0b1101, 0b0011));
    try std.testing.expect(settled(0, 0));
}

test "psar: the spin bound is a real bound" {
    const std = @import("std");
    try std.testing.expect(regs.Psar.readback_spins > 0);
}
