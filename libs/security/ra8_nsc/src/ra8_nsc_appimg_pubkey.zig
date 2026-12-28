//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The secure-flash home and admission policy for the pinned `.fwapp` Ed25519
//! verification key (RA8FW-291, RA8FW-1901).
//!
//! Key gating policy:
//! - Dev/test builds (`allow_test_key = true`, default when `-Dproduction-build`
//!   is false) initialize `.ra8_nsc_appimg_pubkey` to `dev_test_key`
//!   (`libs/os/fw_app/tools/test_key.zig`) unless `-Dappimg-pubkey=<64-hex>` overrides it.
//! - Production builds (`-Dproduction-build`, where `allow_test_key` defaults
//!   to `false`) NEVER embed `dev_test_key`. Without `-Dappimg-pubkey`, the
//!   section initializes to `unprovisioned_key` (all-zero) and `activeKey()`
//!   returns `null` (fail closed) until provisioned with a real non-test key.

const std = @import("std");
const opts = @import("appimg_key_options");

pub const pubkey_bytes = 32;

pub const KeyPolicy = struct {
    production_build: bool = false,
    allow_test_key: bool = true,
    configured_pubkey_hex: ?[]const u8 = null,
};

/// Test-only Ed25519 public key derived from `libs/os/fw_app/tools/test_key.zig`
/// (seed `0x24` repeated 32 times). NEVER trusted in production builds.
pub const dev_test_key = [pubkey_bytes]u8{
    0x58, 0x93, 0x66, 0x04, 0xab, 0xda, 0x11, 0x2b,
    0xc9, 0x49, 0x33, 0x56, 0x9c, 0x82, 0xf8, 0xd0,
    0xcc, 0x0d, 0xdf, 0x92, 0xa3, 0xf8, 0x32, 0x9f,
    0x2f, 0x44, 0x8f, 0x7f, 0x48, 0x4a, 0x59, 0x4c,
};

/// Blank sentinel placed when no key is configured and test keys are disabled.
pub const unprovisioned_key: [pubkey_bytes]u8 = @splat(0);

pub fn parsePubkeyHex(comptime hex: []const u8) [pubkey_bytes]u8 {
    if (hex.len != pubkey_bytes * 2) {
        @compileError("appimg-pubkey must be exactly 64 hex characters (32 bytes)");
    }
    var out: [pubkey_bytes]u8 = undefined;
    _ = std.fmt.hexToBytes(&out, hex) catch {
        @compileError("appimg-pubkey contains invalid hex characters");
    };
    return out;
}

pub fn isBlankKey(key: *const [pubkey_bytes]u8) bool {
    return std.mem.allEqual(u8, key, 0x00) or std.mem.allEqual(u8, key, 0xFF);
}

pub fn isValidForPolicy(key: *const [pubkey_bytes]u8, comptime policy: KeyPolicy) bool {
    if (isBlankKey(key)) return false;
    if (policy.production_build and !policy.allow_test_key) {
        if (std.mem.eql(u8, key, &dev_test_key)) return false;
    }
    return true;
}

pub fn resolveInitialKey(comptime policy: KeyPolicy) [pubkey_bytes]u8 {
    if (policy.configured_pubkey_hex) |hex| {
        const parsed = parsePubkeyHex(hex);
        if (isBlankKey(&parsed)) {
            @compileError("appimg-pubkey must not be all-0x00 or all-0xFF");
        }
        if (policy.production_build and !policy.allow_test_key and std.mem.eql(u8, &parsed, &dev_test_key)) {
            @compileError("production build refuses libs/os/fw_app/tools/test_key.zig public key");
        }
        return parsed;
    }
    if (policy.production_build and !policy.allow_test_key) {
        return unprovisioned_key;
    }
    if (policy.allow_test_key) {
        return dev_test_key;
    }
    return unprovisioned_key;
}

pub const active_policy: KeyPolicy = .{
    .production_build = opts.production_build,
    .allow_test_key = opts.allow_test_key,
    .configured_pubkey_hex = opts.configured_pubkey_hex,
};

// Permanent Secure-flash pinned Ed25519 pubkey ABI / linker-section boundary.
pub export const ra8_nsc_appimg_pubkey linksection(".ra8_nsc_appimg_pubkey") = resolveInitialKey(active_policy);

pub fn pinned() *const [pubkey_bytes]u8 {
    return &ra8_nsc_appimg_pubkey;
}

/// Fail-closed accessor: returns the pinned verification key iff provisioned
/// and permitted by `active_policy`; returns `null` otherwise.
pub fn activeKey() ?*const [pubkey_bytes]u8 {
    const key = pinned();
    if (!isValidForPolicy(key, active_policy)) return null;
    return key;
}

const pubkey = @This();

test "dev policy resolves dev_test_key and activeKey returns flash section" {
    const dev_policy: KeyPolicy = .{ .production_build = false, .allow_test_key = true, .configured_pubkey_hex = null };
    const resolved = comptime resolveInitialKey(dev_policy);
    try std.testing.expectEqualSlices(u8, &pubkey.dev_test_key, &resolved);
    try std.testing.expect(isValidForPolicy(&resolved, dev_policy));
    try std.testing.expectEqual(@intFromPtr(&pubkey.ra8_nsc_appimg_pubkey), @intFromPtr(pubkey.pinned()));
    try std.testing.expectEqual(pubkey.pubkey_bytes, pubkey.pinned().len);
    if (!active_policy.production_build and active_policy.allow_test_key and active_policy.configured_pubkey_hex == null) {
        try std.testing.expectEqual(@intFromPtr(pubkey.pinned()), @intFromPtr(pubkey.activeKey().?));
    }
}

test "production policy without configured key fails closed and rejects dev_test_key" {
    const prod_policy: KeyPolicy = .{ .production_build = true, .allow_test_key = false, .configured_pubkey_hex = null };
    const initial = comptime resolveInitialKey(prod_policy);
    try std.testing.expectEqualSlices(u8, &pubkey.unprovisioned_key, &initial);
    try std.testing.expect(!isValidForPolicy(&initial, prod_policy));
    const erased: [pubkey_bytes]u8 = @splat(0xFF);
    try std.testing.expect(!isValidForPolicy(&erased, prod_policy));
    try std.testing.expect(!isValidForPolicy(&pubkey.dev_test_key, prod_policy));
}

test "production policy accepts configured non-test key and rejects blank/test keys" {
    const prod_key_hex = "0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20";
    const prod_policy: KeyPolicy = .{ .production_build = true, .allow_test_key = false, .configured_pubkey_hex = prod_key_hex };
    const resolved = comptime resolveInitialKey(prod_policy);
    try std.testing.expectEqual(@as(u8, 0x01), resolved[0]);
    try std.testing.expectEqual(@as(u8, 0x20), resolved[31]);
    try std.testing.expect(isValidForPolicy(&resolved, prod_policy));
    try std.testing.expect(!isValidForPolicy(&pubkey.dev_test_key, prod_policy));
    try std.testing.expect(!isValidForPolicy(&pubkey.unprovisioned_key, prod_policy));
}

test "disabling test key without configured key fails closed even off-production" {
    const strict_dev: KeyPolicy = .{ .production_build = false, .allow_test_key = false, .configured_pubkey_hex = null };
    const resolved = comptime resolveInitialKey(strict_dev);
    try std.testing.expectEqualSlices(u8, &pubkey.unprovisioned_key, &resolved);
    try std.testing.expect(!isValidForPolicy(&resolved, strict_dev));
}
