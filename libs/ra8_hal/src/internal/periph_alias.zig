//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The IDAU bit[28]=1 Non-secure alias of a peripheral base (RA8FW-833).
//! A TrustZone Non-secure image reaches its peripherals at the Secure base
//! plus 0x1000_0000, which is what the C picks with RA8_PERIPH_NS_ALIAS in
//! `ra8_mstp` registers and `ra8_usb` registers. The ABI units pass the
//! archive's `periph_ns_alias` build option as `ns`.

/// IDAU attribution bit: set on every Non-secure peripheral alias.
pub const ns_bit: usize = 0x1000_0000;

/// The base an image uses: the Secure alias, or its Non-secure alias when `ns`.
pub fn of(secure_base: usize, ns: bool) usize {
    return if (ns) secure_base | ns_bit else secure_base;
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

test "a Secure image keeps the Secure base" {
    try std.testing.expectEqual(@as(usize, 0x40203000), test_sut.of(0x40203000, false));
    try std.testing.expectEqual(@as(usize, 0x40250000), test_sut.of(0x40250000, false));
}

test "a Non-secure image sets IDAU bit 28" {
    try std.testing.expectEqual(@as(usize, 0x50203000), test_sut.of(0x40203000, true));
    try std.testing.expectEqual(@as(usize, 0x50250000), test_sut.of(0x40250000, true));
    try std.testing.expectEqual(@as(usize, 0x50351000), test_sut.of(0x40351000, true));
}
