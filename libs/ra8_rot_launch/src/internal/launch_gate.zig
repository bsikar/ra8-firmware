//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The default-deny rule the launch gate rests on, in one place so it cannot
//! drift between the gates that use it.

/// `ra8_err_t` success. The type is a C23 `enum : uint16_t`, so this is the
/// ABI value.
pub const ok: u16 = 0;

/// Whether a gate's verdict permits the launch to continue.
///
/// Only an exact success passes. Anything else denies, including a code this
/// build has never heard of: a verdict that cannot be recognised is a
/// verdict that cannot be trusted.
pub fn passed(verdict: u16) bool {
    return verdict == ok;
}

/// How the launch gate applies the anti-rollback floor during launch.
const FloorPolicy = enum {
    verify_and_commit,
    verify_no_commit,
};

/// Trial launches verify the existing anti-rollback floor without advancing
/// it, preserving revertability until the trial image confirms.
pub fn floorPolicyForLaunch(is_trial: bool) FloorPolicy {
    return if (is_trial) .verify_no_commit else .verify_and_commit;
}

/// Fixed DFU slot and trailer geometry shared with `ra8_dfu.h` and `ra8_dfu_decrypt.h`.
pub const Layout = struct {
    pub const slot_img_max: u32 = 0x0006_EFE0;
    pub const envelope_bytes: u32 = 148;
    pub const rot_trailer_bytes: u32 = 116;
    pub const run_base: usize = 0x2202_0000;
};

/// Image trailer classification returned by `ra8_dfu_enc_classify_image`.
pub const ImageKind = struct {
    pub const unknown: u8 = 0;
    pub const plaintext: u8 = 1;
    pub const encrypted: u8 = 2;
};

/// Whether an encrypted signed image (`[ciphertext][R8EN][ROT1]`) fits inside
/// one 444 KiB DFU staging slot without overlapping the 32-byte slot header.
pub fn encryptedSlotFits(img_len: u32) bool {
    const overhead: u32 = Layout.envelope_bytes + Layout.rot_trailer_bytes;
    return img_len > 0 and img_len <= (Layout.slot_img_max - overhead);
}

// --- tests ---

const std = @import("std");
const gate = @This();

test "only an exact success passes" {
    try std.testing.expect(gate.passed(gate.ok));
}

test "every known failure denies" {
    const crc_mismatch: u16 = 0x405;
    const validation_failed: u16 = 0x501;
    const checksum_mismatch: u16 = 0x502;
    const null_ptr: u16 = 0x504;
    for ([_]u16{ crc_mismatch, validation_failed, checksum_mismatch, null_ptr }) |verdict| {
        try std.testing.expect(!gate.passed(verdict));
    }
}

test "an unrecognised verdict denies" {
    try std.testing.expect(!gate.passed(1));
    try std.testing.expect(!gate.passed(0xFFFF));
}

test "trial launch verifies anti-rollback without committing, confirmed launch commits" {
    try std.testing.expectEqual(gate.FloorPolicy.verify_no_commit, gate.floorPolicyForLaunch(true));
    try std.testing.expectEqual(gate.FloorPolicy.verify_and_commit, gate.floorPolicyForLaunch(false));
}

test "encrypted slot length guard reserves R8EN and ROT1 trailer overhead" {
    const max_enc = gate.Layout.slot_img_max - gate.Layout.envelope_bytes - gate.Layout.rot_trailer_bytes;
    try std.testing.expect(!gate.encryptedSlotFits(0));
    try std.testing.expect(gate.encryptedSlotFits(32));
    try std.testing.expect(gate.encryptedSlotFits(max_enc));
    try std.testing.expect(!gate.encryptedSlotFits(max_enc + 1));
    try std.testing.expect(!gate.encryptedSlotFits(gate.Layout.slot_img_max));
}
