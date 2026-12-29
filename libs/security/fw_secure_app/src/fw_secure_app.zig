//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig module facade for `fw_secure_app`: key vault, OTA bank-swap commit
//! gate, TRNG, AES/CMAC, and key-import modules.

pub const aes = @import("internal/aes.zig");
pub const cmac = @import("internal/cmac.zig");
pub const key_handle = @import("internal/key_handle.zig");
pub const key_import = @import("internal/key_import.zig");
pub const ota = @import("internal/ota.zig");
pub const trng = @import("internal/trng.zig");
pub const vault = @import("internal/vault.zig");
pub const vocab = @import("internal/vocab.zig");

const Err = vocab.Err;

fn messageSlice(msg: ?[*]const u8, msg_len: u32) ?[]const u8 {
    if (msg) |ptr| return ptr[0..msg_len];
    return if (msg_len == 0) &.{} else null;
}

/// Direct Zig compatibility wrappers (zero `extern fn` / C-ABI indirection).
pub const abi = struct {
    pub fn fw_key_vault_init() u16 {
        return vault.init().code();
    }

    pub fn fw_key_vault_store(slot: u16, key: ?[*]const u8) u16 {
        const src = key orelse return Err.null_ptr.code();
        return vault.store(slot, src[0..vault.Limits.key_bytes]).code();
    }

    pub fn fw_key_vault_sha256_xor_challenge(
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

    pub fn fw_key_vault_set_mac_key(key: ?[*]const u8, key_len: u16) u16 {
        const src = key orelse return Err.null_ptr.code();
        if (key_len != vault.Limits.mac_key_128 and key_len != vault.Limits.mac_key_256) {
            return if (vault.enabled) Err.invalid_arg.code() else Err.not_supported.code();
        }
        return vault.setMacKey(src[0..key_len]).code();
    }

    pub fn fw_key_vault_load_mac_key(out: ?[*]u8, out_cap: u16, out_len: ?*u16) u16 {
        const dst = out orelse return Err.null_ptr.code();
        const len = out_len orelse return Err.null_ptr.code();
        return vault.loadMacKey(dst[0..out_cap], len).code();
    }

    pub fn trngReset() u16 {
        return trng.reset().code();
    }

    pub fn trngRead(out: ?[*]u8, len: u32) u16 {
        const dst = out orelse return Err.null_ptr.code();
        if (len == 0 or len > trng.Limits.max_bytes) {
            return if (trng.enabled) Err.invalid_arg.code() else Err.not_supported.code();
        }
        return trng.read(dst[0..len]).code();
    }

    pub fn fw_ota_commit_reset() u16 {
        return ota.reset().code();
    }

    pub fn fw_ota_commit_swap_bank(target: u8) u16 {
        return ota.swapBank(target).code();
    }

    pub fn fw_ota_commit_pending(out_target: ?*u8) u16 {
        const dst = out_target orelse return Err.null_ptr.code();
        var bank: ota.Bank = undefined;
        const err = ota.pendingTarget(&bank);
        if (err != .ok) return err.code();
        dst.* = @backingInt(bank);
        return Err.ok.code();
    }

    pub fn fw_ota_commit_set_bank_config(raw_value: u32) u16 {
        return ota.setBankConfig(raw_value).code();
    }

    pub fn fw_ota_commit_get_bank_config(out_value: ?*u32) u16 {
        const dst = out_value orelse return Err.null_ptr.code();
        dst.* = ota.bankConfig();
        return Err.ok.code();
    }

    pub fn cmacCompute(
        key: ?[*]const u8,
        key_len: u16,
        msg: ?[*]const u8,
        msg_len: u32,
        out_mac: ?[*]u8,
    ) u16 {
        const key_ptr = key orelse return Err.null_ptr.code();
        const dst = out_mac orelse return Err.null_ptr.code();
        const message = messageSlice(msg, msg_len) orelse return Err.null_ptr.code();
        if (key_len != cmac.Limits.key_128 and key_len != cmac.Limits.key_256) {
            return Err.invalid_arg.code();
        }
        return cmac.compute(key_ptr[0..key_len], message, dst[0..cmac.Limits.tag_bytes]).code();
    }

    pub fn cmacVerify(
        key: ?[*]const u8,
        key_len: u16,
        msg: ?[*]const u8,
        msg_len: u32,
        mac: ?[*]const u8,
        mac_len: u16,
    ) u16 {
        const key_ptr = key orelse return Err.null_ptr.code();
        const tag_ptr = mac orelse return Err.null_ptr.code();
        const message = messageSlice(msg, msg_len) orelse return Err.null_ptr.code();
        if (key_len != cmac.Limits.key_128 and key_len != cmac.Limits.key_256) {
            return Err.invalid_arg.code();
        }
        if (mac_len != cmac.Limits.tag_bytes) return Err.invalid_arg.code();
        return cmac.verify(key_ptr[0..key_len], message, tag_ptr[0..cmac.Limits.tag_bytes]).code();
    }

    pub fn keyImportReset() u16 {
        return key_import.reset().code();
    }

    pub fn keyImportSeal(blob: ?[*]const u8, blob_len: u32, out_handle: ?*u32) u16 {
        const dst = out_handle orelse return Err.null_ptr.code();
        const src = blob orelse return Err.null_ptr.code();
        if (blob_len != key_import.Blob.bytes) return Err.invalid_size.code();
        return key_import.seal(src[0..key_import.Blob.bytes], dst).code();
    }

    pub fn keyImportResolve(handle: u32, out_slot: ?*u16) u16 {
        const dst = out_slot orelse return Err.null_ptr.code();
        return key_import.resolve(handle, dst).code();
    }

    pub fn keyImportBuildBlob(material: ?[*]const u8, out_blob: ?[*]u8) u16 {
        const src = material orelse return Err.null_ptr.code();
        const dst = out_blob orelse return Err.null_ptr.code();
        return key_import.buildBlob(src[0..vault.Limits.key_bytes], dst[0..key_import.Blob.bytes]).code();
    }
};

test {
    _ = aes;
    _ = cmac;
    _ = key_handle;
    _ = vocab;
    if (vault.enabled) {
        _ = key_import;
        _ = ota;
        _ = trng;
        _ = vault;
    }
}

test "set_mac_key with a bad length reports the vault's state first" {
    const std = @import("std");
    const key: [vault.Limits.mac_key_256]u8 = @splat(0x5A);
    // The 192-bit length `secure_app_vault_kat` sends: neither AES-128 nor AES-256.
    const bad_len: u16 = 24;
    const expected: vault.vocab.Err = if (vault.enabled) .invalid_arg else .not_supported;
    try std.testing.expectEqual(expected.code(), abi.fw_key_vault_set_mac_key(&key, bad_len));
}

test "set_mac_key with a good length reaches the vault" {
    const std = @import("std");
    const key: [vault.Limits.mac_key_256]u8 = @splat(0x5A);
    const expected: vault.vocab.Err = if (vault.enabled) .ok else .not_supported;
    try std.testing.expectEqual(
        expected.code(),
        abi.fw_key_vault_set_mac_key(&key, vault.Limits.mac_key_128),
    );
}
