//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_secure_app` (zero `export fn` emissions).

pub const abi = struct {
    pub extern fn ra8_key_vault_sha256_xor_challenge(slot_id: u8, challenge: ?[*]const u8, challenge_len: u32, out_resp: ?[*]u8) callconv(.c) u16;
    pub extern fn ra8_ota_commit_swap_bank(target_bank: u8) callconv(.c) u16;
    pub extern fn ra8_ota_commit_set_bank_config(raw_value: u32) callconv(.c) u16;
};
