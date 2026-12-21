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
    if (abi.checkNullPtr(ns_chal, s_tag, "challenge: ns_chal")) |err| return err;
    if (abi.checkNullPtr(ns_digest, s_tag, "challenge: ns_digest")) |err| return err;
    if (!cmse.nsRangeR(ns_chal, k_ra8_key_vault_chal_bytes)) return abi.k_ra8_err_invalid_arg;
    if (!cmse.nsRangeRW(ns_digest, k_ra8_key_vault_digest_bytes)) return abi.k_ra8_err_invalid_arg;
    var local_chal: [k_ra8_key_vault_chal_bytes]u8 = undefined;
    var local_digest: [k_ra8_key_vault_digest_bytes]u8 = @splat(0);
    defer std.crypto.secureZero(u8, &local_chal);
    defer std.crypto.secureZero(u8, &local_digest);
    @memcpy(&local_chal, ns_chal.?[0..k_ra8_key_vault_chal_bytes]);
    const rc = fw_key_vault_sha256_xor_challenge(slot, &local_chal, &local_digest);
    if (rc == abi.k_ra8_ok) {
        @memcpy(ns_digest.?[0..k_ra8_key_vault_digest_bytes], &local_digest);
    }
    return rc;
}

comptime {
    cmse.exportVeneer("ra8_nsc_key_vault_challenge", &challenge, .u16_err);
}
