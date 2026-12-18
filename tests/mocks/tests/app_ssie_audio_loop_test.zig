// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: SSIE I2S internal-loopback bring-up.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_test_ssie_app_channel: u8 = 0;
const k_test_ssie_app_bad_channel: u8 = 4;
const k_test_ssie_app_tx_threshold: u8 = 4;
const k_test_ssie_app_rx_threshold: u8 = 4;
const k_test_ssie_app_sample_count: u8 = 16;

const k_test_ssie_pattern = [16]u32{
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

fn defaultCfg() c.ra8_ssie_cfg_t {
    return .{
        .role = c.k_ra8_ssie_role_controller,
        .format = c.k_ra8_ssie_format_i2s,
        .data_word = c.k_ra8_ssie_dwl_16,
        .system_word = c.k_ra8_ssie_swl_32,
        .bclk_div = c.k_ra8_ssie_bclk_div_32,
        .use_gpt_clk = false,
        .long_frame = true,
        .bckp_rising = false,
        .lrckp_low = false,
        .spdp_high = false,
        .byte_swap = false,
        .lr_continue = false,
        .bck_idle_stop = false,
        .enable_aucke = true,
        .tx_threshold = k_test_ssie_app_tx_threshold,
        .rx_threshold = k_test_ssie_app_rx_threshold,
    };
}

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_mstp_init();
}

// MC/DC: Compound decision `init != ok || start != ok || write_sample != ok` (golden vector).
test "ssie_audio_loop: init + start + stream" {
    resetWorld();
    const cfg = defaultCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_init(k_test_ssie_app_channel, &cfg));
    // Seed SSISR.IIRQ so ra8_ssie_start sees the channel as idle.
    c.ra8_ssie(k_test_ssie_app_channel).?.SSISR = @as(u32, c.k_ra8_ssie_mask_iirq);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_ssie_start(k_test_ssie_app_channel, c.k_ra8_ssie_dir_tx_rx),
    );
    var i: u8 = 0;
    while (i < k_test_ssie_app_sample_count) : (i += 1) {
        try std.testing.expectEqual(
            c.k_ra8_ok,
            c.ra8_ssie_write_sample(k_test_ssie_app_channel, k_test_ssie_pattern[i]),
        );
    }
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_stop(k_test_ssie_app_channel));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ssie_deinit(k_test_ssie_app_channel));
}

// MC/DC: Decision `cfg == nullptr` (NULL vector).
test "ssie_audio_loop: NULL cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_ssie_init(k_test_ssie_app_channel, null));
}

// MC/DC: Decision `channel < k_ra8_ssie_max_channel` (out-of-range vector).
test "ssie_audio_loop: bad channel rejected" {
    resetWorld();
    const cfg = defaultCfg();
    try std.testing.expect(c.ra8_ssie_init(k_test_ssie_app_bad_channel, &cfg) != c.k_ra8_ok);
}

// MC/DC: Decision `channel < k_ra8_ssie_max_channel` for write_sample (out-of-range vector).
test "ssie_audio_loop: write bad channel rejected" {
    resetWorld();
    try std.testing.expect(c.ra8_ssie_write_sample(k_test_ssie_app_bad_channel, 0xDEAD_BEEF) != c.k_ra8_ok);
}
