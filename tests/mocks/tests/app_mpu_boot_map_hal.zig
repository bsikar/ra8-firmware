// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: MPU boot map brought up via the ra8_mpu HAL.
//! Host twin of examples/ek_ra8d2/hw_pending/mpu_boot_map_hal/src/main.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const soc = @import("ra8_regs");
const ra8_mpu = @import("ra8_mpu");
const defs = @import("mock_test_defs.zig");

const app_mpu_dregion: u8 = 8;
const app_mpu_few: u8 = 4;
const app_mpu_mair0: u32 = 0x0004_44FF;
const app_shram_base: usize = 0x2210_0000;
const app_shram_size: u32 = 0x000A_0000;
const app_shram_rbar: u32 = 0x2210_0003;
const app_shram_rlar: u32 = 0x2219_FFE3;
const app_region_count: u8 = 5;
const app_idx_shram: usize = 4;

fn appResetWorld(dregion: u8) void {
    mocks.ra8_fake_mmap_reset();
    var init_regs: soc.mpu.RMpuRegs = .{ .TYPE = 0, .CTRL = 0, .RNR = 0, .RBAR = 0, .RLAR = 0, .RBAR_A1 = 0, .RLAR_A1 = 0, .RBAR_A2 = 0, .RLAR_A2 = 0, .RBAR_A3 = 0, .RLAR_A3 = 0, .reserved0 = 0, .MAIR0 = 0, .MAIR1 = 0 };
    init_regs.TYPE = @as(u32, dregion) << 8;
    soc.mpu.ra8_mpu_regs().* = init_regs;
}

fn appMapIsCanonical() bool {
    var count: u8 = 0;
    const map = ra8_mpu.abi.ra8_mpu_boot_map(&count);
    if (map == null) {
        return false;
    }
    if (count != app_region_count) {
        return false;
    }
    const shram = &map.?[app_idx_shram];
    if (shram.base != app_shram_base) {
        return false;
    }
    if (shram.size != app_shram_size) {
        return false;
    }
    if (shram.attr_idx != defs.ra8_mpu_attr_idx_1) {
        return false;
    }
    return true;
}

test "mpu_boot_map_hal: apply_boot_map installs the map + enables MPU" {
    appResetWorld(app_mpu_dregion);

    try std.testing.expectEqual(err.ok, ra8_mpu.abi.ra8_mpu_apply_boot_map());
    try std.testing.expectEqual(true, (ra8_mpu.abi.ra8_mpu_is_enabled() != 0));
    try std.testing.expectEqual(true, appMapIsCanonical());

    const s: soc.mpu.RMpuRegs = soc.mpu.ra8_mpu_regs().*;
    try std.testing.expectEqual(app_mpu_mair0, s.MAIR0);
    try std.testing.expectEqual(@as(u32, 0), s.MAIR1);
    const expected_ctrl: u32 = @as(u32, @intCast(soc.mpu.ra8_mpu_ctrl_enable)) |
        @as(u32, @intCast(soc.mpu.ra8_mpu_ctrl_privdefena));
    try std.testing.expectEqual(expected_ctrl, s.CTRL);

    try std.testing.expectEqual(@as(u32, app_region_count - 1), s.RNR);
    try std.testing.expectEqual(app_shram_rbar, s.RBAR);
    try std.testing.expectEqual(app_shram_rlar, s.RLAR);
}

test "mpu_boot_map_hal: step-1 verdict is FAIL when MPU never enabled" {
    appResetWorld(app_mpu_dregion);
    try std.testing.expectEqual(false, (ra8_mpu.abi.ra8_mpu_is_enabled() != 0));
}

test "mpu_boot_map_hal: apply fails + MPU stays off on too few regions" {
    appResetWorld(app_mpu_few);
    try std.testing.expectEqual(err.invalid_arg, ra8_mpu.abi.ra8_mpu_apply_boot_map());
    try std.testing.expectEqual(false, (ra8_mpu.abi.ra8_mpu_is_enabled() != 0));
}
