//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneer: secure key vault challenge-response.

const std = @import("std");
const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_tag = "NSCKV";
const ra8_key_vault_chal_bytes: u32 = 32;
const ra8_key_vault_digest_bytes: u32 = 32;

const fw_key_vault_sha256_xor_challenge = @import("fw_secure_app").abi.fw_key_vault_sha256_xor_challenge;

// Permanent TrustZone CMSE NSC entry veneer(s) (AAPCS across SG gateway).
pub fn challenge(slot: u16, ns_chal: ?[*]const u8, ns_digest: ?[*]u8) callconv(.c) abi.Err {
    const chal_ptr = ns_chal orelse {
        abi.ra8_log_emit_error(s_tag, "challenge: ns_chal");
        return abi.null_ptr;
    };
    const digest_ptr = ns_digest orelse {
        abi.ra8_log_emit_error(s_tag, "challenge: ns_digest");
        return abi.null_ptr;
    };
    if (!cmse.nsRangeR(chal_ptr, ra8_key_vault_chal_bytes)) return abi.invalid_arg;
    if (!cmse.nsRangeRW(digest_ptr, ra8_key_vault_digest_bytes)) return abi.invalid_arg;
    var local_chal: [ra8_key_vault_chal_bytes]u8 = undefined;
    var local_digest: [ra8_key_vault_digest_bytes]u8 = @splat(0);
    defer std.crypto.secureZero(u8, &local_chal);
    defer std.crypto.secureZero(u8, &local_digest);
    @memcpy(&local_chal, chal_ptr[0..ra8_key_vault_chal_bytes]);
    const rc = fw_key_vault_sha256_xor_challenge(slot, &local_chal, &local_digest);
    if (rc == abi.ok) {
        @memcpy(digest_ptr[0..ra8_key_vault_digest_bytes], &local_digest);
    }
    return rc;
}

comptime {
    cmse.exportVeneer("ra8_nsc_key_vault_challenge", &challenge, .u16_err);
}
