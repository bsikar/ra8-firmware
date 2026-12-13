//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NSC veneer: secure key vault challenge-response.

const abi = @import("internal/abi.zig");
const cmse = @import("internal/cmse.zig");

const s_tag: [*:0]const u8 = "NSCKV";
const k_ra8_key_vault_chal_bytes: u32 = 32;
const k_ra8_key_vault_digest_bytes: u32 = 32;

extern fn ra8_key_vault_sha256_xor_challenge(
    slot: u16,
    challenge: ?[*]const u8,
    out: ?[*]u8,
) callconv(.c) abi.Err;

fn challenge(slot: u16, ns_chal: ?[*]const u8, ns_digest: ?[*]u8) callconv(.c) abi.Err {
    if (abi.checkNullPtr(ns_chal, s_tag, "challenge: ns_chal")) |err| return err;
    if (abi.checkNullPtr(ns_digest, s_tag, "challenge: ns_digest")) |err| return err;
    if (!cmse.nsRangeR(ns_chal, k_ra8_key_vault_chal_bytes)) return abi.k_ra8_err_invalid_arg;
    if (!cmse.nsRangeRW(ns_digest, k_ra8_key_vault_digest_bytes)) return abi.k_ra8_err_invalid_arg;
    return ra8_key_vault_sha256_xor_challenge(slot, ns_chal, ns_digest);
}

comptime {
    cmse.exportVeneer("ra8_nsc_key_vault_challenge", &challenge, .u16_err);
}
