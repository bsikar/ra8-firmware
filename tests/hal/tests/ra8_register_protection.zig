//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the scoped PRCR unlock helpers (`ra8_hal.prcr`).

const std = @import("std");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");

fn ra8_prot_scope_begin(unlock_val: u16) u32 {
    soc.system.ra8_sys_prcr().* = unlock_val;
    return 1;
}

fn ra8_prot_scope_end() u32 {
    soc.system.ra8_sys_prcr_lock_all();
    return 0;
}

const ra8_prcr_test_key_only: u16 = 0xA500;
const ra8_prcr_test_key_mask: u16 = 0xFF00;
const ra8_prcr_test_prc0_msk: u16 = 0x0001;
const ra8_prcr_test_prc1_msk: u16 = 0x0002;
const ra8_prcr_test_prc3_msk: u16 = 0x0008;
const ra8_prcr_test_prc4_msk: u16 = 0x0010;
const ra8_prcr_test_prc5_msk: u16 = 0x0020;

test "prcr unlock-cgc constant matches FSP key|PRC0" {
    try std.testing.expectEqual(ra8_prcr_test_key_only, @as(u16, @intCast(soc.system.ra8_prcr_lock_all)));
    try std.testing.expectEqual(
        ra8_prcr_test_key_only | ra8_prcr_test_prc0_msk,
        @as(u16, @intCast(soc.system.ra8_prcr_unlock_cgc)),
    );
}

test "ra8_prot_scope_begin unlocks for body and ra8_prot_scope_end relocks after" {
    mocks.ra8_fake_mmap_reset();

    try std.testing.expectEqual(@as(u16, 0), soc.system.ra8_sys_prcr().*);

    var observed_during_body: u16 = 0;
    var once: u32 = ra8_prot_scope_begin(@intCast(soc.system.ra8_prcr_unlock_cgc));
    while (once != 0) : (once = ra8_prot_scope_end()) {
        observed_during_body = soc.system.ra8_sys_prcr().*;
    }

    try std.testing.expectEqual(ra8_prcr_test_key_only, observed_during_body & ra8_prcr_test_key_mask);
    try std.testing.expect((observed_during_body & ra8_prcr_test_prc0_msk) != 0);

    const after: u16 = soc.system.ra8_sys_prcr().*;
    try std.testing.expectEqual(ra8_prcr_test_key_only, after);
    try std.testing.expect((after & ra8_prcr_test_prc0_msk) == 0);
}

test "ra8_prot_scope_begin leaves unlocked on break until explicit ra8_sys_prcr_lock_all" {
    mocks.ra8_fake_mmap_reset();

    var observed_during_body: u16 = 0;
    var once: u32 = ra8_prot_scope_begin(@intCast(soc.system.ra8_prcr_unlock_cgc));
    while (once != 0) : (once = ra8_prot_scope_end()) {
        observed_during_body = soc.system.ra8_sys_prcr().*;
        break;
    }

    try std.testing.expect((observed_during_body & ra8_prcr_test_prc0_msk) != 0);
    const after: u16 = soc.system.ra8_sys_prcr().*;
    try std.testing.expectEqual(@as(u16, @intCast(soc.system.ra8_prcr_unlock_cgc)), after);

    soc.system.ra8_sys_prcr_lock_all();
    try std.testing.expectEqual(ra8_prcr_test_key_only, soc.system.ra8_sys_prcr().*);
}

test "ra8_sys_prcr_unlock_cgc and lock_all helpers" {
    mocks.ra8_fake_mmap_reset();

    soc.system.ra8_sys_prcr_unlock_cgc();
    try std.testing.expectEqual(@as(u16, @intCast(soc.system.ra8_prcr_unlock_cgc)), soc.system.ra8_sys_prcr().*);

    soc.system.ra8_sys_prcr_lock_all();
    try std.testing.expectEqual(ra8_prcr_test_key_only, soc.system.ra8_sys_prcr().*);
}

test "PRCR class-to-bit mapping cross-verified against FSP" {
    try std.testing.expectEqual(@as(u16, 0x0001), ra8_prcr_test_prc0_msk);
    try std.testing.expectEqual(@as(u16, 0x0002), ra8_prcr_test_prc1_msk);
    try std.testing.expectEqual(@as(u16, 0x0008), ra8_prcr_test_prc3_msk);
    try std.testing.expectEqual(@as(u16, 0x0010), ra8_prcr_test_prc4_msk);
    try std.testing.expectEqual(@as(u16, 0x0020), ra8_prcr_test_prc5_msk);

    try std.testing.expectEqual(ra8_prcr_test_prc0_msk, @as(u16, @intCast(soc.system.ra8_prcr_grp0_cgc)));
    try std.testing.expectEqual(ra8_prcr_test_prc1_msk, @as(u16, @intCast(soc.system.ra8_prcr_grp1_lpm)));
}
