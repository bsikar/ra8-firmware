//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GWCA operation-mode change and AXI init (RA8FW-848, was part of
//! ra8_eth_gwca.c). Exports live in src/eth_gwca_mode_abi.zig. `hw` supplies
//! eval(reg, iter, cond) (the fake-MMIO seam on host builds) and logError.

/// GWMC.OPC and GWMS.OPS, bits [1:0].
pub const opc_mask: u32 = 0x3;
/// GWARIRM request (ARIOG) and response (ARR) bits.
const gwarirm_ariog: u32 = 1 << 0;
pub const gwarirm_arr: u32 = 1 << 1;
/// `k_ra8_eth_gwca_mode_spin`: GWMS.OPS / GWARIRM.ARR poll budget.
pub const mode_spin: u32 = 2_000_000;

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;
pub const hw_timeout: u16 = 0x203;

/// Write GWMC.OPC = mode, then wait for GWMS.OPS to read back the same value.
pub fn setMode(hw: anytype, gwmc: *volatile u32, gwms: *volatile u32, mode: u32) u16 {
    if (mode > opc_mask) return invalid_arg;
    gwmc.* = (gwmc.* & ~opc_mask) | mode;
    var i: u32 = 0;
    while (i < mode_spin) : (i += 1) {
        if (hw.eval(gwms, i, (gwms.* & opc_mask) == mode)) return ok;
    }
    hw.logError("set_operation_mode: GWMS.OPS never converged");
    return hw_timeout;
}

/// Request AXI RAM init (ARIOG), then wait for ARR.
pub fn axiInit(hw: anytype, gwarirm: *volatile u32) u16 {
    gwarirm.* = gwarirm_ariog;
    var i: u32 = 0;
    while (i < mode_spin) : (i += 1) {
        if (hw.eval(gwarirm, i, (gwarirm.* & gwarirm_arr) != 0)) return ok;
    }
    hw.logError("axi_init: GWARIRM.ARR never asserted");
    return hw_timeout;
}

// --- tests ---

const std = @import("std");
const m = @This();

/// Flips `target` to `value` on read `at`, so a poll converges late.
const Fake = struct {
    target: *volatile u32,
    value: u32,
    at: u32,
    errors: *u32,
    pub fn eval(self: Fake, reg: *volatile u32, iter: u32, cond: bool) bool {
        _ = reg;
        if (iter == self.at) {
            self.target.* = self.value;
            return true;
        }
        return cond;
    }
    pub fn logError(self: Fake, msg: [*:0]const u8) void {
        _ = msg;
        self.errors.* += 1;
    }
};

const Never = struct {
    errors: *u32,
    pub fn eval(_: Never, _: *volatile u32, _: u32, _: bool) bool {
        return false;
    }
    pub fn logError(self: Never, _: [*:0]const u8) void {
        self.errors.* += 1;
    }
};

test "setMode rejects modes above OPC" {
    var gwmc: u32 = 0;
    var gwms: u32 = 0;
    var errs: u32 = 0;
    try std.testing.expectEqual(m.invalid_arg, m.setMode(Never{ .errors = &errs }, &gwmc, &gwms, 4));
    try std.testing.expectEqual(@as(u32, 0), gwmc);
}

test "setMode keeps the upper GWMC bits and converges" {
    var gwmc: u32 = 0xF0;
    var gwms: u32 = 0;
    var errs: u32 = 0;
    const fake = Fake{ .target = &gwms, .value = 2, .at = 5, .errors = &errs };
    try std.testing.expectEqual(m.ok, m.setMode(fake, &gwmc, &gwms, 2));
    try std.testing.expectEqual(@as(u32, 0xF2), gwmc);
    try std.testing.expectEqual(@as(u32, 0), errs);
}

test "setMode times out and logs when GWMS never matches" {
    var gwmc: u32 = 0;
    var gwms: u32 = 0;
    var errs: u32 = 0;
    try std.testing.expectEqual(m.hw_timeout, m.setMode(Never{ .errors = &errs }, &gwmc, &gwms, 3));
    try std.testing.expectEqual(@as(u32, 1), errs);
}

test "axiInit requests ARIOG and returns once ARR is set" {
    var r: u32 = 0;
    var errs: u32 = 0;
    try std.testing.expectEqual(m.ok, m.axiInit(Fake{ .target = &r, .value = 3, .at = 0, .errors = &errs }, &r));
    var stuck: u32 = 0;
    try std.testing.expectEqual(m.hw_timeout, m.axiInit(Never{ .errors = &errs }, &stuck));
    try std.testing.expectEqual(m.gwarirm_ariog, stuck);
    try std.testing.expectEqual(@as(u32, 1), errs);
}
