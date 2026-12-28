// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig EK-RA8D2 board test helpers for `tests/misc/tests/ra8_board_ek_ra8d2*.zig`.

const fw_core = @import("fw_core");
const err = fw_core.err;
const hal = @import("ra8_hal");
const board = @import("ra8_board_ek_ra8d2");
const fw_if_api = @import("fw_if_api");
const ra8_io = @import("ra8_io");
const fw_ov5640 = @import("fw_ov5640");
const mocks = @import("ra8_test_mocks");
const soc = @import("ra8_regs");
const ceu_h = @import("ceu_test_helpers.zig");
pub const Ra8CeuConfig = ceu_h.Ra8CeuConfig;

pub const Ra8Err = err.Err;
pub const ok = err.ok;
pub const fail = err.fail;
pub const no_mem = err.no_mem;
pub const invalid_arg = err.invalid_arg;
pub const invalid_state = err.invalid_state;
pub const invalid_size = err.invalid_size;
pub const not_found = err.not_found;
pub const not_supported = err.not_supported;
pub const timeout = err.timeout;
pub const busy = err.busy;
pub const not_initialized = err.not_initialized;
pub const hw_init_failed = err.hw_init_failed;
pub const hw_timeout = err.hw_timeout;
pub const gpio_conflict = err.gpio_conflict;
pub const gpio_invalid_pin = err.gpio_invalid_pin;
pub const null_ptr = err.null_ptr;

pub const ra8_fake_mmap_reset = mocks.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_reset = mocks.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = mocks.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_fail_nth_wait = mocks.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = mocks.ra8_fake_mmio_set_poll_hook;

pub const Ra8IoStream = ra8_io.Stream;
pub const ra8_io_stream_puts = ra8_io.abi.ra8_io_stream_puts;

pub const Ra8I2cCfg = hal.i2c.Cfg;
pub const ra8_i2c_speed_standard: u32 = 100_000;

pub const ra8_mstp_init = hal.abi.ra8_mstp_init;
pub const ra8_mstp_get_refcount = hal.abi.ra8_mstp_get_refcount;
pub const ra8_cgc_init = hal.abi.ra8_cgc_init;
pub const ra8_cgc_get_clock_hz = hal.abi.ra8_cgc_get_clock_hz;
pub const ra8_gpio_output_init = hal.abi.ra8_gpio_output_init;
pub const ra8_i2c_init = hal.abi.ra8_i2c_init;
pub const ra8_pdm_init = hal.abi.ra8_pdm_init;
pub const ra8_pdm_deinit = hal.abi.ra8_pdm_deinit;
pub const ra8_pdm_configure = hal.abi.ra8_pdm_configure;
pub const ra8_touch_close = hal.abi.ra8_touch_close;

// Port, GPIO, Time, Bit Constants, CGC, ISR, Fake IRQ, Exception
pub const Ra8Port = u8;
pub const ra8_port_0: Ra8Port = 0;
pub const ra8_port_1: Ra8Port = 1;
pub const ra8_port_2: Ra8Port = 2;
pub const ra8_port_3: Ra8Port = 3;
pub const ra8_port_4: Ra8Port = 4;
pub const ra8_port_5: Ra8Port = 5;
pub const ra8_port_6: Ra8Port = 6;
pub const ra8_port_7: Ra8Port = 7;
pub const ra8_port_8: Ra8Port = 8;
pub const ra8_port_9: Ra8Port = 9;
pub const ra8_port_10: Ra8Port = 10;
pub const ra8_port_11: Ra8Port = 11;
pub const ra8_port_12: Ra8Port = 12;
pub const ra8_port_13: Ra8Port = 13;
pub const ra8_port_14: Ra8Port = 14;
pub const ra8_port_count: Ra8Port = 15;
pub const ra8_port_max: Ra8Port = 14;

pub const Ra8Pin = u8;
pub const ra8_pin_0: Ra8Pin = 0;
pub const ra8_pin_1: Ra8Pin = 1;
pub const ra8_pin_2: Ra8Pin = 2;
pub const ra8_pin_3: Ra8Pin = 3;
pub const ra8_pin_4: Ra8Pin = 4;
pub const ra8_pin_5: Ra8Pin = 5;
pub const ra8_pin_6: Ra8Pin = 6;
pub const ra8_pin_7: Ra8Pin = 7;
pub const ra8_pin_8: Ra8Pin = 8;
pub const ra8_pin_9: Ra8Pin = 9;
pub const ra8_pin_10: Ra8Pin = 10;
pub const ra8_pin_11: Ra8Pin = 11;
pub const ra8_pin_12: Ra8Pin = 12;
pub const ra8_pin_13: Ra8Pin = 13;
pub const ra8_pin_14: Ra8Pin = 14;
pub const ra8_pin_15: Ra8Pin = 15;
pub const ra8_pin_count: Ra8Pin = 16;
pub const ra8_pin_max: Ra8Pin = 15;

pub const Ra8PortPin = u16;
pub const ra8_pin_none: Ra8PortPin = 0xFFFF;
pub const ra8_pin_led1: Ra8PortPin = 0x0600;
pub const ra8_pin_led2: Ra8PortPin = 0x0303;
pub const ra8_pin_led3: Ra8PortPin = 0x0A07;
pub const ra8_pin_lcd_reset_l: Ra8PortPin = 0x0606;
pub const ra8_pin_lcd_blen: Ra8PortPin = 0x050E;

pub inline fn RA8_PIN(port: anytype, pin: anytype) Ra8PortPin {
    return (@as(u16, @intCast(port)) << 8) | @as(u16, @intCast(pin));
}
pub inline fn RA8_PIN_PORT(p: anytype) Ra8Port {
    return @truncate((@as(u16, @intCast(p)) >> 8) & 0xFF);
}
pub inline fn RA8_PIN_PIN(p: anytype) Ra8Pin {
    return @truncate(@as(u16, @intCast(p)) & 0xFF);
}

pub const Ra8Level = u8;
pub const ra8_level_low: Ra8Level = 0;
pub const ra8_level_high: Ra8Level = 1;

pub const Ra8PinPull = u8;
pub const ra8_pull_none: Ra8PinPull = 0;
pub const ra8_pull_up: Ra8PinPull = 1;
pub const ra8_pull_down: Ra8PinPull = 2;

pub const Ra8Psel = u8;
pub const ra8_psel_gpio: Ra8Psel = 0x00;
pub const ra8_psel_sci_async: Ra8Psel = 0x04;
pub const ra8_psel_ceu: Ra8Psel = 0x0F;
pub const ra8_psel_usb_fs: Ra8Psel = 0x13;
pub const ra8_psel_usb_hs: Ra8Psel = 0x14;

pub const ra8_cpuclk0_hz: u32 = 1000000000;
pub const ra8_pclka_hz: u32 = 125000000;

pub const Ra8ClockId = u8;
pub const ra8_clock_id_cpuclk0: Ra8ClockId = 0;
pub const ra8_clock_id_cpuclk1: Ra8ClockId = 1;
pub const ra8_clock_id_iclk: Ra8ClockId = 2;
pub const ra8_clock_id_pclka: Ra8ClockId = 3;
pub const ra8_clock_id_pclkb: Ra8ClockId = 4;
pub const ra8_clock_id_pclkc: Ra8ClockId = 5;
pub const ra8_clock_id_pclkd: Ra8ClockId = 6;
pub const ra8_clock_id_pclke: Ra8ClockId = 7;
pub const ra8_clock_id_fclk: Ra8ClockId = 8;
pub const ra8_clock_id_mriclk: Ra8ClockId = 9;

// EK-RA8D2 Board, Panel, Touch, OV5640, Clock/PWM/Timer Interfaces, PDM
pub const ra8_board_sram_base: usize = 0x22000000;
pub const ra8_board_sdram_base: usize = 0x68000000;
pub const ra8_board_sdram_size: u32 = 0x04000000;
pub const ra8_board_xspi_flash_size: u32 = 0x04000000;

pub const panel_width_px: u16 = 1024;
pub const panel_height_px: u16 = 600;
pub const ra8_board_fb_align_bytes: u16 = 64;

pub const Ra8BoardInfo = extern struct {
    name: ?[*:0]const u8 = null,
    doc_rev: ?[*:0]const u8 = null,
    mcu: ?[*:0]const u8 = null,
};

pub const Ra8BoardLedId = u8;
pub const ra8_board_led1: Ra8BoardLedId = 0;
pub const ra8_board_led2: Ra8BoardLedId = 1;
pub const ra8_board_led3: Ra8BoardLedId = 2;
pub const ra8_board_led_blue: Ra8BoardLedId = ra8_board_led1;
pub const ra8_board_led_green: Ra8BoardLedId = ra8_board_led2;
pub const ra8_board_led_red: Ra8BoardLedId = ra8_board_led3;
pub const ra8_board_led_count: Ra8BoardLedId = 3;

pub const Ra8BoardSwId = u8;
pub const ra8_board_sw1: Ra8BoardSwId = 0;
pub const ra8_board_sw2: Ra8BoardSwId = 1;
pub const ra8_board_sw_count: Ra8BoardSwId = 2;
pub const ra8_board_sw1_irq: u8 = 13;
pub const ra8_board_sw2_irq: u8 = 12;

pub const Ra8BoardSwState = u8;
pub const ra8_board_sw_released: Ra8BoardSwState = 0;
pub const ra8_board_sw_pressed: Ra8BoardSwState = 1;
pub const Ra8BoardSwIrqCb = ?*const fn (?*anyopaque) callconv(.c) void;

pub const Ra8BoardGlcdcFmt = u8;
pub const ra8_board_glcdc_fmt_rgb888: Ra8BoardGlcdcFmt = 0;
pub const ra8_board_glcdc_fmt_rgb666: Ra8BoardGlcdcFmt = 1;
pub const ra8_board_glcdc_fmt_rgb565: Ra8BoardGlcdcFmt = 2;

pub const Ra8BoardGlcdcPin = extern struct {
    signal: ?[*]const u8 = null,
    pin: Ra8PortPin = 0,
};

pub const Ra8BoardBacklightCaps = extern struct {
    min_pct: u8 = 0,
    max_pct: u8 = 0,
    supports_pwm: bool = false,
};

pub const ra8_board_audio_pin_bclk: Ra8PortPin = RA8_PIN(ra8_port_4, ra8_pin_3);
pub const ra8_board_audio_pin_wclk: Ra8PortPin = RA8_PIN(ra8_port_4, ra8_pin_4);
pub const ra8_board_audio_pin_datin: Ra8PortPin = RA8_PIN(ra8_port_4, ra8_pin_5);
pub const ra8_board_audio_pin_datout: Ra8PortPin = RA8_PIN(ra8_port_4, ra8_pin_6);
pub const ra8_board_audio_pin_mclk: Ra8PortPin = RA8_PIN(ra8_port_13, ra8_pin_6);
pub const ra8_board_audio_pin_i2c_sda: Ra8PortPin = RA8_PIN(ra8_port_5, ra8_pin_11);
pub const ra8_board_audio_pin_i2c_scl: Ra8PortPin = RA8_PIN(ra8_port_5, ra8_pin_12);

pub const Ra8BoardArduinoPin = u16;
pub const ra8_board_arduino_d2: Ra8BoardArduinoPin = RA8_PIN(ra8_port_0, ra8_pin_11);
pub const ra8_board_arduino_d3: Ra8BoardArduinoPin = RA8_PIN(ra8_port_8, ra8_pin_11);
pub const ra8_board_arduino_d4: Ra8BoardArduinoPin = RA8_PIN(ra8_port_8, ra8_pin_10);
pub const ra8_board_arduino_d6: Ra8BoardArduinoPin = RA8_PIN(ra8_port_1, ra8_pin_5);
pub const ra8_board_arduino_d8: Ra8BoardArduinoPin = RA8_PIN(ra8_port_13, ra8_pin_1);
pub const ra8_board_arduino_d13: Ra8BoardArduinoPin = RA8_PIN(ra8_port_1, ra8_pin_2);
pub const ra8_board_arduino_a0: Ra8BoardArduinoPin = RA8_PIN(ra8_port_0, ra8_pin_1);
pub const ra8_board_arduino_a5: Ra8BoardArduinoPin = RA8_PIN(ra8_port_0, ra8_pin_15);

pub const Ra8BoardArduinoMode = u8;
pub const ra8_board_arduino_mode_input: Ra8BoardArduinoMode = 0;
pub const ra8_board_arduino_mode_input_pullup: Ra8BoardArduinoMode = 1;
pub const ra8_board_arduino_mode_output: Ra8BoardArduinoMode = 2;

pub const ra8_board_pmod1_spi_cs: Ra8PortPin = RA8_PIN(ra8_port_8, ra8_pin_4);
pub const ra8_board_pmod1_spi_copi: Ra8PortPin = RA8_PIN(ra8_port_8, ra8_pin_1);
pub const ra8_board_pmod1_spi_cipo: Ra8PortPin = RA8_PIN(ra8_port_8, ra8_pin_2);
pub const ra8_board_pmod1_spi_sck: Ra8PortPin = RA8_PIN(ra8_port_8, ra8_pin_3);
pub const ra8_board_pmod2_spi_cs: Ra8PortPin = RA8_PIN(ra8_port_6, ra8_pin_4);
pub const ra8_board_pmod2_spi_copi: Ra8PortPin = RA8_PIN(ra8_port_6, ra8_pin_3);
pub const ra8_board_pmod2_spi_cipo: Ra8PortPin = RA8_PIN(ra8_port_6, ra8_pin_2);
pub const ra8_board_pmod2_spi_sck: Ra8PortPin = RA8_PIN(ra8_port_6, ra8_pin_1);

pub const ra8_board_cam_d0: Ra8PortPin = RA8_PIN(ra8_port_4, ra8_pin_0);
pub const ra8_board_cam_d7: Ra8PortPin = RA8_PIN(ra8_port_7, ra8_pin_3);
pub const ra8_board_cam_vsync: Ra8PortPin = RA8_PIN(ra8_port_11, ra8_pin_2);
pub const ra8_board_cam_hsync: Ra8PortPin = RA8_PIN(ra8_port_11, ra8_pin_3);
pub const ra8_board_cam_pclk: Ra8PortPin = RA8_PIN(ra8_port_11, ra8_pin_4);
pub const ra8_board_cam_xclk: Ra8PortPin = RA8_PIN(ra8_port_5, ra8_pin_1);
pub const ra8_board_cam_rst: Ra8PortPin = RA8_PIN(ra8_port_7, ra8_pin_9);
pub const ra8_board_camera_i2c_channel: u8 = 1;

pub const ra8_board_xspi_cs: Ra8PortPin = RA8_PIN(ra8_port_1, ra8_pin_4);
pub const ra8_board_xspi_clk: Ra8PortPin = RA8_PIN(ra8_port_8, ra8_pin_8);
pub const ra8_board_xspi_reset: Ra8PortPin = RA8_PIN(ra8_port_1, ra8_pin_6);
pub const ra8_board_xspi_dq0: Ra8PortPin = RA8_PIN(ra8_port_1, ra8_pin_0);

pub const ra8_board_mipi_dsi_te: Ra8PortPin = RA8_PIN(ra8_port_4, ra8_pin_11);
pub const ra8_board_mipi_dsi_reset_n: Ra8PortPin = RA8_PIN(ra8_port_6, ra8_pin_6);
pub const ra8_board_mipi_dsi_backlight: Ra8PortPin = RA8_PIN(ra8_port_5, ra8_pin_14);
pub const ra8_board_mipi_dsi_touch_int: Ra8PortPin = RA8_PIN(ra8_port_1, ra8_pin_11);

pub const ra8_board_uart_console: u8 = 0;
pub const ra8_board_uart_console_sci_channel: u8 = 8;
pub const ra8_board_uart_console_pin_txd: Ra8PortPin = RA8_PIN(ra8_port_13, ra8_pin_2);
pub const ra8_board_uart_console_pin_rxd: Ra8PortPin = RA8_PIN(ra8_port_13, ra8_pin_3);
pub const ra8_board_uart_console_pin_rts: Ra8PortPin = RA8_PIN(ra8_port_13, ra8_pin_4);
pub const ra8_board_uart_console_pin_cts: Ra8PortPin = RA8_PIN(ra8_port_13, ra8_pin_5);

pub const ra8_board_eth_pin_mdint: Ra8PortPin = RA8_PIN(ra8_port_1, ra8_pin_7);
pub const ra8_board_eth_pin_mdc: Ra8PortPin = RA8_PIN(ra8_port_4, ra8_pin_15);
pub const ra8_board_eth_pin_mdio: Ra8PortPin = RA8_PIN(ra8_port_4, ra8_pin_14);
pub const ra8_board_eth_pin_txd0: Ra8PortPin = RA8_PIN(ra8_port_3, ra8_pin_7);
pub const ra8_board_eth_pin_txd1: Ra8PortPin = RA8_PIN(ra8_port_3, ra8_pin_6);
pub const ra8_board_eth_pin_txd2: Ra8PortPin = RA8_PIN(ra8_port_3, ra8_pin_5);
pub const ra8_board_eth_pin_txd3: Ra8PortPin = RA8_PIN(ra8_port_3, ra8_pin_4);
pub const ra8_board_eth_pin_tx_ctl: Ra8PortPin = RA8_PIN(ra8_port_3, ra8_pin_10);
pub const ra8_board_eth_pin_tx_clk: Ra8PortPin = RA8_PIN(ra8_port_3, ra8_pin_9);
pub const ra8_board_eth_pin_rxd0: Ra8PortPin = RA8_PIN(ra8_port_9, ra8_pin_6);
pub const ra8_board_eth_pin_rxd1: Ra8PortPin = RA8_PIN(ra8_port_9, ra8_pin_7);
pub const ra8_board_eth_pin_rxd2: Ra8PortPin = RA8_PIN(ra8_port_9, ra8_pin_8);
pub const ra8_board_eth_pin_rxd3: Ra8PortPin = RA8_PIN(ra8_port_9, ra8_pin_9);
pub const ra8_board_eth_pin_rx_ctl: Ra8PortPin = RA8_PIN(ra8_port_2, ra8_pin_6);
pub const ra8_board_eth_pin_rx_clk: Ra8PortPin = RA8_PIN(ra8_port_9, ra8_pin_5);
pub const ra8_board_eth_pin_rstn: Ra8PortPin = RA8_PIN(ra8_port_7, ra8_pin_8);
pub const ra8_board_eth_etha_port: u8 = 1;
pub const ra8_board_eth_rmac_port: u8 = 1;
pub const ra8_board_eth_phy_addr: u8 = 0;

pub const ra8_board_usbfs_pin_dp: Ra8PortPin = RA8_PIN(ra8_port_8, ra8_pin_14);
pub const ra8_board_usbfs_pin_dm: Ra8PortPin = RA8_PIN(ra8_port_8, ra8_pin_15);
pub const ra8_board_usbfs_pin_vbus: Ra8PortPin = RA8_PIN(ra8_port_4, ra8_pin_7);
pub const ra8_board_usbfs_pin_vbusen: Ra8PortPin = RA8_PIN(ra8_port_5, ra8_pin_0);

pub const Ra8BoardUsbPort = u8;
pub const ra8_board_usb_port_fs: Ra8BoardUsbPort = 0;
pub const ra8_board_usb_port_hs: Ra8BoardUsbPort = 1;

pub const Ra8BoardUsbRole = u8;
pub const ra8_board_usb_role_device: Ra8BoardUsbRole = 0;
pub const ra8_board_usb_role_host: Ra8BoardUsbRole = 1;

pub const ra8_board_bringup_leds_none: u32 = 0x0;
pub const ra8_board_bringup_led1: u32 = 0x1;
pub const ra8_board_bringup_led2: u32 = 0x2;
pub const ra8_board_bringup_led3: u32 = 0x4;
pub const ra8_board_bringup_leds_all: u32 = 0x7;

pub const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

pub const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const Ra8BoardClockRates = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const ra8_board_shared_ram_base: usize = 0x22100000;
pub const ra8_board_cpu1_sram_base: usize = 0x22190000;
pub const ra8_board_cpu1_image_base: usize = 0x020C0000;
pub const ra8_board_shared_ram_size_bytes: u32 = 0x90000;
pub const ra8_board_cpu1_sram_size_bytes: u32 = 0x10000;
pub const ra8_board_cpu1_image_size_bytes: u32 = 0x40000;

pub const Ra8BoardSharedRam = extern struct {
    base: ?*anyopaque = null,
    size_bytes: u32 = 0,
    non_cacheable: bool = false,
};

pub const Ra8BoardCameraMode = u8;
pub const ra8_board_camera_mode_vga_uyvy: Ra8BoardCameraMode = 0;
pub const ra8_board_camera_mode_vga_jpeg: Ra8BoardCameraMode = 1;
pub const ra8_board_camera_mode_count: Ra8BoardCameraMode = 2;

pub const Ra8BoardCameraCeuConfig = extern struct {
    ceu: Ra8CeuConfig = .{},
    frame_bytes_max: u32 = 0,
    stride_bytes: u32 = 0,
    poll_interval_ms: u32 = 0,
    poll_attempts: u32 = 0,
    xclk_hz: u32 = 0,
    settle_ms: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
};

pub const ra8_touch_max_points: u8 = 5;
pub const ra8_touch_irq_pin_unset: u8 = 32;

pub const Ra8BoardTouchCfg = extern struct {
    max_points: u8 = 0,
    irq_pin: u8 = 0,
};

// ---- fw_if_clock / ra8_board_ek_ra8d2_clock_profile --------------------
pub const FwClockModuleKind = u8;
pub const fw_clock_module_none: FwClockModuleKind = 0;
pub const fw_clock_module_core: FwClockModuleKind = 1;
pub const fw_clock_module_uart: FwClockModuleKind = 2;
pub const fw_clock_module_spi: FwClockModuleKind = 3;
pub const fw_clock_module_i2c: FwClockModuleKind = 4;
pub const fw_clock_module_can: FwClockModuleKind = 5;
pub const fw_clock_module_timer: FwClockModuleKind = 6;
pub const fw_clock_module_pwm: FwClockModuleKind = 7;
pub const fw_clock_module_adc: FwClockModuleKind = 8;
pub const fw_clock_module_dac: FwClockModuleKind = 9;
pub const fw_clock_module_dma: FwClockModuleKind = 10;
pub const fw_clock_module_display: FwClockModuleKind = 11;
pub const fw_clock_module_camera: FwClockModuleKind = 12;
pub const fw_clock_module_usb: FwClockModuleKind = 13;
pub const fw_clock_module_ethernet: FwClockModuleKind = 14;
pub const fw_clock_module_sdhost: FwClockModuleKind = 15;
pub const fw_clock_module_crypto: FwClockModuleKind = 16;
pub const fw_clock_module_rtc: FwClockModuleKind = 17;
pub const fw_clock_module_watchdog: FwClockModuleKind = 18;
pub const fw_clock_module_memory: FwClockModuleKind = 19;
pub const fw_clock_module_kind_count: u32 = 20;

pub const FwClockModule = extern struct {
    kind: FwClockModuleKind = 0,
    index: u8 = 0,
};

pub const FwClockIface = extern struct {
    rate_for: ?*const fn (?*anyopaque, FwClockModule, ?*u32) callconv(.c) Ra8Err = null,
    set_gate: ?*const fn (?*anyopaque, FwClockModule, bool) callconv(.c) Ra8Err = null,
    has_module: ?*const fn (?*anyopaque, FwClockModule, ?*bool) callconv(.c) Ra8Err = null,
};

pub const FwClock = extern struct {
    iface: ?*const FwClockIface = null,
    ctx: ?*anyopaque = null,
    bound: bool = false,
};

// ---- fw_if_pwm / fw_if_timer -----------------------------------------------
pub const FwPwmDuty = u32;
pub const FwPwmPolarity = u8;
pub const fw_pwm_pol_none: FwPwmPolarity = 0;
pub const fw_pwm_pol_active_high: FwPwmPolarity = 1;
pub const fw_pwm_pol_active_low: FwPwmPolarity = 2;

pub const FwPwmCh = extern struct {
    index: u8 = 0,
};

pub const FwPwmCaps = extern struct {
    channel_count: u8 = 0,
    counter_bits: u8 = 0,
    period_max: u32 = 0,
    has_active_low: bool = false,
};

pub const FwPwmIface = extern struct {
    get_caps: ?*const fn (?*anyopaque, ?*FwPwmCaps) callconv(.c) Ra8Err = null,
    open: ?*const fn (?*anyopaque, FwPwmCh, u32, FwPwmPolarity) callconv(.c) Ra8Err = null,
    close: ?*const fn (?*anyopaque, FwPwmCh) callconv(.c) Ra8Err = null,
    start: ?*const fn (?*anyopaque, FwPwmCh) callconv(.c) Ra8Err = null,
    stop: ?*const fn (?*anyopaque, FwPwmCh) callconv(.c) Ra8Err = null,
    set_period: ?*const fn (?*anyopaque, FwPwmCh, u32) callconv(.c) Ra8Err = null,
    set_duty: ?*const fn (?*anyopaque, FwPwmCh, FwPwmDuty) callconv(.c) Ra8Err = null,
};

pub const FwPwm = extern struct {
    iface: ?*const FwPwmIface = null,
    ctx: ?*anyopaque = null,
    caps: FwPwmCaps = .{},
    bound: bool = false,
};

pub const FwTimerMode = u8;
pub const fw_timer_mode_none: FwTimerMode = 0;
pub const fw_timer_mode_free_run: FwTimerMode = 1;
pub const fw_timer_mode_one_shot: FwTimerMode = 2;
pub const fw_timer_mode_capture: FwTimerMode = 3;

pub const FwTimerCh = extern struct {
    index: u8 = 0,
};

pub const FwTimerCaps = extern struct {
    channel_count: u8 = 0,
    counter_bits: u8 = 0,
    counter_max: u32 = 0,
    has_capture: bool = false,
    has_one_shot: bool = false,
};

pub const FwTimerIface = extern struct {
    get_caps: ?*const fn (?*anyopaque, ?*FwTimerCaps) callconv(.c) Ra8Err = null,
    open: ?*const fn (?*anyopaque, FwTimerCh, FwTimerMode, u32) callconv(.c) Ra8Err = null,
    close: ?*const fn (?*anyopaque, FwTimerCh) callconv(.c) Ra8Err = null,
    start: ?*const fn (?*anyopaque, FwTimerCh) callconv(.c) Ra8Err = null,
    stop: ?*const fn (?*anyopaque, FwTimerCh) callconv(.c) Ra8Err = null,
    read: ?*const fn (?*anyopaque, FwTimerCh, ?*u32) callconv(.c) Ra8Err = null,
    set_period: ?*const fn (?*anyopaque, FwTimerCh, u32) callconv(.c) Ra8Err = null,
    capture_read: ?*const fn (?*anyopaque, FwTimerCh, ?*u32) callconv(.c) Ra8Err = null,
    take_wrap: ?*const fn (?*anyopaque, FwTimerCh, ?*bool) callconv(.c) Ra8Err = null,
};

pub const FwTimer = extern struct {
    iface: ?*const FwTimerIface = null,
    ctx: ?*anyopaque = null,
    caps: FwTimerCaps = .{},
    bound: bool = false,
};

// ---- fw_ov5640 -----------------------------------------------------------
pub const Ra8I2cBusOps = extern struct {
    write: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, bool) callconv(.c) Ra8Err = null,
    read: ?*const fn (?*anyopaque, u8, ?[*]u8, u32) callconv(.c) Ra8Err = null,
    transfer: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, ?[*]u8, u32) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const FwOv5640ReadFn = ?*const fn (?*anyopaque, u8, u16, ?[*]u8) callconv(.c) Ra8Err;
pub const FwOv5640WriteFn = ?*const fn (?*anyopaque, u8, u16, u8) callconv(.c) Ra8Err;
pub const FwOv5640DelayFn = ?*const fn (?*anyopaque, u32) callconv(.c) void;

pub const FwOv5640Bus = extern struct {
    read_reg: FwOv5640ReadFn = null,
    write_reg: FwOv5640WriteFn = null,
    delay_ms: FwOv5640DelayFn = null,
    ctx: ?*anyopaque = null,
};

pub const FwOv5640 = extern struct {
    bus: FwOv5640Bus = .{},
    address: u8 = 0,
    initialized: bool = false,
};

pub const FwOv5640I2cCtx = extern struct {
    bus: Ra8I2cBusOps = .{},
};
// ---- ra8_pdm -------------------------------------------------------------
pub const ra8_pdm_ch0: u8 = 0;
pub const ra8_pdm_ch1: u8 = 1;
pub const ra8_pdm_ch2: u8 = 2;
pub const ra8_pdm_hpf_h_count: usize = 2;
pub const ra8_pdm_comp_h_count: usize = 11;
pub const ra8_pdm_lpf_h1_count: usize = 20;

pub const Ra8PdmChannelCfg = extern struct {
    sinc_order: u8 = 0,
    clock_div: u8 = 0,
    sinc_dec: u8 = 0,
    sinc_range: u8 = 0,
    data_shift: u8 = 0,
    edge: u8 = 0,
    hpf_shift: u8 = 0,
    cf_shift: u8 = 0,
    lpf_shift: u8 = 0,
    rx_threshold: u8 = 0,
    hpf_s0: u16 = 0,
    hpf_k1: u16 = 0,
    hpf_h: [ra8_pdm_hpf_h_count]u16 = @splat(0),
    comp_h: [ra8_pdm_comp_h_count]u16 = @splat(0),
    lpf_h0: u16 = 0,
    lpf_h1: [ra8_pdm_lpf_h1_count]u16 = @splat(0),
};

// HAL Peripherals: ADC, ACMPHS, SRAM, BLE, CRC, Dual-Core, I2C, Arena, GFX, JPEG

pub const Ra8CeuCaptureFormat = u8;
pub const ra8_ceu_fmt_image_capture: Ra8CeuCaptureFormat = 0;
pub const ra8_ceu_fmt_data_synchronous: Ra8CeuCaptureFormat = 1;
pub const ra8_ceu_fmt_data_enable: Ra8CeuCaptureFormat = 2;
pub const Ra8CeuCaptureMode = u8;
pub const ra8_ceu_capture_single: Ra8CeuCaptureMode = 0;
pub const ra8_ceu_capture_continuous: Ra8CeuCaptureMode = 1;
pub const Ra8CeuDataBus = u8;
pub const ra8_ceu_bus_8_bit: Ra8CeuDataBus = 0;
pub const ra8_ceu_bus_16_bit: Ra8CeuDataBus = 1;
pub const Ra8CeuPolarity = u8;
pub const ra8_ceu_pol_high_active: Ra8CeuPolarity = 0;
pub const ra8_ceu_pol_low_active: Ra8CeuPolarity = 1;
pub const Ra8CeuEdge = u8;
pub const ra8_ceu_edge_rising: Ra8CeuEdge = 0;
pub const ra8_ceu_edge_falling: Ra8CeuEdge = 1;
pub const Ra8CeuInputOrder = u8;
pub const ra8_ceu_input_cb0_y0_cr0_y1: Ra8CeuInputOrder = 0;
pub const ra8_ceu_input_cr0_y0_cb0_y1: Ra8CeuInputOrder = 1;
pub const ra8_ceu_input_y0_cb0_y1_cr0: Ra8CeuInputOrder = 2;
pub const ra8_ceu_input_y0_cr0_y1_cb0: Ra8CeuInputOrder = 3;
pub const Ra8CeuOutputFormat = u8;
pub const ra8_ceu_output_ycbcr_420: Ra8CeuOutputFormat = 0;
pub const ra8_ceu_output_ycbcr_422: Ra8CeuOutputFormat = 1;
pub const Ra8CeuBurstMode = u8;
pub const ra8_ceu_burst_32: Ra8CeuBurstMode = 0;
pub const ra8_ceu_burst_64: Ra8CeuBurstMode = 1;
pub const ra8_ceu_burst_128: Ra8CeuBurstMode = 2;
pub const ra8_ceu_burst_256: Ra8CeuBurstMode = 3;
pub const Ra8CeuFieldSelect = u8;
pub const ra8_ceu_field_immediate: Ra8CeuFieldSelect = 0;
pub const ra8_ceu_field_top: Ra8CeuFieldSelect = 1;
pub const ra8_ceu_field_bottom: Ra8CeuFieldSelect = 2;
pub const Ra8CeuPlane = u8;
pub const ra8_ceu_plane_a: Ra8CeuPlane = 0;
pub const ra8_ceu_plane_b: Ra8CeuPlane = 1;

// ---- Pure-Zig board facade bindings (`ra8_board_ek_ra8d2`) -----------------
pub const g_ra8_board_glcdc_rgb565_pins = board.panel.glcdc_rgb565_pins.ptr;
pub const g_ra8_board_glcdc_rgb565_pin_count: usize = board.panel.glcdc_rgb565_pins.len;
pub const g_ra8_board_glcdc_rgb666_pins = board.panel.glcdc_rgb666_pins.ptr;
pub const g_ra8_board_glcdc_rgb666_pin_count: usize = board.panel.glcdc_rgb666_pins.len;
pub const g_ra8_board_glcdc_rgb888_pins = board.panel.glcdc_rgb888_pins.ptr;
pub const g_ra8_board_glcdc_rgb888_pin_count: usize = board.panel.glcdc_rgb888_pins.len;

pub fn ra8_board_led_pin(led: Ra8BoardLedId, out_pin: ?*Ra8PortPin) Ra8Err {
    const dst = out_pin orelse return invalid_arg;
    return board.leds.pin(led, dst);
}
pub fn ra8_board_sw_pin(sw: Ra8BoardSwId, out_pin: ?*Ra8PortPin) Ra8Err {
    const dst = out_pin orelse return invalid_arg;
    return board.switches.pin(sw, dst);
}
pub const ra8_board_sw_read = board.abi.ra8_board_sw_read;
pub const ra8_board_audio_init = board.audio.init;
pub fn ra8_board_audio_play_sample_block(buf: ?[*]const i16, sample_count: usize) Ra8Err {
    const ptr = buf orelse return invalid_arg;
    return board.audio.playSampleBlock(ptr[0..sample_count]);
}
pub const ra8_board_arduino_pin_init = board.pins.arduinoPinInit;
pub const ra8_board_arduino_gpio_write = board.pins.arduinoGpioWrite;
pub fn ra8_board_arduino_gpio_read(pin: Ra8PortPin, out_level: ?*Ra8Level) Ra8Err {
    const dst = out_level orelse return invalid_arg;
    return board.pins.arduinoGpioRead(pin, dst);
}
pub const ra8_board_sdhi_pins_init = board.pins.sdhiInit;
pub const ra8_board_xspi_pins_init = board.pins.xspiInit;
pub const ra8_board_mipi_dsi_init = board.panel.mipiDsiInit;
pub const ra8_board_ethernet_init = board.ethernet.init;
pub const ra8_board_io_expander_apply_sw4 = board.io_expander.applySw4;
pub const ra8_board_io_expander_set_usbhs_device_mode = board.io_expander.setUsbhsDeviceMode;
pub const ra8_board_usbhs_device_init = board.usb.hsDeviceInit;
pub const ra8_board_usbhs_host_init = board.usb.hsHostInit;
pub const ra8_board_usb_port_init = board.usb.portInit;
pub const ra8_board_camera_xclk_start = board.camera.xclkStart;
pub const ra8_board_camera_select_parallel = board.camera.selectParallel;
pub const ra8_board_camera_route_parallel_pins = board.camera.routeParallelPins;
pub const ra8_board_camera_reset = board.camera.reset;
pub fn ra8_board_camera_delay_ms(ctx: ?*anyopaque, ms: u32) callconv(.c) void {
    board.camera.delayMs(ctx, ms);
}
pub fn ra8_board_camera_i2c_ops(out: ?*Ra8I2cBusOps) Ra8Err {
    return board.camera.i2cOps(@ptrCast(out));
}
pub fn ra8_board_camera_get_ceu_config(mode: Ra8BoardCameraMode, frame_bytes_max: u32, out_cfg: ?*Ra8BoardCameraCeuConfig) Ra8Err {
    return board.camera.getCeuConfig(mode, frame_bytes_max, @ptrCast(out_cfg));
}
pub const ra8_board_clock = board.clock.handle;
pub const ra8_board_clock_profile_count = board.clock.profileCount;
pub fn ra8_board_clock_profile_bind(clk: ?*FwClock) Ra8Err {
    return board.clock.profileBind(@ptrCast(clk));
}
pub fn ra8_board_clock_profile_to_chip(mod: FwClockModule, out_chip: ?*FwClockModule) Ra8Err {
    return board.clock.profileToChip(.{ .kind = mod.kind, .index = mod.index }, @ptrCast(out_chip));
}

// ---- Pure-Zig fw_if_api.{clock,pwm,timer} bindings -------------------------
pub fn fw_clock_has_module(clk: anytype, mod: FwClockModule, out_present: ?*bool) Ra8Err {
    return fw_if_api.clock.hasModule(@ptrCast(clk), .{ .kind = mod.kind, .index = mod.index }, out_present);
}
pub fn fw_pwm_get_caps(pwm: ?*const FwPwm, out: ?*FwPwmCaps) Ra8Err {
    return fw_if_api.pwm.getCaps(@ptrCast(pwm), @ptrCast(out));
}
pub fn fw_pwm_open(pwm: ?*const FwPwm, ch: FwPwmCh, period: u32, polarity: FwPwmPolarity) Ra8Err {
    return fw_if_api.pwm.open(@ptrCast(pwm), .{ .index = ch.index }, period, polarity);
}
pub fn fw_pwm_close(pwm: ?*const FwPwm, ch: FwPwmCh) Ra8Err {
    return fw_if_api.pwm.close(@ptrCast(pwm), .{ .index = ch.index });
}
pub fn fw_pwm_start(pwm: ?*const FwPwm, ch: FwPwmCh) Ra8Err {
    return fw_if_api.pwm.start(@ptrCast(pwm), .{ .index = ch.index });
}
pub fn fw_timer_get_caps(tmr: ?*const FwTimer, out: ?*FwTimerCaps) Ra8Err {
    return fw_if_api.timer.getCaps(@ptrCast(tmr), @ptrCast(out));
}
pub fn fw_timer_open(tmr: ?*const FwTimer, ch: FwTimerCh, mode: FwTimerMode, period_us: u32) Ra8Err {
    return fw_if_api.timer.open(@ptrCast(tmr), .{ .index = ch.index }, mode, period_us);
}
pub fn fw_timer_close(tmr: ?*const FwTimer, ch: FwTimerCh) Ra8Err {
    return fw_if_api.timer.close(@ptrCast(tmr), .{ .index = ch.index });
}
pub fn fw_timer_start(tmr: ?*const FwTimer, ch: FwTimerCh) Ra8Err {
    return fw_if_api.timer.start(@ptrCast(tmr), .{ .index = ch.index });
}

// ---- Pure-Zig fw_ov5640 bindings -------------------------------------------
pub fn fw_ov5640_bind_i2c(out_dev: ?*FwOv5640, out_ctx: ?*FwOv5640I2cCtx, ops: ?*const Ra8I2cBusOps, delay_ms: FwOv5640DelayFn) Ra8Err {
    return fw_ov5640.bindI2c(@ptrCast(out_dev), @ptrCast(out_ctx), @ptrCast(ops), delay_ms);
}
pub fn fw_ov5640_read_reg(dev: ?*FwOv5640, reg: u16, out_value: ?*u8) Ra8Err {
    return fw_ov5640.readReg(@ptrCast(dev), reg, out_value);
}
pub fn fw_ov5640_write_reg(dev: ?*FwOv5640, reg: u16, value: u8) Ra8Err {
    return fw_ov5640.writeReg(@ptrCast(dev), reg, value);
}
