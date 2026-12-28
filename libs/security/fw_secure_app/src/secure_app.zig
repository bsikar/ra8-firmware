//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Minimal NSC archive bridge for `fw_secure_app`:
//! - `fw_key_vault_sha256_xor_challenge` for untouched `ra8_nsc/src/ra8_nsc_key_vault.zig`
//! - singleton state accessors shared between `ra8_nsc.a` and native Zig callers.

const ota = @import("internal/ota.zig");
const vault = @import("internal/vault.zig");
const vocab = @import("internal/vocab.zig");

const Err = vocab.Err;

pub export fn fw_key_vault_sha256_xor_challenge(
    slot: u16,
    challenge: ?[*]const u8,
    out: ?[*]u8,
) u16 {
    const chal = challenge orelse return Err.null_ptr.code();
    const dst = out orelse return Err.null_ptr.code();
    return vault.sha256XorChallenge(
        slot,
        chal[0..vault.Limits.chal_bytes],
        dst[0..vault.Limits.digest_bytes],
    ).code();
}

pub export fn fw_secure_app_vault_state() callconv(.c) *vault.State {
    return &vault.local_state;
}

pub export fn fw_secure_app_ota_state() callconv(.c) *ota.State {
    return &ota.local_state;
}
