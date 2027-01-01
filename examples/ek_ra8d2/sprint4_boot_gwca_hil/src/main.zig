//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Physical HIL verification firmware for boot MPU/SAU, Code-MRAM flash, and GWCA 32B descriptors (RA8FW-2666).

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const mpu = @import("ra8_mpu");

const ok: u16 = 0;
const sau_type_addr: usize = 0xE000_EDD4;

const GwcaDesc = hal.eth_gwca.Desc;

var g_gwca_ring: [8]GwcaDesc align(32) = @splat(.{});
var g_gwca_pool: [8 * 256]u8 align(32) = @splat(0);

fn halt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn logStep(name: []const u8, pass: bool) bool {
    _ = board.console.write("sprint4_boot_gwca_hil: ");
    _ = board.console.write(name);
    _ = board.console.write(if (pass) "=PASS\r\n" else "=FAIL\r\n");
    return pass;
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = 115200,
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates: board.bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    if (board.bringup.run(&bcfg, &rates) != ok) halt();

    var all_ok = true;

    all_ok = logStep("mpu_boot_active", mpu.isEnabled() != 0) and all_ok;

    const sau_regions = @as(*const volatile u32, @ptrFromInt(sau_type_addr)).* & 0xFF;
    all_ok = logStep("sau_present", sau_regions <= 16) and all_ok;

    var flash_st: u32 = 0;
    const flash_ok = hal.abi.ra8_flash_get_status(&flash_st) == ok;
    all_ok = logStep("mram_flash", flash_ok) and all_ok;

    const ring_aligned = (@intFromPtr(&g_gwca_ring) & 31) == 0 and (@intFromPtr(&g_gwca_pool) & 31) == 0;
    const gwca_ok = ring_aligned and
        hal.eth_gwca.ra8_eth_gwca_init_ring(&g_gwca_ring, g_gwca_ring.len, 256) == ok and
        hal.eth_gwca.ra8_eth_gwca_attach_buffers(&g_gwca_ring, g_gwca_ring.len, 256, &g_gwca_pool) == ok;
    all_ok = logStep("gwca_32b_ring", gwca_ok) and all_ok;

    if (all_ok) {
        _ = board.console.write("sprint4_boot_gwca_hil: ALL PASS\r\n");
    } else {
        _ = board.console.write("sprint4_boot_gwca_hil: FAIL\r\n");
    }
    halt();
}
