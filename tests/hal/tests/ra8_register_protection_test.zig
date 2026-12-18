//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the scoped PRCR unlock helpers in ra8_register_protection.h.

const std = @import("std");
const c = @import("hal_part2_compat");

const k_ra8_prcr_test_key_only: u16 = 0xA500;
const k_ra8_prcr_test_key_mask: u16 = 0xFF00;
const k_ra8_prcr_test_prc0_msk: u16 = 0x0001;
const k_ra8_prcr_test_prc1_msk: u16 = 0x0002;
const k_ra8_prcr_test_prc3_msk: u16 = 0x0008;
const k_ra8_prcr_test_prc4_msk: u16 = 0x0010;
const k_ra8_prcr_test_prc5_msk: u16 = 0x0020;

test "prcr unlock-cgc constant matches FSP key|PRC0" {
    try std.testing.expectEqual(k_ra8_prcr_test_key_only, @as(u16, @intCast(c.k_ra8_prcr_lock_all)));
    try std.testing.expectEqual(
        k_ra8_prcr_test_key_only | k_ra8_prcr_test_prc0_msk,
        @as(u16, @intCast(c.k_ra8_prcr_unlock_cgc)),
    );
}

test "ra8_prot_scope_begin unlocks for body and ra8_prot_scope_end relocks after" {
    c.ra8_fake_mmap_reset();

    try std.testing.expectEqual(@as(u16, 0), c.ra8_sys_prcr().*);

    var observed_during_body: u16 = 0;
    var once: u32 = c.ra8_prot_scope_begin(@intCast(c.k_ra8_prcr_unlock_cgc));
    while (once != 0) : (once = c.ra8_prot_scope_end()) {
        observed_during_body = c.ra8_sys_prcr().*;
    }

    try std.testing.expectEqual(k_ra8_prcr_test_key_only, observed_during_body & k_ra8_prcr_test_key_mask);
    try std.testing.expect((observed_during_body & k_ra8_prcr_test_prc0_msk) != 0);

    const after: u16 = c.ra8_sys_prcr().*;
    try std.testing.expectEqual(k_ra8_prcr_test_key_only, after);
    try std.testing.expect((after & k_ra8_prcr_test_prc0_msk) == 0);
}

test "ra8_prot_scope_begin leaves unlocked on break until explicit ra8_sys_prcr_lock_all" {
    c.ra8_fake_mmap_reset();

    var observed_during_body: u16 = 0;
    var once: u32 = c.ra8_prot_scope_begin(@intCast(c.k_ra8_prcr_unlock_cgc));
    while (once != 0) : (once = c.ra8_prot_scope_end()) {
        observed_during_body = c.ra8_sys_prcr().*;
        break;
    }

    try std.testing.expect((observed_during_body & k_ra8_prcr_test_prc0_msk) != 0);
    const after: u16 = c.ra8_sys_prcr().*;
    try std.testing.expectEqual(@as(u16, @intCast(c.k_ra8_prcr_unlock_cgc)), after);

    c.ra8_sys_prcr_lock_all();
    try std.testing.expectEqual(k_ra8_prcr_test_key_only, c.ra8_sys_prcr().*);
}

test "ra8_sys_prcr_unlock_cgc and lock_all helpers" {
    c.ra8_fake_mmap_reset();

    c.ra8_sys_prcr_unlock_cgc();
    try std.testing.expectEqual(@as(u16, @intCast(c.k_ra8_prcr_unlock_cgc)), c.ra8_sys_prcr().*);

    c.ra8_sys_prcr_lock_all();
    try std.testing.expectEqual(k_ra8_prcr_test_key_only, c.ra8_sys_prcr().*);
}

test "PRCR class-to-bit mapping cross-verified against FSP" {
    try std.testing.expectEqual(@as(u16, 0x0001), k_ra8_prcr_test_prc0_msk);
    try std.testing.expectEqual(@as(u16, 0x0002), k_ra8_prcr_test_prc1_msk);
    try std.testing.expectEqual(@as(u16, 0x0008), k_ra8_prcr_test_prc3_msk);
    try std.testing.expectEqual(@as(u16, 0x0010), k_ra8_prcr_test_prc4_msk);
    try std.testing.expectEqual(@as(u16, 0x0020), k_ra8_prcr_test_prc5_msk);

    try std.testing.expectEqual(k_ra8_prcr_test_prc0_msk, @as(u16, @intCast(c.k_ra8_prcr_grp0_cgc)));
    try std.testing.expectEqual(k_ra8_prcr_test_prc1_msk, @as(u16, @intCast(c.k_ra8_prcr_grp1_lpm)));
}
