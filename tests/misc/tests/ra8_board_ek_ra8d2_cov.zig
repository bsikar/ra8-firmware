// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_board_ek_ra8d2_cov`.

const std = @import("std");
const c = @import("misc_part1_api");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");

const pdm_pfs_routed: u32 = 0x1B010000;
const pdm_rate_hz: u32 = 16000;
const pdm_valid_bits: u8 = 20;
const pdm_mic1_dsr: u32 = 0x40;
const pdm_mic2_dsr: u32 = 0x41;
const pdm_sinc_dec: u8 = 0x7C;
const pdm_comp_tap: u16 = 0x1FE8;
const pdm_comp_last: usize = 10;

fn resetState() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

test "sw_pin rejects null out_pin (line 155)" {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_sw_pin(c.k_ra8_board_sw1, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_sw_pin(c.k_ra8_board_sw2, null));
}

test "sw_init propagates error for invalid sw id (line 169)" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, board.abi.ra8_board_sw_init(99));
}

test "glcdc_init rgb666 routes pins (lines 576-578)" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_glcdc_init(c.k_ra8_board_glcdc_fmt_rgb666));
}

test "glcdc_init rgb565 routes pins (lines 580-582)" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_glcdc_init(c.k_ra8_board_glcdc_fmt_rgb565));
}

test "glcdc_init second call returns conflict (line 593)" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_glcdc_init(c.k_ra8_board_glcdc_fmt_rgb666));
    const err = board.abi.ra8_board_glcdc_init(c.k_ra8_board_glcdc_fmt_rgb666);
    try std.testing.expect(err != c.k_ra8_ok);
}

test "lcd_panel_power_on second call returns conflict (line 629)" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_lcd_panel_power_on());
    const err = board.abi.ra8_board_lcd_panel_power_on();
    try std.testing.expect(err != c.k_ra8_ok);
}

test "backlight_set drives BLEN high then low" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_lcd_panel_power_on());
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_backlight_set(true));
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_backlight_set(false));
}

test "xspi_pins_init second call fails at gpio step (line 714)" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_xspi_pins_init());
    const err = c.ra8_board_xspi_pins_init();
    try std.testing.expect(err != c.k_ra8_ok);
}

test "xspi_pins_init fails in pfs loop (line 733)" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_xspi_pins_init());
    const reset_pin: c.Ra8PortPin = @intCast(c.k_ra8_board_xspi_reset);
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.release(reset_pin));
    const err = c.ra8_board_xspi_pins_init();
    try std.testing.expect(err != c.k_ra8_ok);
}

test "sdhi_pins_init happy path then conflict (lines 773-787)" {
    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_sdhi_pins_init());
    const err = c.ra8_board_sdhi_pins_init();
    try std.testing.expect(err != c.k_ra8_ok);
}

test "arduino_pin_init valid modes (lines 798, 800, 802)" {
    resetState();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_board_arduino_pin_init(c.k_ra8_board_arduino_d2, c.k_ra8_board_arduino_mode_input),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_board_arduino_pin_init(c.k_ra8_board_arduino_d3, c.k_ra8_board_arduino_mode_input_pullup),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_board_arduino_pin_init(c.k_ra8_board_arduino_d4, c.k_ra8_board_arduino_mode_output),
    );
}

test "pdm_mic_route routes P812/P502 and reports conflicts" {
    const pdm_pin_clk = c.RA8_PIN(c.k_ra8_port_8, c.k_ra8_pin_12);
    const pdm_pin_dat = c.RA8_PIN(c.k_ra8_port_5, c.k_ra8_pin_2);

    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, board.pdm.micRoute());
    try std.testing.expectEqual(pdm_pfs_routed, soc.pfs.ra8_pfs_pmn(c.k_ra8_port_8, c.k_ra8_pin_12).?.*);
    try std.testing.expectEqual(pdm_pfs_routed, soc.pfs.ra8_pfs_pmn(c.k_ra8_port_5, c.k_ra8_pin_2).?.*);

    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.claim(pdm_pin_clk, "test.pdm.clk"));
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, board.pdm.micRoute());
    try std.testing.expectEqual(@as(u32, 0), soc.pfs.ra8_pfs_pmn(c.k_ra8_port_5, c.k_ra8_pin_2).?.*);

    resetState();
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.claim(pdm_pin_dat, "test.pdm.dat"));
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, board.pdm.micRoute());
    try std.testing.expectEqual(pdm_pfs_routed, soc.pfs.ra8_pfs_pmn(c.k_ra8_port_8, c.k_ra8_pin_12).?.*);
}

test "pdm_mic_get_config returns per-microphone edge policy" {
    resetState();
    var cfg: board.pdm.MicConfig = .{ .pdm = .{ .sinc_order = 0, .clock_div = 0, .sinc_dec = 0, .sinc_range = 0, .data_shift = 0, .edge = 0, .hpf_shift = 0, .cf_shift = 0, .lpf_shift = 0, .rx_threshold = 0, .hpf_s0 = 0, .hpf_k1 = 0, .hpf_h = @splat(0), .comp_h = @splat(0), .lpf_h0 = 0, .lpf_h1 = @splat(0) }, .sample_rate_hz = 0, .channel = 0, .valid_bits = 0 };
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, board.pdm.micGetConfig(board.pdm.mic1, null));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        board.pdm.micGetConfig(board.pdm.mic_count, &cfg),
    );

    try std.testing.expectEqual(c.k_ra8_ok, board.pdm.micGetConfig(board.pdm.mic1, &cfg));
    try std.testing.expectEqual(pdm_rate_hz, cfg.sample_rate_hz);
    try std.testing.expectEqual(c.k_ra8_pdm_ch2, cfg.channel);
    try std.testing.expectEqual(pdm_valid_bits, cfg.valid_bits);
    try std.testing.expectEqual(@as(u8, 0), cfg.pdm.edge);
    try std.testing.expectEqual(pdm_sinc_dec, cfg.pdm.sinc_dec);
    try std.testing.expectEqual(pdm_comp_tap, cfg.pdm.comp_h[pdm_comp_last]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_configure(cfg.channel, @ptrCast(&cfg.pdm)));
    try std.testing.expectEqual(pdm_mic1_dsr, soc.pdm.ra8_pdm_ch(c.k_ra8_pdm_ch2).*.PDMDSR);

    try std.testing.expectEqual(c.k_ra8_ok, board.pdm.micGetConfig(board.pdm.mic2, &cfg));
    try std.testing.expectEqual(@as(u8, 1), cfg.pdm.edge);
    try std.testing.expectEqual(pdm_sinc_dec, cfg.pdm.sinc_dec);
    try std.testing.expectEqual(pdm_comp_tap, cfg.pdm.comp_h[pdm_comp_last]);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_configure(cfg.channel, @ptrCast(&cfg.pdm)));
    try std.testing.expectEqual(pdm_mic2_dsr, soc.pdm.ra8_pdm_ch(c.k_ra8_pdm_ch2).*.PDMDSR);
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_pdm_deinit());
}

test "backlight caps, standalone init, and brightness bounds" {
    resetState();

    var caps: c.Ra8BoardBacklightCaps = .{};
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, board.abi.ra8_board_backlight_caps(null));
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_backlight_caps(&caps));
    try std.testing.expectEqual(@as(u8, 0), caps.min_pct);
    try std.testing.expectEqual(@as(u8, 100), caps.max_pct);
    try std.testing.expect(!caps.supports_pwm);

    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_backlight_init(false));
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_backlight_set_brightness(100));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, board.abi.ra8_board_backlight_set_brightness(1));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, board.abi.ra8_board_backlight_set_brightness(50));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, board.abi.ra8_board_backlight_set_brightness(99));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, board.abi.ra8_board_backlight_set_brightness(101));
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_backlight_set_brightness(0));
}
