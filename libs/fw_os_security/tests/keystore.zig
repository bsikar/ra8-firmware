//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for `fw_os_security.keystore`: TrustZone domain isolation,
//! purpose enforcement, opaque generational handles, `secureZero` wiping,
//! and monotonic CRC-32 anti-rollback epoch slots.

const std = @import("std");
const sec = @import("fw_os_security");
const ks = sec.keystore;

test "TrustZone domain isolation, purpose enforcement, and non-exportable NSC signing" {
    var store = ks.KeyStore.init();

    // Non-secure caller cannot allocate secure_only or nsc_callable slots
    try std.testing.expectError(
        error.AccessDenied,
        store.importKey(.non_secure, .secure_only, ks.KeyPurpose.aead, false, "0123456789abcdef"),
    );
    try std.testing.expectError(
        error.AccessDenied,
        store.importKey(.non_secure, .nsc_callable, ks.KeyPurpose.sign, false, "0123456789abcdef"),
    );

    // Secure world imports a non-exportable Ed25519 key in NSC-callable domain
    const seed: [32]u8 = @splat(0x42);
    const nsc_handle = try store.importEd25519Seed(.secure, .nsc_callable, seed);

    // Non-secure caller CAN sign & verify via opaque handle without seeing raw bytes
    const msg = "RA8-NSC-TEST-MESSAGE";
    const sig = try store.signEd25519(.non_secure, nsc_handle, msg);
    try std.testing.expect(try store.verifyEd25519(.non_secure, nsc_handle, msg, sig));
    try std.testing.expect(!(try store.verifyEd25519(.non_secure, nsc_handle, "TAMPERED", sig)));

    // Non-secure caller CANNOT export or revoke an NSC-callable slot
    var out: [64]u8 = undefined;
    try std.testing.expectError(error.AccessDenied, store.exportKey(.non_secure, nsc_handle, &out));
    try std.testing.expectError(error.AccessDenied, store.revoke(.non_secure, nsc_handle));
    // Even secure caller cannot export a non-exportable key
    try std.testing.expectError(error.NonExportable, store.exportKey(.secure, nsc_handle, &out));

    // Secure-only slot completely blocks non-secure callers
    const sec_only = try store.importKey(.secure, .secure_only, ks.KeyPurpose.wrap, false, "SECRET_WRAP_KEY!");
    try std.testing.expectError(error.AccessDenied, store.authorize(.non_secure, sec_only, ks.KeyPurpose.wrap));
    try store.authorize(.secure, sec_only, ks.KeyPurpose.wrap);
    try std.testing.expectError(error.PurposeNotAllowed, store.authorize(.secure, sec_only, ks.KeyPurpose.aead));
}

test "revoke scrubs key material with secureZero and invalidates stale handles" {
    var store = ks.KeyStore.init();
    const secret = "TOP_SECRET_KEY_MATERIAL_32BYTES!";
    const h1 = try store.importKey(.secure, .secure_only, ks.KeyPurpose.aead, true, secret);

    var exported: [32]u8 = undefined;
    const got = try store.exportKey(.secure, h1, &exported);
    try std.testing.expectEqualStrings(secret, got);

    // Revoke wipes slot bytes to zero and bumps generation
    try store.revoke(.secure, h1);
    for (store.slots[h1.slot].material) |b| {
        try std.testing.expectEqual(@as(u8, 0), b);
    }
    try std.testing.expectError(error.InvalidHandle, store.describe(.secure, h1));

    // Reallocating the same slot produces a higher generation; old handle still rejected!
    const h2 = try store.importKey(.secure, .secure_only, ks.KeyPurpose.aead, false, "NEW_KEY_16BYTES!");
    try std.testing.expectEqual(h1.slot, h2.slot);
    try std.testing.expect(h2.generation != h1.generation);
    try std.testing.expectError(error.InvalidHandle, store.describe(.secure, h1));
    _ = try store.describe(.secure, h2);

    // zeroizeAll wipes every slot cleanly
    store.zeroizeAll();
    try std.testing.expectEqual(@as(usize, 0), store.activeCount());
    for (store.slots) |slot| {
        for (slot.material) |b| try std.testing.expectEqual(@as(u8, 0), b);
    }
}

test "EpochStore enforces strict monotonicity and CRC-32 anti-rollback persistence" {
    var epochs: ks.EpochStore = .{};
    try epochs.advance(ks.EpochSlot.fwapp_floor, 5);
    try epochs.advance(ks.EpochSlot.ota_cpu0_floor, 12);

    try std.testing.expectEqual(@as(u32, 5), try epochs.get(ks.EpochSlot.fwapp_floor));
    try epochs.checkFloor(ks.EpochSlot.fwapp_floor, 5);
    try epochs.checkFloor(ks.EpochSlot.fwapp_floor, 6);
    try std.testing.expectError(error.RollbackAttempt, epochs.checkFloor(ks.EpochSlot.fwapp_floor, 4));
    try std.testing.expectError(error.RollbackAttempt, epochs.advance(ks.EpochSlot.fwapp_floor, 4));

    // Serialize & restore into fresh EpochStore
    var buf: [ks.EpochStore.serialized_bytes]u8 = undefined;
    const raw = try epochs.serialize(&buf);

    var restored: ks.EpochStore = .{};
    try restored.deserializeMonotonic(raw);
    try std.testing.expectEqual(@as(u32, 5), try restored.get(ks.EpochSlot.fwapp_floor));
    try std.testing.expectEqual(@as(u32, 12), try restored.get(ks.EpochSlot.ota_cpu0_floor));

    // Single bit flip rejected as CorruptData
    var bad: [ks.EpochStore.serialized_bytes]u8 = undefined;
    @memcpy(&bad, raw);
    bad[12] ^= 0x80;
    try std.testing.expectError(error.CorruptData, restored.deserializeMonotonic(&bad));

    // Deserializing an older snapshot into a store with higher epochs fails with RollbackAttempt!
    try restored.advance(ks.EpochSlot.ota_cpu0_floor, 15);
    try std.testing.expectError(error.RollbackAttempt, restored.deserializeMonotonic(raw));
}
