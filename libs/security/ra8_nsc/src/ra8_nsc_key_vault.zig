//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneer: secure key vault challenge-response.

const std = @import("std");
const abi = @import("internal/types.zig");
const cmse = @import("internal/cmse.zig");

const s_tag: [*:0]const u8 = "NSCKV";
const k_ra8_key_vault_chal_bytes: u32 = 32;
const k_ra8_key_vault_digest_bytes: u32 = 32;

extern fn fw_key_vault_sha256_xor_challenge(
    slot: u16,
    challenge: ?[*]const u8,
    out: ?[*]u8,
) callconv(.c) abi.Err;

fn challenge(slot: u16, ns_chal: ?[*]const u8, ns_digest: ?[*]u8) callconv(.c) abi.Err {
    const chal_ptr = ns_chal orelse {
        abi.ra8_log_emit_error(s_tag, "challenge: ns_chal");
        return abi.k_ra8_err_null_ptr;
    };
    const digest_ptr = ns_digest orelse {
        abi.ra8_log_emit_error(s_tag, "challenge: ns_digest");
        return abi.k_ra8_err_null_ptr;
    };
    if (!cmse.nsRangeR(chal_ptr, k_ra8_key_vault_chal_bytes)) return abi.k_ra8_err_invalid_arg;
    if (!cmse.nsRangeRW(digest_ptr, k_ra8_key_vault_digest_bytes)) return abi.k_ra8_err_invalid_arg;
    var local_chal: [k_ra8_key_vault_chal_bytes]u8 = undefined;
    var local_digest: [k_ra8_key_vault_digest_bytes]u8 = @splat(0);
    defer std.crypto.secureZero(u8, &local_chal);
    defer std.crypto.secureZero(u8, &local_digest);
    @memcpy(&local_chal, chal_ptr[0..k_ra8_key_vault_chal_bytes]);
    const rc = fw_key_vault_sha256_xor_challenge(slot, &local_chal, &local_digest);
    if (rc == abi.k_ra8_ok) {
        @memcpy(digest_ptr[0..k_ra8_key_vault_digest_bytes], &local_digest);
    }
    return rc;
}

comptime {
    cmse.exportVeneer("ra8_nsc_key_vault_challenge", &challenge, .u16_err);
}
