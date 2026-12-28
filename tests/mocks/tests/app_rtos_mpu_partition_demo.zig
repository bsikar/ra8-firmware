// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: fw_rtos + Armv8-M MPU partition table bring-up.

const std = @import("std");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const soc = @import("ra8_regs");
const ra8_mpu = @import("ra8_mpu");
const defs = @import("mock_test_defs.zig");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");

const test_mpu_mram_base: usize = defs.ra8_board_mram_base;
const test_mpu_sram_base: usize = defs.ra8_board_sram_base;
const test_mpu_peri_base: usize = defs.ra8_periph_bus_base_addr;

const test_mpu_mram_size: u32 = defs.ra8_board_mram_size;
const test_mpu_sram_size: u32 = defs.ra8_board_sram_size + defs.ra8_board_noinit_size;
const test_mpu_peri_size: u32 = 0x1000_0000;
const test_mpu_dregion16: u32 = 0x0000_1000;

const test_mpu_mair0_normal: u8 = 0xFF;
const test_mpu_mair0_device: u8 = 0x04;
const test_mpu_blink_iters: u8 = 4;
const test_mpu_mair0_word: u32 = (@as(u32, test_mpu_mair0_device) << 8) | @as(u32, test_mpu_mair0_normal);

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
    soc.mpu.ra8_mpu_regs().*.TYPE = test_mpu_dregion16;
}

const mpu_test_regions = [3]ra8_mpu.Region{
    .{
        .base = test_mpu_mram_base,
        .size = test_mpu_mram_size,
        .priv = defs.ra8_mpu_perm_ro,
        .unpriv = defs.ra8_mpu_perm_ro,
        .executable = true,
        .shareable = defs.ra8_mpu_share_non,
        .attr_idx = defs.ra8_mpu_attr_idx_0,
    },
    .{
        .base = test_mpu_sram_base,
        .size = test_mpu_sram_size,
        .priv = defs.ra8_mpu_perm_rw,
        .unpriv = defs.ra8_mpu_perm_rw,
        .executable = false,
        .shareable = defs.ra8_mpu_share_inner,
        .attr_idx = defs.ra8_mpu_attr_idx_0,
    },
    .{
        .base = test_mpu_peri_base,
        .size = test_mpu_peri_size,
        .priv = defs.ra8_mpu_perm_rw,
        .unpriv = defs.ra8_mpu_perm_none,
        .executable = false,
        .shareable = defs.ra8_mpu_share_outer,
        .attr_idx = defs.ra8_mpu_attr_idx_1,
    },
};

fn makeDemoCfg() ra8_mpu.Config {
    return .{
        .regions = &mpu_test_regions,
        .region_count = mpu_test_regions.len,
        .mair0 = test_mpu_mair0_word,
        .mair1 = 0,
        .privdefena = true,
        .hfnmiena = false,
    };
}

// MC/DC: Decision `ra8_mpu_configure() != ok` (all-valid vector).
test "mpu_demo: configure(3-region table) ok" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(err.ok, ra8_mpu.abi.ra8_mpu_configure(&cfg));
    try std.testing.expect((soc.mpu.ra8_mpu_regs().*.CTRL & 1) != 0);
}

test "mpu_demo: LED1 init after MPU configure" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(err.ok, ra8_mpu.abi.ra8_mpu_configure(&cfg));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(defs.ra8_board_led1));
}

// MC/DC: Decision `ra8_board_led_toggle != ok` (ok-loop vector).
test "mpu_demo: thread_entry blink loop N iterations" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(err.ok, ra8_mpu.abi.ra8_mpu_configure(&cfg));
    try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_init(defs.ra8_board_led1));
    var i: u8 = 0;
    while (i < test_mpu_blink_iters) : (i += 1) {
        try std.testing.expectEqual(err.ok, board.abi.ra8_board_led_toggle(defs.ra8_board_led1));
    }
}

// MC/DC: Decision `cfg == NULL` (failure vector).
test "mpu_demo: configure(NULL) rejected" {
    resetWorld();
    try std.testing.expectEqual(err.null_ptr, ra8_mpu.abi.ra8_mpu_configure(null));
}

// MC/DC: Decision `size is power-of-two` (failure vector).
test "mpu_demo: configure rejects non-power-of-two region size" {
    resetWorld();
    const bad: ra8_mpu.Region = .{
        .base = test_mpu_sram_base,
        .size = 0x0001_2345,
        .priv = defs.ra8_mpu_perm_rw,
        .unpriv = defs.ra8_mpu_perm_rw,
        .executable = false,
        .shareable = defs.ra8_mpu_share_inner,
        .attr_idx = defs.ra8_mpu_attr_idx_0,
    };
    const cfg: ra8_mpu.Config = .{
        .regions = @ptrCast(&bad),
        .region_count = 1,
        .mair0 = test_mpu_mair0_word,
        .mair1 = 0,
        .privdefena = true,
        .hfnmiena = false,
    };
    try std.testing.expectEqual(err.invalid_arg, ra8_mpu.abi.ra8_mpu_configure(&cfg));
}

// MC/DC: Decision `region_count > DREGION` (failure vector).
test "mpu_demo: configure rejects region_count > DREGION" {
    resetWorld();
    soc.mpu.ra8_mpu_regs().*.TYPE = @as(u32, 2) << 8;
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(err.invalid_arg, ra8_mpu.abi.ra8_mpu_configure(&cfg));
}
