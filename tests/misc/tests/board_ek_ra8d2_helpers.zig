// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig EK-RA8D2 board test helpers for `tests/misc/tests/ra8_board_ek_ra8d2*.zig`.

const err = @import("fw_core").err;
const common = @import("hal_mock_common.zig");
const hal = @import("ra8_hal");
const ext_ic = @import("ra8_ext_ic");
const board = @import("ra8_board_ek_ra8d2");
const fw_if_api = @import("fw_if_api");
const ra8_io = @import("ra8_io");
const fw_ov5640 = @import("fw_ov5640");
const mocks = @import("ra8_test_mocks");
const ceu_h = @import("ceu_test_helpers.zig");
pub const Ra8CeuConfig = ceu_h.Ra8CeuConfig;

pub const Ra8Err = common.Ra8Err;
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

pub const ra8_fake_mmap_reset = ceu_h.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_reset = ceu_h.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = ceu_h.ra8_fake_mmio_fail_wait;
pub const ra8_fake_mmio_fail_nth_wait = mocks.ra8_fake_mmio_fail_nth_wait;
pub const ra8_fake_mmio_set_poll_hook = mocks.ra8_fake_mmio_set_poll_hook;

pub const Ra8IoStream = ceu_h.Ra8IoStream;
pub const ra8_io_stream_puts = ra8_io.abi.ra8_io_stream_puts;

pub const Ra8I2cCfg = hal.i2c.Cfg;
pub const ra8_i2c_speed_standard = common.ra8_i2c_speed_standard;

pub const ra8_mstp_init = ceu_h.ra8_mstp_init;
pub const ra8_mstp_get_refcount = hal.abi.ra8_mstp_get_refcount;
pub const ra8_cgc_init = hal.abi.ra8_cgc_init;
pub const ra8_cgc_get_clock_hz = ceu_h.ra8_cgc_get_clock_hz;
pub const ra8_gpio_output_init = hal.abi.ra8_gpio_output_init;
pub const ra8_i2c_init = hal.abi.ra8_i2c_init;
pub const ra8_pdm_init = hal.abi.ra8_pdm_init;
pub const ra8_pdm_deinit = hal.abi.ra8_pdm_deinit;
pub const ra8_pdm_configure = hal.abi.ra8_pdm_configure;
pub const ra8_touch_close = ext_ic.abi.ra8_touch_close;

// Port, GPIO, Time, Bit Constants, CGC, ISR, Fake IRQ, Exception
pub const Ra8Port = common.Ra8Port;
pub const ra8_port_0 = common.ra8_port_0;
pub const ra8_port_1 = common.ra8_port_1;
pub const ra8_port_2 = common.ra8_port_2;
pub const ra8_port_3 = common.ra8_port_3;
pub const ra8_port_4 = common.ra8_port_4;
pub const ra8_port_5 = common.ra8_port_5;
pub const ra8_port_6 = common.ra8_port_6;
pub const ra8_port_7 = common.ra8_port_7;
pub const ra8_port_8 = common.ra8_port_8;
pub const ra8_port_9 = common.ra8_port_9;
pub const ra8_port_10 = common.ra8_port_10;
pub const ra8_port_11 = common.ra8_port_11;
pub const ra8_port_12 = common.ra8_port_12;
pub const ra8_port_13 = common.ra8_port_13;
pub const ra8_port_14 = common.ra8_port_14;
pub const ra8_port_count = common.ra8_port_count;
pub const ra8_port_max = common.ra8_port_max;

pub const Ra8Pin = common.Ra8Pin;
pub const ra8_pin_0 = common.ra8_pin_0;
pub const ra8_pin_1 = common.ra8_pin_1;
pub const ra8_pin_2 = common.ra8_pin_2;
pub const ra8_pin_3 = common.ra8_pin_3;
pub const ra8_pin_4 = common.ra8_pin_4;
pub const ra8_pin_5 = common.ra8_pin_5;
pub const ra8_pin_6 = common.ra8_pin_6;
pub const ra8_pin_7 = common.ra8_pin_7;
pub const ra8_pin_8 = common.ra8_pin_8;
pub const ra8_pin_9 = common.ra8_pin_9;
pub const ra8_pin_10 = common.ra8_pin_10;
pub const ra8_pin_11 = common.ra8_pin_11;
pub const ra8_pin_12 = common.ra8_pin_12;
pub const ra8_pin_13 = common.ra8_pin_13;
pub const ra8_pin_14 = common.ra8_pin_14;
pub const ra8_pin_15 = common.ra8_pin_15;
pub const ra8_pin_count = common.ra8_pin_count;
pub const ra8_pin_max = common.ra8_pin_max;

pub const Ra8PortPin = common.Ra8PortPin;
pub const ra8_pin_none = common.ra8_pin_none;
pub const ra8_pin_led1 = common.ra8_pin_led1;
pub const ra8_pin_led2 = common.ra8_pin_led2;
pub const ra8_pin_led3 = common.ra8_pin_led3;
pub const ra8_pin_lcd_reset_l = common.ra8_pin_lcd_reset_l;
pub const ra8_pin_lcd_blen = common.ra8_pin_lcd_blen;

pub const RA8_PIN = common.RA8_PIN;
pub const RA8_PIN_PORT = common.RA8_PIN_PORT;
pub const RA8_PIN_PIN = common.RA8_PIN_PIN;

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
pub const Ra8BoardSwIrqCb = ?*const fn (?*anyopaque) void;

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

pub const ra8_board_cam_d0 = ceu_h.ra8_board_cam_d0;
pub const ra8_board_cam_d7 = ceu_h.ra8_board_cam_d7;
pub const ra8_board_cam_vsync = ceu_h.ra8_board_cam_vsync;
pub const ra8_board_cam_hsync = ceu_h.ra8_board_cam_hsync;
pub const ra8_board_cam_pclk = ceu_h.ra8_board_cam_pclk;
pub const ra8_board_cam_xclk = ceu_h.ra8_board_cam_xclk;
pub const ra8_board_cam_rst = ceu_h.ra8_board_cam_rst;
pub const ra8_board_camera_i2c_channel = ceu_h.ra8_board_camera_i2c_channel;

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
    rate_for: ?*const fn (?*anyopaque, FwClockModule, ?*u32) Ra8Err = null,
    set_gate: ?*const fn (?*anyopaque, FwClockModule, bool) Ra8Err = null,
    has_module: ?*const fn (?*anyopaque, FwClockModule, ?*bool) Ra8Err = null,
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
    get_caps: ?*const fn (?*anyopaque, ?*FwPwmCaps) Ra8Err = null,
    open: ?*const fn (?*anyopaque, FwPwmCh, u32, FwPwmPolarity) Ra8Err = null,
    close: ?*const fn (?*anyopaque, FwPwmCh) Ra8Err = null,
    start: ?*const fn (?*anyopaque, FwPwmCh) Ra8Err = null,
    stop: ?*const fn (?*anyopaque, FwPwmCh) Ra8Err = null,
    set_period: ?*const fn (?*anyopaque, FwPwmCh, u32) Ra8Err = null,
    set_duty: ?*const fn (?*anyopaque, FwPwmCh, FwPwmDuty) Ra8Err = null,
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
    get_caps: ?*const fn (?*anyopaque, ?*FwTimerCaps) Ra8Err = null,
    open: ?*const fn (?*anyopaque, FwTimerCh, FwTimerMode, u32) Ra8Err = null,
    close: ?*const fn (?*anyopaque, FwTimerCh) Ra8Err = null,
    start: ?*const fn (?*anyopaque, FwTimerCh) Ra8Err = null,
    stop: ?*const fn (?*anyopaque, FwTimerCh) Ra8Err = null,
    read: ?*const fn (?*anyopaque, FwTimerCh, ?*u32) Ra8Err = null,
    set_period: ?*const fn (?*anyopaque, FwTimerCh, u32) Ra8Err = null,
    capture_read: ?*const fn (?*anyopaque, FwTimerCh, ?*u32) Ra8Err = null,
    take_wrap: ?*const fn (?*anyopaque, FwTimerCh, ?*bool) Ra8Err = null,
};

pub const FwTimer = extern struct {
    iface: ?*const FwTimerIface = null,
    ctx: ?*anyopaque = null,
    caps: FwTimerCaps = .{},
    bound: bool = false,
};

// ---- fw_ov5640 -----------------------------------------------------------
pub const Ra8I2cBusOps = common.Ra8I2cBusOps;

pub const FwOv5640ReadFn = ?*const fn (?*anyopaque, u8, u16, ?[*]u8) Ra8Err;
pub const FwOv5640WriteFn = ?*const fn (?*anyopaque, u8, u16, u8) Ra8Err;
pub const FwOv5640DelayFn = ?*const fn (?*anyopaque, u32) void;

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

pub const Ra8CeuCaptureFormat = ceu_h.Ra8CeuCaptureFormat;
pub const ra8_ceu_fmt_image_capture = ceu_h.ra8_ceu_fmt_image_capture;
pub const ra8_ceu_fmt_data_synchronous = ceu_h.ra8_ceu_fmt_data_synchronous;
pub const ra8_ceu_fmt_data_enable = ceu_h.ra8_ceu_fmt_data_enable;
pub const Ra8CeuCaptureMode = ceu_h.Ra8CeuCaptureMode;
pub const ra8_ceu_capture_single = ceu_h.ra8_ceu_capture_single;
pub const ra8_ceu_capture_continuous = ceu_h.ra8_ceu_capture_continuous;
pub const Ra8CeuDataBus = ceu_h.Ra8CeuDataBus;
pub const ra8_ceu_bus_8_bit = ceu_h.ra8_ceu_bus_8_bit;
pub const ra8_ceu_bus_16_bit = ceu_h.ra8_ceu_bus_16_bit;
pub const Ra8CeuPolarity = ceu_h.Ra8CeuPolarity;
pub const ra8_ceu_pol_high_active = ceu_h.ra8_ceu_pol_high_active;
pub const ra8_ceu_pol_low_active = ceu_h.ra8_ceu_pol_low_active;
pub const Ra8CeuEdge = ceu_h.Ra8CeuEdge;
pub const ra8_ceu_edge_rising = ceu_h.ra8_ceu_edge_rising;
pub const ra8_ceu_edge_falling = ceu_h.ra8_ceu_edge_falling;
pub const Ra8CeuInputOrder = ceu_h.Ra8CeuInputOrder;
pub const ra8_ceu_input_cb0_y0_cr0_y1 = ceu_h.ra8_ceu_input_cb0_y0_cr0_y1;
pub const ra8_ceu_input_cr0_y0_cb0_y1 = ceu_h.ra8_ceu_input_cr0_y0_cb0_y1;
pub const ra8_ceu_input_y0_cb0_y1_cr0 = ceu_h.ra8_ceu_input_y0_cb0_y1_cr0;
pub const ra8_ceu_input_y0_cr0_y1_cb0 = ceu_h.ra8_ceu_input_y0_cr0_y1_cb0;
pub const Ra8CeuOutputFormat = ceu_h.Ra8CeuOutputFormat;
pub const ra8_ceu_output_ycbcr_420 = ceu_h.ra8_ceu_output_ycbcr_420;
pub const ra8_ceu_output_ycbcr_422 = ceu_h.ra8_ceu_output_ycbcr_422;
pub const Ra8CeuBurstMode = ceu_h.Ra8CeuBurstMode;
pub const ra8_ceu_burst_32 = ceu_h.ra8_ceu_burst_32;
pub const ra8_ceu_burst_64 = ceu_h.ra8_ceu_burst_64;
pub const ra8_ceu_burst_128 = ceu_h.ra8_ceu_burst_128;
pub const ra8_ceu_burst_256 = ceu_h.ra8_ceu_burst_256;
pub const Ra8CeuFieldSelect = ceu_h.Ra8CeuFieldSelect;
pub const ra8_ceu_field_immediate = ceu_h.ra8_ceu_field_immediate;
pub const ra8_ceu_field_top = ceu_h.ra8_ceu_field_top;
pub const ra8_ceu_field_bottom = ceu_h.ra8_ceu_field_bottom;
pub const Ra8CeuPlane = ceu_h.Ra8CeuPlane;
pub const ra8_ceu_plane_a = ceu_h.ra8_ceu_plane_a;
pub const ra8_ceu_plane_b = ceu_h.ra8_ceu_plane_b;

// ---- Zig board facade bindings (`ra8_board_ek_ra8d2`) -----------------
pub const board_glcdc_rgb565_pins = board.panel.glcdc_rgb565_pins.ptr;
pub const board_glcdc_rgb565_pin_count: usize = board.panel.glcdc_rgb565_pins.len;
pub const board_glcdc_rgb666_pins = board.panel.glcdc_rgb666_pins.ptr;
pub const board_glcdc_rgb666_pin_count: usize = board.panel.glcdc_rgb666_pins.len;
pub const board_glcdc_rgb888_pins = board.panel.glcdc_rgb888_pins.ptr;
pub const board_glcdc_rgb888_pin_count: usize = board.panel.glcdc_rgb888_pins.len;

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
pub const ra8_board_camera_xclk_start = ceu_h.ra8_board_camera_xclk_start;
pub const ra8_board_camera_select_parallel = ceu_h.ra8_board_camera_select_parallel;
pub const ra8_board_camera_route_parallel_pins = ceu_h.ra8_board_camera_route_parallel_pins;
pub const ra8_board_camera_reset = ceu_h.ra8_board_camera_reset;
pub fn ra8_board_camera_delay_ms(ctx: ?*anyopaque, ms: u32) void {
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

// ---- Zig fw_if_api.{clock,pwm,timer} bindings -------------------------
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

// ---- Zig fw_ov5640 bindings -------------------------------------------
pub fn fw_ov5640_bind_i2c(out_dev: ?*FwOv5640, out_ctx: ?*FwOv5640I2cCtx, ops: ?*const Ra8I2cBusOps, delay_ms: FwOv5640DelayFn) Ra8Err {
    return fw_ov5640.bindI2c(@ptrCast(out_dev), @ptrCast(out_ctx), @ptrCast(ops), delay_ms);
}
pub fn fw_ov5640_read_reg(dev: ?*FwOv5640, reg: u16, out_value: ?*u8) Ra8Err {
    return fw_ov5640.readReg(@ptrCast(dev), reg, out_value);
}
pub fn fw_ov5640_write_reg(dev: ?*FwOv5640, reg: u16, value: u8) Ra8Err {
    return fw_ov5640.writeReg(@ptrCast(dev), reg, value);
}
