// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: MPU boot map brought up via the ra8_mpu HAL.
//! Host twin of examples/ek_ra8d2/hw_pending/mpu_boot_map_hal/src/main.c.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_app_mpu_dregion: u8 = 8;
const k_app_mpu_few: u8 = 4;
const k_app_mpu_mair0: u32 = 0x0004_44FF;
const k_app_shram_base: usize = 0x2210_0000;
const k_app_shram_size: u32 = 0x000A_0000;
const k_app_shram_rbar: u32 = 0x2210_0003;
const k_app_shram_rlar: u32 = 0x2219_FFE3;
const k_app_region_count: u8 = 5;
const k_app_idx_shram: usize = 4;

fn appResetWorld(dregion: u8) void {
    c.ra8_fake_mmap_reset();
    var init_regs = std.mem.zeroes(c.r_mpu_regs_t);
    init_regs.TYPE = @as(u32, dregion) << 8;
    c.ra8_mpu_regs().* = init_regs;
}

fn appMapIsCanonical() bool {
    var count: u8 = 0;
    const map = c.ra8_mpu_boot_map(&count);
    if (map == null) {
        return false;
    }
    if (count != k_app_region_count) {
        return false;
    }
    const shram = &map[k_app_idx_shram];
    if (shram.base != k_app_shram_base) {
        return false;
    }
    if (shram.size != k_app_shram_size) {
        return false;
    }
    if (shram.attr_idx != c.k_ra8_mpu_attr_idx_1) {
        return false;
    }
    return true;
}

test "mpu_boot_map_hal: apply_boot_map installs the map + enables MPU" {
    appResetWorld(k_app_mpu_dregion);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mpu_apply_boot_map());
    try std.testing.expectEqual(true, c.ra8_mpu_is_enabled());
    try std.testing.expectEqual(true, appMapIsCanonical());

    const s: c.r_mpu_regs_t = c.ra8_mpu_regs().*;
    try std.testing.expectEqual(k_app_mpu_mair0, s.MAIR0);
    try std.testing.expectEqual(@as(u32, 0), s.MAIR1);
    const expected_ctrl: u32 = @as(u32, @intCast(c.k_ra8_mpu_ctrl_enable)) |
        @as(u32, @intCast(c.k_ra8_mpu_ctrl_privdefena));
    try std.testing.expectEqual(expected_ctrl, s.CTRL);

    try std.testing.expectEqual(@as(u32, k_app_region_count - 1), s.RNR);
    try std.testing.expectEqual(k_app_shram_rbar, s.RBAR);
    try std.testing.expectEqual(k_app_shram_rlar, s.RLAR);
}

test "mpu_boot_map_hal: step-1 verdict is FAIL when MPU never enabled" {
    appResetWorld(k_app_mpu_dregion);
    try std.testing.expectEqual(false, c.ra8_mpu_is_enabled());
}

test "mpu_boot_map_hal: apply fails + MPU stays off on too few regions" {
    appResetWorld(k_app_mpu_few);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mpu_apply_boot_map());
    try std.testing.expectEqual(false, c.ra8_mpu_is_enabled());
}
