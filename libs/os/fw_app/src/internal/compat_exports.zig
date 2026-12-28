//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Isolated `.fwapp`/`.rmod` Ed25519 signature-verification C-ABI export
//! (`ra8_appimg_ed25519_verify`) paired with the TrustZone NSC veneer
//! `ra8_nsc_appimg_ed25519_verify`. Referenced by
//! `examples/rtos_modules/mod_sd_hello_m85/src/verify.zig` and
//! `tests/misc/tests/ra8_appimg_verify.zig`.

const backend = @import("ed25519_backend.zig");

/// Preserved `.fwapp`/`.rmod` Ed25519 verify ABI entry point (`ra8_appimg_verify_fn`).
pub export fn ra8_appimg_ed25519_verify(
    ctx: ?*anyopaque,
    msg: ?*const backend.WireMsg,
    signature: ?[*]const u8,
    public_key: ?[*]const u8,
) callconv(.c) u16 {
    return backend.verify(ctx, msg, signature, public_key);
}
