// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: ThreadX + Armv8-M MPU partition table bring-up.

const std = @import("std");
const c = @import("mocks_part2_compat");
const fw_core = @import("fw_core");

const k_test_mpu_mram_base: usize = c.k_ra8_board_mram_base;
const k_test_mpu_sram_base: usize = c.k_ra8_board_sram_base;
const k_test_mpu_peri_base: usize = c.k_ra8_periph_bus_base_addr;

const k_test_mpu_mram_size: u32 = c.k_ra8_board_mram_size;
const k_test_mpu_sram_size: u32 = c.k_ra8_board_sram_size + c.k_ra8_board_noinit_size;
const k_test_mpu_peri_size: u32 = 0x1000_0000;
const k_test_mpu_dregion16: u32 = 0x0000_1000;

const k_test_mpu_mair0_normal: u8 = 0xFF;
const k_test_mpu_mair0_device: u8 = 0x04;
const k_test_mpu_blink_iters: u8 = 4;
const k_test_mpu_mair0_word: u32 = (@as(u32, k_test_mpu_mair0_device) << 8) | @as(u32, k_test_mpu_mair0_normal);

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    c.ra8_mpu_regs().*.TYPE = k_test_mpu_dregion16;
}

const s_mpu_test_regions = [3]c.ra8_mpu_region_t{
    .{
        .base = k_test_mpu_mram_base,
        .size = k_test_mpu_mram_size,
        .priv = c.k_ra8_mpu_perm_ro,
        .unpriv = c.k_ra8_mpu_perm_ro,
        .executable = true,
        .shareable = c.k_ra8_mpu_share_non,
        .attr_idx = c.k_ra8_mpu_attr_idx_0,
    },
    .{
        .base = k_test_mpu_sram_base,
        .size = k_test_mpu_sram_size,
        .priv = c.k_ra8_mpu_perm_rw,
        .unpriv = c.k_ra8_mpu_perm_rw,
        .executable = false,
        .shareable = c.k_ra8_mpu_share_inner,
        .attr_idx = c.k_ra8_mpu_attr_idx_0,
    },
    .{
        .base = k_test_mpu_peri_base,
        .size = k_test_mpu_peri_size,
        .priv = c.k_ra8_mpu_perm_rw,
        .unpriv = c.k_ra8_mpu_perm_none,
        .executable = false,
        .shareable = c.k_ra8_mpu_share_outer,
        .attr_idx = c.k_ra8_mpu_attr_idx_1,
    },
};

fn makeDemoCfg() c.ra8_mpu_cfg_t {
    return .{
        .regions = &s_mpu_test_regions[0],
        .region_count = s_mpu_test_regions.len,
        .mair0 = k_test_mpu_mair0_word,
        .mair1 = 0,
        .privdefena = true,
        .hfnmiena = false,
    };
}

// MC/DC: Decision `ra8_mpu_configure() != ok` (all-valid vector).
test "mpu_demo: configure(3-region table) ok" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mpu_configure(&cfg));
    try std.testing.expect((c.ra8_mpu_regs().*.CTRL & 1) != 0);
}

test "mpu_demo: LED1 init after MPU configure" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mpu_configure(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_init(c.k_ra8_board_led1));
}

// MC/DC: Decision `ra8_board_led_toggle != ok` (ok-loop vector).
test "mpu_demo: thread_entry blink loop N iterations" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mpu_configure(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_init(c.k_ra8_board_led1));
    var i: u8 = 0;
    while (i < k_test_mpu_blink_iters) : (i += 1) {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_toggle(c.k_ra8_board_led1));
    }
}

// MC/DC: Decision `cfg == NULL` (failure vector).
test "mpu_demo: configure(NULL) rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_mpu_configure(null));
}

// MC/DC: Decision `size is power-of-two` (failure vector).
test "mpu_demo: configure rejects non-power-of-two region size" {
    resetWorld();
    const bad: c.ra8_mpu_region_t = .{
        .base = k_test_mpu_sram_base,
        .size = 0x0001_2345,
        .priv = c.k_ra8_mpu_perm_rw,
        .unpriv = c.k_ra8_mpu_perm_rw,
        .executable = false,
        .shareable = c.k_ra8_mpu_share_inner,
        .attr_idx = c.k_ra8_mpu_attr_idx_0,
    };
    const cfg: c.ra8_mpu_cfg_t = .{
        .regions = &bad,
        .region_count = 1,
        .mair0 = k_test_mpu_mair0_word,
        .mair1 = 0,
        .privdefena = true,
        .hfnmiena = false,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mpu_configure(&cfg));
}

// MC/DC: Decision `region_count > DREGION` (failure vector).
test "mpu_demo: configure rejects region_count > DREGION" {
    resetWorld();
    c.ra8_mpu_regs().*.TYPE = @as(u32, 2) << 8;
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_mpu_configure(&cfg));
}
