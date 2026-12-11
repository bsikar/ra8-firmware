//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The default-deny rule in front of the copy-to-run hand-off.

const std = @import("std");
const gate = @import("launch_gate");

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
