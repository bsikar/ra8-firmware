//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Symbolic decoding for the Configurable Fault Status Register (CFSR).
//!
//! Cause bits and address-validity bits are deliberately separate. A validity
//! bit says whether MMFAR or BFAR can be trusted; it is not itself a fault
//! cause. The exception reporter walks the static cause table in architectural
//! bit order and emits every asserted cause without allocating in fault context.

/// One architectural CFSR cause bit and the stable text written to the log.
pub const Cause = struct {
    mask: u32,
    message: [:0]const u8,

    pub fn asserted(self: Cause, cfsr: u32) bool {
        return cfsr & self.mask != 0;
    }
};

/// CFSR field bits that qualify an accompanying fault-address register.
pub const valid = struct {
    pub const mmfar: u32 = 1 << 7;
    pub const bfar: u32 = 1 << 15;
};

/// Every CFSR cause bit, ordered from MMFSR through BFSR to UFSR.
///
/// MMARVALID and BFARVALID are intentionally absent: they qualify addresses
/// returned by `mmFaultAddress` and `busFaultAddress` instead of naming causes.
pub const causes = [_]Cause{
    .{ .mask = 1 << 0, .message = "cause=IACCVIOL" },
    .{ .mask = 1 << 1, .message = "cause=DACCVIOL" },
    .{ .mask = 1 << 3, .message = "cause=MUNSTKERR" },
    .{ .mask = 1 << 4, .message = "cause=MSTKERR" },
    .{ .mask = 1 << 5, .message = "cause=MLSPERR" },
    .{ .mask = 1 << 8, .message = "cause=IBUSERR" },
    .{ .mask = 1 << 9, .message = "cause=PRECISERR" },
    .{ .mask = 1 << 10, .message = "cause=IMPRECISERR" },
    .{ .mask = 1 << 11, .message = "cause=UNSTKERR" },
    .{ .mask = 1 << 12, .message = "cause=STKERR" },
    .{ .mask = 1 << 13, .message = "cause=LSPERR" },
    .{ .mask = 1 << 16, .message = "cause=UNDEFINSTR" },
    .{ .mask = 1 << 17, .message = "cause=INVSTATE" },
    .{ .mask = 1 << 18, .message = "cause=INVPC" },
    .{ .mask = 1 << 19, .message = "cause=NOCP" },
    .{ .mask = 1 << 20, .message = "cause=STKOF" },
    .{ .mask = 1 << 24, .message = "cause=UNALIGNED" },
    .{ .mask = 1 << 25, .message = "cause=DIVBYZERO" },
};

/// Return MMFAR only when CFSR says the register is valid for this fault.
pub fn mmFaultAddress(cfsr: u32, mmfar: u32) ?u32 {
    return if (cfsr & valid.mmfar != 0) mmfar else null;
}

/// Return BFAR only when CFSR says the register is valid for this fault.
pub fn busFaultAddress(cfsr: u32, bfar: u32) ?u32 {
    return if (cfsr & valid.bfar != 0) bfar else null;
}

test "CFSR cause table entries are strictly ordered, non-overlapping, and exclude validity bits" {
    const std = @import("std");
    var seen: u32 = 0;
    var prev_mask: u32 = 0;
    for (causes) |c| {
        try std.testing.expect(@popCount(c.mask) == 1);
        try std.testing.expect(c.mask > prev_mask);
        try std.testing.expectEqual(@as(u32, 0), seen & c.mask);
        try std.testing.expectEqual(@as(u32, 0), c.mask & (valid.mmfar | valid.bfar));
        try std.testing.expect(c.asserted(c.mask));
        try std.testing.expect(!c.asserted(0));
        seen |= c.mask;
        prev_mask = c.mask;
    }
}

test "mmFaultAddress and busFaultAddress gate addresses on MMARVALID and BFARVALID" {
    const std = @import("std");
    try std.testing.expectEqual(@as(?u32, null), mmFaultAddress(0, 0x2000_0100));
    try std.testing.expectEqual(@as(?u32, 0x2000_0100), mmFaultAddress(valid.mmfar, 0x2000_0100));
    try std.testing.expectEqual(@as(?u32, null), mmFaultAddress(valid.bfar, 0x2000_0100));

    try std.testing.expectEqual(@as(?u32, null), busFaultAddress(0, 0x4000_0200));
    try std.testing.expectEqual(@as(?u32, 0x4000_0200), busFaultAddress(valid.bfar, 0x4000_0200));
    try std.testing.expectEqual(@as(?u32, null), busFaultAddress(valid.mmfar, 0x4000_0200));
}
