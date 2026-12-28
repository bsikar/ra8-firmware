// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: SSIE I2S internal-loopback bring-up.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");

const test_ssie_app_channel: u8 = 0;
const test_ssie_app_bad_channel: u8 = 4;
const test_ssie_app_tx_threshold: u8 = 4;
const test_ssie_app_rx_threshold: u8 = 4;
const test_ssie_app_sample_count: u8 = 16;

const test_ssie_pattern = [16]u32{
    0x0000_0000,
    0x30FB_0000,
    0x5A82_0000,
    0x7641_0000,
    0x7FFF_0000,
    0x7641_0000,
    0x5A82_0000,
    0x30FB_0000,
    0x0000_0000,
    0xCF05_0000,
    0xA57E_0000,
    0x89BF_0000,
    0x8001_0000,
    0x89BF_0000,
    0xA57E_0000,
    0xCF05_0000,
};

fn defaultCfg() defs.Ra8SsieCfg {
    return .{
        .role = defs.ra8_ssie_role_controller,
        .format = defs.ra8_ssie_format_i2s,
        .data_word = defs.ra8_ssie_dwl_16,
        .system_word = defs.ra8_ssie_swl_32,
        .bclk_div = defs.ra8_ssie_bclk_div_32,
        .use_gpt_clk = false,
        .long_frame = true,
        .bckp_rising = false,
        .lrckp_low = false,
        .spdp_high = false,
        .byte_swap = false,
        .lr_continue = false,
        .bck_idle_stop = false,
        .enable_aucke = true,
        .tx_threshold = test_ssie_app_tx_threshold,
        .rx_threshold = test_ssie_app_rx_threshold,
    };
}

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_mstp_init();
}

// MC/DC: Compound decision `init != ok || start != ok || write_sample != ok` (golden vector).
test "ssie_audio_loop: init + start + stream" {
    resetWorld();
    const cfg = defaultCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_init(test_ssie_app_channel, &cfg));
    // Seed SSISR.IIRQ so ra8_ssie_start sees the channel as idle.
    soc.ssie.ra8_ssie(test_ssie_app_channel).?.SSISR = @as(u32, soc.ssie.ra8_ssie_mask_iirq);
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_ssie_start(test_ssie_app_channel, defs.ra8_ssie_dir_tx_rx),
    );
    var i: u8 = 0;
    while (i < test_ssie_app_sample_count) : (i += 1) {
        try std.testing.expectEqual(
            err.ok,
            hal.abi.ra8_ssie_write_sample(test_ssie_app_channel, test_ssie_pattern[i]),
        );
    }
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_stop(test_ssie_app_channel));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ssie_deinit(test_ssie_app_channel));
}

// MC/DC: Decision `cfg == nullptr` (NULL vector).
test "ssie_audio_loop: NULL cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_ssie_init(test_ssie_app_channel, null));
}

// MC/DC: Decision `channel < k_ra8_ssie_max_channel` (out-of-range vector).
test "ssie_audio_loop: bad channel rejected" {
    resetWorld();
    const cfg = defaultCfg();
    try std.testing.expect(hal.abi.ra8_ssie_init(test_ssie_app_bad_channel, &cfg) != err.ok);
}

// MC/DC: Decision `channel < k_ra8_ssie_max_channel` for write_sample (out-of-range vector).
test "ssie_audio_loop: write bad channel rejected" {
    resetWorld();
    try std.testing.expect(hal.abi.ra8_ssie_write_sample(test_ssie_app_bad_channel, 0xDEAD_BEEF) != err.ok);
}
