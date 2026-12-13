//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding bounded-buffer Zig crypto provider, RSIP hardware hooks,
//! ASN.1 DER / X.509 v3 verifier, and RFC 8446 TLS 1.3 stack.

pub const std = @import("std");

test "std.crypto primitives availability" {
    const Sha256 = std.crypto.hash.sha2.Sha256;
    var out: [32]u8 = undefined;
    Sha256.hash("", &out, .{});
    try std.testing.expectEqual(@as(u8, 0xe3), out[0]);
}
