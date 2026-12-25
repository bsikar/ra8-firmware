// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MPU boot map brought up through the ra8_mpu HAL self-test.

const core = @import("fw_core");
const board = @import("ra8_board");
const mpu = @import("ra8_mpu");

const k_mpu_boot_baud: u32 = 115200;
const k_mpu_boot_sckdivcr_exp: u32 = 0x32233432;
const k_mpu_boot_shram_base: usize = 0x22100000;
const k_mpu_boot_shram_size: u32 = 0x000A0000;
const k_mpu_boot_idx_shram: usize = 4;

const k_ra8_mpu_boot_region_count: u8 = 5;
const k_ra8_mpu_attr_idx_1: u8 = 1;
const k_ra8_ok: u16 = 0;
const k_ra8_sys_sckdivcr_addr: usize = 0x4001E020;

const MpuBootResult = enum(u8) {
    pass = 0,
    fail_mpu = 1,
    fail_map = 2,
    fail_mmio = 3,
};

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const MpuRegion = mpu.Region;

const k_pass_banner = "mpu_boot_map_hal: mpu-via-hal PASS\r\n";
const k_fail_setup = "mpu_boot_map_hal: setup FAIL\r\n";
const k_fail_mpu = "mpu_boot_map_hal: mpu-disabled FAIL\r\n";
const k_fail_map = "mpu_boot_map_hal: boot-map FAIL\r\n";
const k_fail_mmio = "mpu_boot_map_hal: device-MMIO FAIL\r\n";

fn mpuBootWfiForever() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn mpuBootTestEnabled() bool {
    return mpu.abi.ra8_mpu_is_enabled() != 0;
}

fn mpuBootTestMap() bool {
    var count: u8 = 0;
    const map = mpu.abi.ra8_mpu_boot_map(&count) orelse return false;
    if (count != k_ra8_mpu_boot_region_count) return false;
    const shram = &map[k_mpu_boot_idx_shram];
    if (shram.base != k_mpu_boot_shram_base) return false;
    if (shram.size != k_mpu_boot_shram_size) return false;
    if (shram.attr_idx != k_ra8_mpu_attr_idx_1) return false;
    return true;
}

fn mpuBootTestDeviceMmio() bool {
    const sckdivcr_reg: *const volatile u32 = @ptrFromInt(k_ra8_sys_sckdivcr_addr);
    const sckdivcr = sckdivcr_reg.*;
    if (sckdivcr == 0) return false;
    if (sckdivcr != k_mpu_boot_sckdivcr_exp) return false;
    return true;
}

fn mpuBootRunSelftest() MpuBootResult {
    if (!mpuBootTestEnabled()) return .fail_mpu;
    if (!mpuBootTestMap()) return .fail_map;
    if (!mpuBootTestDeviceMmio()) return .fail_mmio;
    return .pass;
}

fn mpuBootSetup() bool {
    const bringup_cfg = BringupCfg{ .console_baud = k_mpu_boot_baud };
    var bringup_out = BringupOut{};
    return board.bringup.run(&bringup_cfg, &bringup_out) == k_ra8_ok;
}

fn mpuBootEmit(line: []const u8) void {
    if (line.len == 0) return;
    _ = board.console.write(line);
    _ = board.console.flush();
}

pub fn main() void {
    core.log.init();
    core.log.emitInfo("MPU_BOOT", "==== mpu_boot_map_hal: MPU boot map via ra8_mpu HAL ====");

    if (!mpuBootSetup()) {
        core.log.emitInfo("MPU_BOOT", "setup FAILED (CGC / console) -- halting");
        mpuBootEmit(k_fail_setup);
        mpuBootWfiForever();
    }

    switch (mpuBootRunSelftest()) {
        .pass => {
            core.log.emitInfo("MPU_BOOT", "mpu-via-hal PASS (enabled + canonical map + Device MMIO)");
            mpuBootEmit(k_pass_banner);
        },
        .fail_mpu => {
            core.log.emitInfo("MPU_BOOT", "MPU-enabled step FAILED (apply_boot_map did not enable)");
            mpuBootEmit(k_fail_mpu);
        },
        .fail_map => {
            core.log.emitInfo("MPU_BOOT", "boot-map step FAILED (region table mismatch)");
            mpuBootEmit(k_fail_map);
        },
        .fail_mmio => {
            core.log.emitInfo("MPU_BOOT", "device-MMIO step FAILED");
            mpuBootEmit(k_fail_mmio);
        },
    }

    mpuBootWfiForever();
}
