//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade over the `ra8_nsc` app-image Ed25519 verification veneer.

const shared = @import("ra8_nsc_appimg_verify.zig");

pub const WireMsg = shared.WireMsg;
pub const sig_bytes: usize = 64;
pub const pubkey_bytes: usize = 32;

// Permanent TrustZone CMSE NSC veneer body boundary defined in `ra8_nsc_appimg_verify_veneer.zig`
// (`libra8_nsc_appimg.a`). W5C note: wire `ed25519_backend` into `ra8_nsc_appimg_verify_facade`
// in `build/workspace/ra8_pkgs.zig` if direct Zig import replaces the static archive.
extern fn ra8_nsc_appimg_ed25519_verify_body(
    ctx: ?*anyopaque,
    msg: ?*const WireMsg,
    signature: ?[*]const u8,
    public_key: ?[*]const u8,
) callconv(.c) u16;

/// Invoke the secure-side Ed25519 verification veneer body with slice bounds.
pub fn verifyEd25519(
    ctx: ?*anyopaque,
    msg: *const WireMsg,
    signature: *const [sig_bytes]u8,
    public_key: *const [pubkey_bytes]u8,
) u16 {
    return ra8_nsc_appimg_ed25519_verify_body(ctx, msg, signature, public_key);
}

test "ra8_nsc facade exposes verifyEd25519" {
    const std = @import("std");
    try std.testing.expect(@hasDecl(@This(), "verifyEd25519"));
    try std.testing.expectEqual(@as(usize, 64), sig_bytes);
    try std.testing.expectEqual(@as(usize, 32), pubkey_bytes);
}
