//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Secure-side OTA bank commit and bank-config shadow.
//!
//! Both writes here are option-region
//! programs (an OFS3 / BTFLG option byte behind the PRCR unlock): brick-risky,
//! bench-gated, and not wired. So on silicon they are FAIL-CLOSED (T5-10): the
//! argument and idempotency checks run, then the call returns `not_supported`
//! rather than a fake `ok` for a commit that never touched flash. Only an
//! off-target build keeps an in-memory shadow, so the masking and single-shot
//! policy stay unit-testable.
//!
//! Note the guard here is `RA8_OFF_TARGET` alone, not the vault's wider
//! insecure-stub condition: an insecure dev image still must not arm a real
//! boot-bank swap.

const build_config = @import("build_config");

const vocab = @import("vocab.zig");

const Err = vocab.Err;
/// Whether this image keeps the host shadow instead of failing closed.
const shadowed = build_config.off_target;
/// Bank selector.
pub const Bank = enum(u8) {
    a = 0,
    b = 1,

    /// Decode a raw bank selector value.
    pub fn fromRaw(raw: u8) ?Bank {
        return switch (raw) {
            0 => .a,
            1 => .b,
            else => null,
        };
    }
};

/// Allowed-bit masks for the bank-config register.
pub const Mask = struct {
    /// Only the 2-bit BANK_SEL field; everything else (debug-disable,
    /// integrity-check mode, lifetime fuses) is filtered out before the write.
    pub const allowed: u32 = 0x0000_0003;
};

pub const State = struct {
    pending: bool = false,
    pending_target: Bank = .a,
    bank_config: u32 = 0,
};

pub var local_state: State = .{};
const use_archive_state = @hasDecl(build_config, "use_archive_state") and build_config.use_archive_state;
extern fn fw_secure_app_ota_state() callconv(.c) *State;

fn bridgeOtaState() callconv(.c) *State {
    return &local_state;
}

comptime {
    if (!@import("builtin").is_test and use_archive_state) {
        @export(&bridgeOtaState, .{ .name = "fw_secure_app_ota_state", .linkage = .weak });
    }
}

fn state() *State {
    if (comptime use_archive_state) return fw_secure_app_ota_state();
    return &local_state;
}

/// Drop any pending commit and zero the bank-config shadow.
pub fn reset() Err {
    const st = state();
    st.pending = false;
    st.pending_target = .a;
    st.bank_config = 0;
    return .ok;
}

/// Arm the boot ROM to start from `target` on next reset.
///
/// Fail-closed on silicon: nothing is armed and nothing is written.
pub fn swapBank(raw_target: u8) Err {
    const target = Bank.fromRaw(raw_target) orelse return .invalid_arg;
    const st = state();
    if (st.pending) return .invalid_state;
    if (!shadowed) {
        // Hardware OFS3/BTFLG boot-bank option-byte write is bench-gated
        // (brick-risky); fail closed until validated on silicon.
        return .not_supported;
    }
    st.pending_target = target;
    st.pending = true;
    return .ok;
}

/// Read back the pending swap target.
pub fn pendingTarget(out_target: *Bank) Err {
    const st = state();
    if (!st.pending) return .no_data;
    out_target.* = st.pending_target;
    return .ok;
}

/// Write the bank-config register, masked to the allowed bits.
///
/// Fail-closed on silicon: the masked value is computed but never persisted.
pub fn setBankConfig(raw_value: u32) Err {
    const masked = raw_value & Mask.allowed;
    if (!shadowed) {
        // Hardware bank-config option-region write is bench-gated
        // (brick-risky); fail closed until validated on silicon.
        return .not_supported;
    }
    state().bank_config = masked;
    return .ok;
}

/// Read back the bank-config shadow.
pub fn bankConfig() u32 {
    return state().bank_config;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    const std = @import("std");
    const ota = @import("ota.zig");

    test "reset clears a pending swap and the config shadow" {
        try std.testing.expectEqual(Err.ok, ota.reset());
        try std.testing.expectEqual(Err.ok, ota.swapBank(@backingInt(ota.Bank.b)));
        try std.testing.expectEqual(Err.ok, ota.setBankConfig(0x3));

        try std.testing.expectEqual(Err.ok, ota.reset());

        var target: ota.Bank = undefined;
        try std.testing.expectEqual(Err.no_data, ota.pendingTarget(&target));
        try std.testing.expectEqual(@as(u32, 0), ota.bankConfig());
    }

    test "an armed swap reads back as the bank that was requested" {
        try std.testing.expectEqual(Err.ok, ota.reset());
        try std.testing.expectEqual(Err.ok, ota.swapBank(@backingInt(ota.Bank.b)));

        var target: ota.Bank = undefined;
        try std.testing.expectEqual(Err.ok, ota.pendingTarget(&target));
        try std.testing.expectEqual(ota.Bank.b, target);
    }

    test "arming is single-shot" {
        try std.testing.expectEqual(Err.ok, ota.reset());
        try std.testing.expectEqual(Err.ok, ota.swapBank(@backingInt(ota.Bank.a)));
        try std.testing.expectEqual(Err.invalid_state, ota.swapBank(@backingInt(ota.Bank.b)));

        // The second request must not have overwritten the first.
        var target: ota.Bank = undefined;
        try std.testing.expectEqual(Err.ok, ota.pendingTarget(&target));
        try std.testing.expectEqual(ota.Bank.a, target);
    }

    test "a bank value outside the enum is refused before the state check" {
        try std.testing.expectEqual(Err.ok, ota.reset());
        try std.testing.expectEqual(Err.invalid_arg, ota.swapBank(2));
        try std.testing.expectEqual(Err.invalid_arg, ota.swapBank(0xFF));

        var target: ota.Bank = undefined;
        try std.testing.expectEqual(Err.no_data, ota.pendingTarget(&target));
    }

    test "nothing is pending before a swap is armed" {
        try std.testing.expectEqual(Err.ok, ota.reset());
        var target: ota.Bank = undefined;
        try std.testing.expectEqual(Err.no_data, ota.pendingTarget(&target));
    }

    test "bank config keeps only the two allowed bits" {
        try std.testing.expectEqual(Err.ok, ota.reset());
        try std.testing.expectEqual(Err.ok, ota.setBankConfig(0xFFFF_FFFF));
        try std.testing.expectEqual(ota.Mask.allowed, ota.bankConfig());

        try std.testing.expectEqual(Err.ok, ota.setBankConfig(0xDEAD_BEEF));
        try std.testing.expectEqual(0xDEAD_BEEF & ota.Mask.allowed, ota.bankConfig());

        try std.testing.expectEqual(Err.ok, ota.setBankConfig(0xFFFF_FFFC));
        try std.testing.expectEqual(@as(u32, 0), ota.bankConfig());
    }

    test "the allowed mask is the two-bit BANK_SEL field" {
        try std.testing.expectEqual(@as(u32, 0x3), ota.Mask.allowed);
    }

    test "bank raw values map only to the two declared banks" {
        try std.testing.expectEqual(@as(?ota.Bank, ota.Bank.a), ota.Bank.fromRaw(0));
        try std.testing.expectEqual(@as(?ota.Bank, ota.Bank.b), ota.Bank.fromRaw(1));
        try std.testing.expectEqual(@as(?ota.Bank, null), ota.Bank.fromRaw(2));
    }

    test "invalid bank is rejected even when a swap is already pending" {
        try std.testing.expectEqual(Err.ok, ota.reset());
        try std.testing.expectEqual(Err.ok, ota.swapBank(@backingInt(ota.Bank.b)));
        try std.testing.expectEqual(Err.invalid_arg, ota.swapBank(99));

        var target: ota.Bank = undefined;
        try std.testing.expectEqual(Err.ok, ota.pendingTarget(&target));
        try std.testing.expectEqual(ota.Bank.b, target);
    }
};
