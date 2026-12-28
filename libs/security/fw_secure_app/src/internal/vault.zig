//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Secure-only symmetric key store: eight 256-bit slots plus the separate
//! key-authentication key (KAK) that `key_import.zig` uses to key its CMAC.
//!
//! Two behaviours are load-bearing and
//! are preserved exactly:
//!
//! * The raw key never leaves the secure world. The only operation the NS side
//! can reach (through the `ra8_nsc_key_vault_challenge` veneer) is
//! `sha256XorChallenge`, which returns SHA-256(key XOR challenge).
//! * The fail-closed split from the crypto gate. The vault body only exists in an
//! off-target or explicitly-insecure image; a production image serves
//! `not_supported` from every entry point rather than operate a vault whose
//! hardened storage backend is not wired yet. That switch is a comptime
//! constant inside this one module, not a second file.
//!
//! Calls
//! `std.crypto.hash.sha2.Sha256` instead: the two agree byte-for-byte (the
//! known-answer vectors were
//! independently confirmed), and dropping ~200 lines of open-coded schedule and
//! compression removes a hand-rolled crypto primitive from the tree.

const std = @import("std");
const build_config = @import("build_config");

pub const vocab = @import("vocab.zig");

const Err = vocab.Err;

/// Whether this image carries the vault body at all.
///
pub const enabled = build_config.off_target or build_config.insecure_stub_crypto;

/// Sizing constants for the vault.
pub const Limits = struct {
    /// Number of stored keys.
    pub const slots: u16 = 8;
    /// 256-bit symmetric key.
    pub const key_bytes: u16 = 32;
    /// Challenge length.
    pub const chal_bytes: u16 = 32;
    /// SHA-256 output size.
    pub const digest_bytes: u16 = 32;
    /// Capacity of the KAK store.
    pub const mac_key_bytes: u16 = 32;
    /// AES-128 KAK length.
    pub const mac_key_128: u16 = 16;
    /// AES-256 KAK length.
    pub const mac_key_256: u16 = 32;
};

const Key = [Limits.key_bytes]u8;

pub const State = struct {
    slots: [Limits.slots]Key = @splat(@splat(0)),
    /// The KAK lives in its own store, deliberately not in `slots`: nothing an NS
    /// caller can reach through the import path may overwrite or read it.
    mac_key: [Limits.mac_key_bytes]u8 = @splat(0),
    mac_key_len: u16 = 0,
};

pub var local_state: State = .{};
const use_archive_state = @hasDecl(build_config, "use_archive_state") and build_config.use_archive_state;
extern fn fw_secure_app_vault_state() callconv(.c) *State;

fn bridgeVaultState() callconv(.c) *State {
    return &local_state;
}

comptime {
    if (!@import("builtin").is_test and use_archive_state) {
        @export(&bridgeVaultState, .{ .name = "fw_secure_app_vault_state", .linkage = .weak });
    }
}

fn state() *State {
    if (comptime use_archive_state) return fw_secure_app_vault_state();
    return &local_state;
}

/// Zero every slot and drop the provisioned KAK.
pub fn init() Err {
    if (!enabled) return .not_supported;
    for (&state().slots) |*s| std.crypto.secureZero(u8, s);
    std.crypto.secureZero(u8, &state().mac_key);
    state().mac_key_len = 0;
    return .ok;
}

/// Programme a 256-bit symmetric key into `slot`.
pub fn store(slot: u16, key: *const Key) Err {
    if (!enabled) return .not_supported;
    if (slot >= Limits.slots) return .invalid_arg;
    state().slots[slot] = key.*;
    return .ok;
}

/// Compute SHA-256(key XOR challenge) for `slot`.
///
/// This is the only vault operation reachable from the Non-Secure world. The
/// digest depends on both the key and the challenge and reveals neither.
pub fn sha256XorChallenge(
    slot: u16,
    challenge: *const [Limits.chal_bytes]u8,
    out: *[Limits.digest_bytes]u8,
) Err {
    if (!enabled) return .not_supported;
    if (slot >= Limits.slots) return .invalid_arg;

    var scratch: Key = undefined;
    defer std.crypto.secureZero(u8, &scratch);
    for (&scratch, state().slots[slot], challenge) |*dst, key_byte, chal_byte| {
        dst.* = key_byte ^ chal_byte;
    }
    var hasher = std.crypto.hash.sha2.Sha256.init(.{});
    defer std.crypto.secureZero(u8, std.mem.asBytes(&hasher));
    hasher.update(&scratch);
    hasher.final(out);
    return .ok;
}

/// Provision the key-authentication key used to MAC key imports.
pub fn setMacKey(key: []const u8) Err {
    if (!enabled) return .not_supported;
    if (key.len != Limits.mac_key_128 and key.len != Limits.mac_key_256) return .invalid_arg;
    const len: u16 = @intCast(key.len);
    std.crypto.secureZero(u8, &state().mac_key);
    @memcpy(state().mac_key[0..key.len], key);
    state().mac_key_len = len;
    return .ok;
}

/// Copy the provisioned KAK into a secure caller's buffer.
///
/// Returns the number of bytes copied through `out_len`. The caller wipes its
/// copy after use; no veneer exposes this to NS.
pub fn loadMacKey(out: []u8, out_len: *u16) Err {
    if (!enabled) return .not_supported;
    if (state().mac_key_len == 0) return .not_found;
    if (out.len < state().mac_key_len) return .invalid_size;
    @memcpy(out[0..state().mac_key_len], state().mac_key[0..state().mac_key_len]);
    out_len.* = state().mac_key_len;
    return .ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const vault = @import("vault.zig");

    const zero_challenge: [32]u8 = @splat(0);

    fn hex(comptime s: *const [64:0]u8) [32]u8 {
        var out: [32]u8 = undefined;
        _ = std.fmt.hexToBytes(&out, s) catch unreachable;
        return out;
    }

    fn digestOf(key: [32]u8) ![32]u8 {
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.ok, vault.store(0, &key));
        var out: [32]u8 = undefined;
        try std.testing.expectEqual(Err.ok, vault.sha256XorChallenge(0, &zero_challenge, &out));
        return out;
    }

    test "known-answer vectors for vault challenge" {
        var ascending: [32]u8 = undefined;
        for (&ascending, 0..) |*b, i| b.* = @intCast(i);
        var strided: [32]u8 = undefined;
        for (&strided, 0..) |*b, i| b.* = @truncate((i * 7) + 3);

        try std.testing.expectEqual(
            hex("66687aadf862bd776c8fc18b8e9f8e20089714856ee233b3902a591d0d5f2925"),
            try digestOf(@splat(0)),
        );
        try std.testing.expectEqual(
            hex("af9613760f72635fbdb44a5a0a63c39f12af30f950a6ee5c971be188e89c4051"),
            try digestOf(@splat(0xFF)),
        );
        try std.testing.expectEqual(
            hex("630dcd2966c4336691125448bbb25b4ff412a49c732db2c8abc1b8581bd710dd"),
            try digestOf(ascending),
        );
        try std.testing.expectEqual(
            hex("ab5f8b5cb9435354c7b58603592d5faf081e17ceb05f7a7c67f4b666f12ca457"),
            try digestOf(strided),
        );
    }

    test "the challenge is mixed in, not ignored" {
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.ok, vault.store(0, &@as([32]u8, @splat(0xA5))));

        var with_zero: [32]u8 = undefined;
        var with_ones: [32]u8 = undefined;
        try std.testing.expectEqual(
            Err.ok,
            vault.sha256XorChallenge(0, &zero_challenge, &with_zero),
        );
        try std.testing.expectEqual(
            Err.ok,
            vault.sha256XorChallenge(0, &@as([32]u8, @splat(0xFF)), &with_ones),
        );
        try std.testing.expect(!std.mem.eql(u8, &with_zero, &with_ones));
    }

    test "a zeroed slot XORed with a challenge hashes the challenge itself" {
        try std.testing.expectEqual(Err.ok, vault.init());
        var out: [32]u8 = undefined;
        try std.testing.expectEqual(Err.ok, vault.sha256XorChallenge(3, &@as([32]u8, @splat(0)), &out));
        try std.testing.expectEqual(
            hex("66687aadf862bd776c8fc18b8e9f8e20089714856ee233b3902a591d0d5f2925"),
            out,
        );
    }

    test "slot index is bounds-checked on both entry points" {
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.invalid_arg, vault.store(vault.Limits.slots, &@as([32]u8, @splat(1))));
        var out: [32]u8 = undefined;
        try std.testing.expectEqual(
            Err.invalid_arg,
            vault.sha256XorChallenge(vault.Limits.slots, &zero_challenge, &out),
        );
        // The last valid slot is still reachable.
        try std.testing.expectEqual(Err.ok, vault.store(vault.Limits.slots - 1, &@as([32]u8, @splat(1))));
    }

    test "slots do not alias each other" {
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.ok, vault.store(0, &@as([32]u8, @splat(0x11))));
        try std.testing.expectEqual(Err.ok, vault.store(7, &@as([32]u8, @splat(0x22))));

        var first: [32]u8 = undefined;
        var last: [32]u8 = undefined;
        try std.testing.expectEqual(Err.ok, vault.sha256XorChallenge(0, &zero_challenge, &first));
        try std.testing.expectEqual(Err.ok, vault.sha256XorChallenge(7, &zero_challenge, &last));
        try std.testing.expect(!std.mem.eql(u8, &first, &last));
    }

    test "KAK round-trips at both accepted lengths" {
        try std.testing.expectEqual(Err.ok, vault.init());

        const key128: [16]u8 = @splat(0xC3);
        try std.testing.expectEqual(Err.ok, vault.setMacKey(&key128));
        var out: [32]u8 = undefined;
        var out_len: u16 = 0;
        try std.testing.expectEqual(Err.ok, vault.loadMacKey(&out, &out_len));
        try std.testing.expectEqual(@as(u16, 16), out_len);
        try std.testing.expectEqualSlices(u8, &key128, out[0..out_len]);

        const key256: [32]u8 = @splat(0x5A);
        try std.testing.expectEqual(Err.ok, vault.setMacKey(&key256));
        try std.testing.expectEqual(Err.ok, vault.loadMacKey(&out, &out_len));
        try std.testing.expectEqual(@as(u16, 32), out_len);
        try std.testing.expectEqualSlices(u8, &key256, out[0..out_len]);
    }

    test "KAK rejects a length that is neither AES-128 nor AES-256" {
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.invalid_arg, vault.setMacKey(&@as([24]u8, @splat(0))));
        try std.testing.expectEqual(Err.invalid_arg, vault.setMacKey(&@as([15]u8, @splat(0))));
        try std.testing.expectEqual(Err.invalid_arg, vault.setMacKey(&.{}));
    }

    test "loading the KAK before provisioning reports not_found" {
        try std.testing.expectEqual(Err.ok, vault.init());
        var out: [32]u8 = undefined;
        var out_len: u16 = 0;
        try std.testing.expectEqual(Err.not_found, vault.loadMacKey(&out, &out_len));
    }

    test "a too-small destination reports invalid_size and copies nothing" {
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.ok, vault.setMacKey(&@as([32]u8, @splat(0x7E))));

        var small: [16]u8 = @splat(0);
        var out_len: u16 = 0;
        try std.testing.expectEqual(Err.invalid_size, vault.loadMacKey(&small, &out_len));
        try std.testing.expectEqualSlices(u8, &@as([16]u8, @splat(0)), &small);
        try std.testing.expectEqual(@as(u16, 0), out_len);
    }

    test "a shorter KAK leaves no tail of the longer one behind" {
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.ok, vault.setMacKey(&@as([32]u8, @splat(0xFF))));
        try std.testing.expectEqual(Err.ok, vault.setMacKey(&@as([16]u8, @splat(0x01))));

        var out: [32]u8 = @splat(0);
        var out_len: u16 = 0;
        try std.testing.expectEqual(Err.ok, vault.loadMacKey(&out, &out_len));
        try std.testing.expectEqual(@as(u16, 16), out_len);
        try std.testing.expectEqualSlices(u8, &@as([16]u8, @splat(0x01)), out[0..16]);
    }

    test "init drops both the slots and the KAK" {
        try std.testing.expectEqual(Err.ok, vault.init());
        try std.testing.expectEqual(Err.ok, vault.store(2, &@as([32]u8, @splat(0x9B))));
        try std.testing.expectEqual(Err.ok, vault.setMacKey(&@as([16]u8, @splat(0x9B))));

        try std.testing.expectEqual(Err.ok, vault.init());

        var out: [32]u8 = undefined;
        var out_len: u16 = 0;
        try std.testing.expectEqual(Err.not_found, vault.loadMacKey(&out, &out_len));

        var digest: [32]u8 = undefined;
        try std.testing.expectEqual(Err.ok, vault.sha256XorChallenge(2, &zero_challenge, &digest));
        try std.testing.expectEqual(
            hex("66687aadf862bd776c8fc18b8e9f8e20089714856ee233b3902a591d0d5f2925"),
            digest,
        );
    }
};
