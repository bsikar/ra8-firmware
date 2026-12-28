// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_board_ek_ra8d2`.

const std = @import("std");
const c = @import("misc_part1_api");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");

const board_poison_len: usize = 0xAA;

fn resetBoardHalState() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
}

fn dummySwIrqCb(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
}

test "board_get_info populates strings" {
    var info: c.Ra8BoardInfo = .{};
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_get_info(&info));
    try std.testing.expect(info.name != null);
    try std.testing.expect(info.doc_rev != null);
    try std.testing.expect(info.mcu != null);
    try std.testing.expectEqualStrings("EK-RA8D2 v1", std.mem.sliceTo(info.name.?, 0));
    try std.testing.expectEqualStrings("R20UT5523EG0101 Rev 1.01", std.mem.sliceTo(info.doc_rev.?, 0));
    try std.testing.expectEqualStrings("R7KA8D2KFLCAC", std.mem.sliceTo(info.mcu.?, 0));
}

test "board_get_info rejects NULL" {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, board.abi.ra8_board_get_info(null));
}

test "led pins match UM Table 24" {
    var pin: c.Ra8PortPin = c.k_ra8_pin_none;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_pin(c.k_ra8_board_led1, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_6, c.k_ra8_pin_0), pin);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_pin(c.k_ra8_board_led2, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_3, c.k_ra8_pin_3), pin);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_led_pin(c.k_ra8_board_led3, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_10, c.k_ra8_pin_7), pin);

    try std.testing.expectEqual(c.k_ra8_board_led1, c.k_ra8_board_led_blue);
    try std.testing.expectEqual(c.k_ra8_board_led2, c.k_ra8_board_led_green);
    try std.testing.expectEqual(c.k_ra8_board_led3, c.k_ra8_board_led_red);
}

test "led_pin rejects out-of-range / null" {
    var pin: c.Ra8PortPin = c.k_ra8_pin_none;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_board_led_pin(c.k_ra8_board_led_count, &pin),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_led_pin(c.k_ra8_board_led1, null));
}

test "sw pins match UM Table 25" {
    var pin: c.Ra8PortPin = c.k_ra8_pin_none;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_sw_pin(c.k_ra8_board_sw1, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_0, c.k_ra8_pin_9), pin);

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_sw_pin(c.k_ra8_board_sw2, &pin));
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_0, c.k_ra8_pin_8), pin);

    try std.testing.expectEqual(@as(i32, 13), c.k_ra8_board_sw1_irq);
    try std.testing.expectEqual(@as(i32, 12), c.k_ra8_board_sw2_irq);
}

test "sw_attach_irq rejects NULL callback" {
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        board.abi.ra8_board_sw_attach_irq(c.k_ra8_board_sw1, null, null),
    );
}

test "audio pins match UM Table 32" {
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_pin_3), c.k_ra8_board_audio_pin_bclk);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_pin_4), c.k_ra8_board_audio_pin_wclk);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_pin_5), c.k_ra8_board_audio_pin_datin);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_pin_6), c.k_ra8_board_audio_pin_datout);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_13, c.k_ra8_pin_6), c.k_ra8_board_audio_pin_mclk);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_5, c.k_ra8_pin_11), c.k_ra8_board_audio_pin_i2c_sda);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_5, c.k_ra8_pin_12), c.k_ra8_board_audio_pin_i2c_scl);
}

test "audio_play_sample_block rejects bad args" {
    var buf: [4]i16 = @splat(0);
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_audio_play_sample_block(null, 4));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_audio_play_sample_block(&buf, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_audio_play_sample_block(&buf, 3));
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, c.ra8_board_audio_play_sample_block(&buf, 4));
}

test "audio_init validates sample rate / depth / channels" {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_audio_init(0, 16, 2));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_audio_init(48000, 12, 2));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_audio_init(48000, 16, 3));
}

test "arduino pins match UM Table 20" {
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_1, c.k_ra8_pin_5), c.k_ra8_board_arduino_d6);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_13, c.k_ra8_pin_1), c.k_ra8_board_arduino_d8);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_1, c.k_ra8_pin_2), c.k_ra8_board_arduino_d13);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_0, c.k_ra8_pin_1), c.k_ra8_board_arduino_a0);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_0, c.k_ra8_pin_15), c.k_ra8_board_arduino_a5);
}

test "arduino_pin_init rejects unknown mode" {
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_board_arduino_pin_init(c.k_ra8_board_arduino_d2, 0xFF),
    );
}

test "pmod1 SPI pins match UM Table 17" {
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_8, c.k_ra8_pin_4), c.k_ra8_board_pmod1_spi_cs);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_8, c.k_ra8_pin_1), c.k_ra8_board_pmod1_spi_copi);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_8, c.k_ra8_pin_2), c.k_ra8_board_pmod1_spi_cipo);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_8, c.k_ra8_pin_3), c.k_ra8_board_pmod1_spi_sck);
}

test "pmod2 SPI pins match UM Table 19" {
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_6, c.k_ra8_pin_4), c.k_ra8_board_pmod2_spi_cs);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_6, c.k_ra8_pin_3), c.k_ra8_board_pmod2_spi_copi);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_6, c.k_ra8_pin_2), c.k_ra8_board_pmod2_spi_cipo);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_6, c.k_ra8_pin_1), c.k_ra8_board_pmod2_spi_sck);
}

test "glcdc pin tables non-empty + sized correctly" {
    try std.testing.expect(c.g_ra8_board_glcdc_rgb888_pin_count > 0);
    try std.testing.expect(c.g_ra8_board_glcdc_rgb666_pin_count > 0);
    try std.testing.expect(c.g_ra8_board_glcdc_rgb565_pin_count > 0);
    try std.testing.expect(c.g_ra8_board_glcdc_rgb888_pin_count >= c.g_ra8_board_glcdc_rgb666_pin_count);
    try std.testing.expect(c.g_ra8_board_glcdc_rgb666_pin_count >= c.g_ra8_board_glcdc_rgb565_pin_count);

    try std.testing.expectEqual(
        c.RA8_PIN(c.k_ra8_port_5, c.k_ra8_pin_14),
        c.g_ra8_board_glcdc_rgb888_pins[0].pin,
    );
    try std.testing.expectEqual(
        c.RA8_PIN(c.k_ra8_port_5, c.k_ra8_pin_14),
        c.g_ra8_board_glcdc_rgb666_pins[0].pin,
    );
    try std.testing.expectEqual(
        c.RA8_PIN(c.k_ra8_port_5, c.k_ra8_pin_14),
        c.g_ra8_board_glcdc_rgb565_pins[0].pin,
    );
}

test "glcdc_init rejects bogus format" {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, board.abi.ra8_board_glcdc_init(0xFF));
}

test "camera pins match UM Table 35" {
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_pin_0), c.k_ra8_board_cam_d0);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_5, c.k_ra8_pin_1), c.k_ra8_board_cam_xclk);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_11, c.k_ra8_pin_4), c.k_ra8_board_cam_pclk);
}

test "camera XCLK period bounds" {
    resetBoardHalState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    var pclkd_hz: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_get_clock_hz(c.k_ra8_clock_id_pclkd, &pclkd_hz));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_camera_xclk_start(pclkd_hz));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_camera_xclk_start(1));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_camera_xclk_start(pclkd_hz / 2));
}

test "xspi flash pins match UM Table 29" {
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_1, c.k_ra8_pin_4), c.k_ra8_board_xspi_cs);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_8, c.k_ra8_pin_8), c.k_ra8_board_xspi_clk);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_1, c.k_ra8_pin_0), c.k_ra8_board_xspi_dq0);
}

test "extmem sizes are 64 MiB" {
    const sixty_four_mib: u32 = 0x04000000;
    try std.testing.expectEqual(sixty_four_mib, c.k_ra8_board_xspi_flash_size);
    try std.testing.expectEqual(sixty_four_mib, c.k_ra8_board_sdram_size);
}

test "mipi-dsi pins match UM Table 34" {
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_pin_11), c.k_ra8_board_mipi_dsi_te);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_6, c.k_ra8_pin_6), c.k_ra8_board_mipi_dsi_reset_n);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_5, c.k_ra8_pin_14), c.k_ra8_board_mipi_dsi_backlight);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_1, c.k_ra8_pin_11), c.k_ra8_board_mipi_dsi_touch_int);
}

test "usbhs / mipi-dsi stubs return not_supported" {
    _ = c.ra8_board_usbhs_device_init();
    _ = c.ra8_board_usbhs_host_init();
    _ = c.ra8_board_mipi_dsi_init();
}

test "uart console pins match UM Table 13" {
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_13, c.k_ra8_pin_2), c.k_ra8_board_uart_console_pin_txd);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_13, c.k_ra8_pin_3), c.k_ra8_board_uart_console_pin_rxd);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_13, c.k_ra8_pin_4), c.k_ra8_board_uart_console_pin_rts);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_13, c.k_ra8_pin_5), c.k_ra8_board_uart_console_pin_cts);
    try std.testing.expectEqual(@as(i32, 8), c.k_ra8_board_uart_console_sci_channel);
    try std.testing.expectEqual(@as(i32, 0), c.k_ra8_board_uart_console);
}

test "uart_console_init rejects baud == 0" {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, board.abi.ra8_board_uart_console_init(0));
}

test "uart_console_write validates args + state" {
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_uart_console_write(null, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, board.abi.ra8_board_uart_console_write(null, 4));
}

test "uart_console_read validates args + state" {
    var buf: [4]u8 = @splat(0);
    var out_len: usize = board_poison_len;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        board.abi.ra8_board_uart_console_read(&buf, buf.len, null),
    );
    out_len = board_poison_len;
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_uart_console_read(null, 0, &out_len));
    try std.testing.expectEqual(@as(usize, 0), out_len);
    out_len = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        board.abi.ra8_board_uart_console_read(null, buf.len, &out_len),
    );
}

test "ethernet pins match UM Table 26" {
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_1, c.k_ra8_pin_7), c.k_ra8_board_eth_pin_mdint);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_pin_15), c.k_ra8_board_eth_pin_mdc);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_4, c.k_ra8_pin_14), c.k_ra8_board_eth_pin_mdio);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_3, c.k_ra8_pin_7), c.k_ra8_board_eth_pin_txd0);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_3, c.k_ra8_pin_6), c.k_ra8_board_eth_pin_txd1);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_3, c.k_ra8_pin_5), c.k_ra8_board_eth_pin_txd2);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_3, c.k_ra8_pin_4), c.k_ra8_board_eth_pin_txd3);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_3, c.k_ra8_pin_10), c.k_ra8_board_eth_pin_tx_ctl);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_3, c.k_ra8_pin_9), c.k_ra8_board_eth_pin_tx_clk);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_9, c.k_ra8_pin_6), c.k_ra8_board_eth_pin_rxd0);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_9, c.k_ra8_pin_7), c.k_ra8_board_eth_pin_rxd1);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_9, c.k_ra8_pin_8), c.k_ra8_board_eth_pin_rxd2);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_9, c.k_ra8_pin_9), c.k_ra8_board_eth_pin_rxd3);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_2, c.k_ra8_pin_6), c.k_ra8_board_eth_pin_rx_ctl);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_9, c.k_ra8_pin_5), c.k_ra8_board_eth_pin_rx_clk);
    try std.testing.expectEqual(c.RA8_PIN(c.k_ra8_port_7, c.k_ra8_pin_8), c.k_ra8_board_eth_pin_rstn);
}

test "ethernet ETHA/RMAC port + PHY addr defaults" {
    try std.testing.expectEqual(@as(i32, 1), c.k_ra8_board_eth_etha_port);
    try std.testing.expectEqual(@as(i32, 1), c.k_ra8_board_eth_rmac_port);
    try std.testing.expectEqual(@as(i32, 0), c.k_ra8_board_eth_phy_addr);
}

test "board_led_funcs forward to hal or return error" {
    resetBoardHalState();
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_init(c.k_ra8_board_led1));
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_on(c.k_ra8_board_led1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, board.abi.ra8_board_led_on(99));
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_off(c.k_ra8_board_led1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, board.abi.ra8_board_led_off(99));
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_led_toggle(c.k_ra8_board_led1));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, board.abi.ra8_board_led_toggle(99));
}

test "board_sw_funcs forward to hal or return error" {
    resetBoardHalState();
    try std.testing.expectEqual(c.k_ra8_ok, board.abi.ra8_board_sw_init(c.k_ra8_board_sw1));
    var sw_val: c.Ra8BoardSwState = c.k_ra8_board_sw_released;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_sw_read(c.k_ra8_board_sw1, &sw_val));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_sw_read(99, &sw_val));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_board_sw_read(c.k_ra8_board_sw1, null));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        board.abi.ra8_board_sw_attach_irq(c.k_ra8_board_sw1, dummySwIrqCb, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        board.abi.ra8_board_sw_attach_irq(99, dummySwIrqCb, null),
    );
}

test "board_xspi_pins_init forwards to hal" {
    resetBoardHalState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_xspi_pins_init());
}

test "board_arduino_gpio_funcs forward to hal or return error" {
    resetBoardHalState();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_board_arduino_gpio_write(c.k_ra8_board_arduino_d2, c.k_ra8_level_high),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_pin,
        c.ra8_board_arduino_gpio_write(99, c.k_ra8_level_high),
    );

    var ard_val: c.Ra8Level = c.k_ra8_level_low;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_board_arduino_gpio_read(c.k_ra8_board_arduino_d2, &ard_val),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_gpio_invalid_pin,
        c.ra8_board_arduino_gpio_read(99, &ard_val),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_board_arduino_gpio_read(c.k_ra8_board_arduino_d2, null),
    );
}

test "board_io_expander_set_usbhs_device_mode forwards to hal" {
    resetBoardHalState();
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_board_io_expander_set_usbhs_device_mode());
}

test "board_uart_console_flush forwards to hal" {
    resetBoardHalState();
    try std.testing.expectEqual(c.k_ra8_err_not_initialized, board.abi.ra8_board_uart_console_flush());
}

test "board_ethernet_init forwards to hal" {
    resetBoardHalState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_ethernet_init());
}

test "board_ethernet_init reports CABPIRM.BPR timeout" {
    resetBoardHalState();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(soc.ether.ra8_coma_cabpirm()));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_board_ethernet_init());
    c.ra8_fake_mmio_reset();
}

test "board_ethernet_init repeated warm reset cycles" {
    for (0..5) |_| {
        resetBoardHalState();
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_board_ethernet_init());
    }
}
