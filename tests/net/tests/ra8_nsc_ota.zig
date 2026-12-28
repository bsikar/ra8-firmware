//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests + MC/DC vectors for libs/security/ra8_nsc/src/ra8_nsc_ota.zig.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_secure_app = @import("fw_secure_app");
const ra8_nsc = @import("ra8_nsc");
const fw_err = fw_core.err;

// MC/DC:
// Decision:
//   `if ((target_bank != (uint8_t)k_ra8_ota_bank_a) &&
//         (target_bank != (uint8_t)k_ra8_ota_bank_b))`
// (2 conditions in `ra8_nsc_ota_commit()`)
// Vectors (Chilenski masking-MC/DC, N+1 = 3 for N=2):
// - V1: target=k_ra8_ota_bank_a (0) -> C1=F shorts. Decision F (forward).
// - V2: target=k_ra8_ota_bank_b (1) -> C1=T, C2=F. Decision F (forward).
// - V3: target=99 (invalid)         -> C1=T, C2=T. Decision T -> invalid_arg.
test "ra8_nsc_ota_commit MC/DC: target_bank != A && target_bank != B" {
    _ = fw_secure_app.abi.fw_ota_commit_reset();
    // V1: target_bank == A -> C1=F. Decision F, forwards to swap_bank, ok.
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_ota_commit(@intCast(@as(u8, @backingInt(fw_secure_app.ota.Bank.a)))));

    _ = fw_secure_app.abi.fw_ota_commit_reset();
    // V2: target_bank == B -> C1=T, C2=F. Decision F, forwards, ok.
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_ota_commit(@intCast(@as(u8, @backingInt(fw_secure_app.ota.Bank.b)))));

    _ = fw_secure_app.abi.fw_ota_commit_reset();
    // V3: target_bank == 99 -> C1=T, C2=T. Decision T, invalid_arg.
    try std.testing.expectEqual(fw_err.invalid_arg, ra8_nsc.ra8_nsc_ota_commit(99));
}

test "ra8_nsc_flash_bank_config forwards (no compound decisions)" {
    try std.testing.expectEqual(fw_err.ok, ra8_nsc.ra8_nsc_flash_bank_config(0x0));
}
