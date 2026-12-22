// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! MPU boot map brought up through the ra8_mpu HAL self-test.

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

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const MpuRegion = extern struct {
    base: usize = 0,
    size: u32 = 0,
    priv: u8 = 0,
    unpriv: u8 = 0,
    executable: bool = false,
    shareable: u8 = 0,
    attr_idx: u8 = 0,
};

extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_log_emit_info(tag: [*:0]const u8, message: [*:0]const u8) callconv(.c) void;
inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
extern fn ra8_mpu_is_enabled() callconv(.c) bool;
extern fn ra8_mpu_boot_map(out_count: *u8) callconv(.c) ?[*]const MpuRegion;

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
    return ra8_mpu_is_enabled();
}

fn mpuBootTestMap() bool {
    var count: u8 = 0;
    const map = ra8_mpu_boot_map(&count) orelse return false;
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
    return ra8_board_bringup(&bringup_cfg, &bringup_out) == k_ra8_ok;
}

fn mpuBootEmit(line: []const u8) void {
    if (line.len == 0) return;
    _ = ra8_board_uart_console_write(line.ptr, line.len);
    _ = ra8_board_uart_console_flush();
}

pub fn main() void {
    ra8_log_init();
    ra8_log_emit_info("MPU_BOOT", "==== mpu_boot_map_hal: MPU boot map via ra8_mpu HAL ====");

    if (!mpuBootSetup()) {
        ra8_log_emit_info("MPU_BOOT", "setup FAILED (CGC / console) -- halting");
        mpuBootEmit(k_fail_setup);
        mpuBootWfiForever();
    }

    switch (mpuBootRunSelftest()) {
        .pass => {
            ra8_log_emit_info("MPU_BOOT", "mpu-via-hal PASS (enabled + canonical map + Device MMIO)");
            mpuBootEmit(k_pass_banner);
        },
        .fail_mpu => {
            ra8_log_emit_info("MPU_BOOT", "MPU-enabled step FAILED (apply_boot_map did not enable)");
            mpuBootEmit(k_fail_mpu);
        },
        .fail_map => {
            ra8_log_emit_info("MPU_BOOT", "boot-map step FAILED (region table mismatch)");
            mpuBootEmit(k_fail_map);
        },
        .fail_mmio => {
            ra8_log_emit_info("MPU_BOOT", "device-MMIO step FAILED");
            mpuBootEmit(k_fail_mmio);
        },
    }

    mpuBootWfiForever();
}
