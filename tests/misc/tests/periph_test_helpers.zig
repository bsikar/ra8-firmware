// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig peripheral test types and constants for `tests/misc/tests/ra8_{lvd,smbus,ssie,ulpt,riic,io_*,port_constants,npu_quant}*.zig`.

const err = @import("fw_core").err;
pub const Ra8Err = err.Err;

// ---- Error codes & host fake seams (re-exported from host_common_api) -----

// ---- Port & pin constants (fw_core ra8_port_constants) ----------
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

pub inline fn RA8_PIN(port: Ra8Port, pin: Ra8Pin) Ra8PortPin {
    return (@as(u16, port) << 8) | @as(u16, pin);
}

pub inline fn RA8_PIN_PORT(p: Ra8PortPin) Ra8Port {
    return @truncate((p >> 8) & 0xFF);
}

pub inline fn RA8_PIN_PIN(p: Ra8PortPin) Ra8Pin {
    return @truncate(p & 0xFF);
}

// ---- I2C / RIIC & bus ops (ra8_i2c, ra8_i2c_bus_ops, ra8_i2c_internal)
pub const Ra8I2cSpeed = u32;
pub const ra8_i2c_speed_standard: Ra8I2cSpeed = 100_000;
pub const ra8_i2c_speed_fast: Ra8I2cSpeed = 400_000;
pub const ra8_i2c_speed_fast_plus: Ra8I2cSpeed = 1_000_000;

pub const Ra8I2cCfg = extern struct {
    bus_hz: u32 = 0,
    pclkb_hz: u32 = 0,
};

pub const Ra8I2cErrMask = u8;
pub const ra8_i2c_err_none: Ra8I2cErrMask = 0x00;
pub const ra8_i2c_err_arb_lost: Ra8I2cErrMask = 0x01;
pub const ra8_i2c_err_nack: Ra8I2cErrMask = 0x02;
pub const ra8_i2c_err_timeout: Ra8I2cErrMask = 0x04;

pub const Ra8I2cBusOps = extern struct {
    write: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, bool) callconv(.c) Ra8Err = null,
    read: ?*const fn (?*anyopaque, u8, ?[*]u8, u32) callconv(.c) Ra8Err = null,
    transfer: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, ?[*]u8, u32) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8I2cPeripheralSlot = u8;
pub const ra8_i2c_peripheral_slot_0: Ra8I2cPeripheralSlot = 0;
pub const ra8_i2c_peripheral_slot_1: Ra8I2cPeripheralSlot = 1;
pub const ra8_i2c_peripheral_slot_2: Ra8I2cPeripheralSlot = 2;

pub const Ra8I2cPeripheralEvent = u8;
pub const ra8_i2c_peripheral_event_none: Ra8I2cPeripheralEvent = 0;
pub const ra8_i2c_peripheral_event_write: Ra8I2cPeripheralEvent = 1;
pub const ra8_i2c_peripheral_event_read: Ra8I2cPeripheralEvent = 2;
pub const ra8_i2c_peripheral_event_stop: Ra8I2cPeripheralEvent = 3;

pub const Ra8I2cPeripheralEventFn = ?*const fn (?*anyopaque, Ra8I2cPeripheralEvent) callconv(.c) void;

pub const Ra8I2cPeripheralCfg = extern struct {
    own_addr_7b: u8 = 0,
    slot: Ra8I2cPeripheralSlot = 0,
    general_call: bool = false,
    clock_stretch: bool = false,
    irq_enable: bool = false,
};

// ---- I3C / I3C_I2C (ra8_i3c, ra8_i3c_i2c) ------------------------------
pub const Ra8I3cMode = u8;
pub const ra8_i3c_mode_native: Ra8I3cMode = 0;
pub const ra8_i3c_mode_i2c: Ra8I3cMode = 1;

pub const Ra8I3cCfg = extern struct {
    mode: Ra8I3cMode = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const Ra8I3cI2cSpeed = u32;
pub const ra8_i3c_i2c_speed_standard: Ra8I3cI2cSpeed = 100_000;
pub const ra8_i3c_i2c_speed_fast: Ra8I3cI2cSpeed = 400_000;
pub const ra8_i3c_i2c_speed_fast_plus: Ra8I3cI2cSpeed = 1_000_000;

// ---- SPI / SCI_SPI & bus ops (ra8_spi, ra8_spi_bus_ops, ra8_sci_spi) -
pub const Ra8SpiMode = u8;
pub const ra8_spi_mode_0: Ra8SpiMode = 0;
pub const ra8_spi_mode_1: Ra8SpiMode = 1;
pub const ra8_spi_mode_2: Ra8SpiMode = 2;
pub const ra8_spi_mode_3: Ra8SpiMode = 3;

pub const Ra8SpiBitWidth = u8;
pub const ra8_spi_width_8: Ra8SpiBitWidth = 7;
pub const ra8_spi_width_16: Ra8SpiBitWidth = 15;
pub const ra8_spi_width_32: Ra8SpiBitWidth = 31;

pub const Ra8SpiCfg = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: Ra8SpiMode = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

pub const Ra8SpiBusOps = extern struct {
    xfer8: ?*const fn (?*anyopaque, u8, ?*u8) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8SciSpiCfg = extern struct {
    baud_hz: u32 = 0,
    pclk_hz: u32 = 0,
    mode: Ra8SpiMode = 0,
    lsb_first: bool = false,
};

// ---- ra8_io I2C / SPI bus handles (ra8_io_i2c_bus, ra8_io_spi_bus*) ----
pub const Ra8IoI2cBusIface = opaque {};
pub const Ra8IoI2cBus = extern struct {
    iface: ?*const Ra8IoI2cBusIface = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8IoSpiBusIface = opaque {};
pub const Ra8IoSpiBus = extern struct {
    iface: ?*const Ra8IoSpiBusIface = null,
    ctx: ?*anyopaque = null,
};

// ---- SMBus (ra8_smbus) ---------------------------------------------------
pub const Ra8SmbusLimits = u16;
pub const ra8_smbus_block_max: Ra8SmbusLimits = 255;
pub const ra8_smbus_frame_max: Ra8SmbusLimits = 258;
pub const ra8_smbus_alert_addr_7b: Ra8SmbusLimits = 0x0C;

pub const Ra8SmbusCfg = extern struct {
    bus: Ra8I2cBusOps = .{},
    pec_enabled: bool = false,
};

pub const Ra8SmbusAlertFn = ?*const fn (?*anyopaque, u8, u8) callconv(.c) void;

// ---- LVD / PVD (ra8_hal lvd) -----------------------------------------------
pub const Ra8LvdEdge = u8;
pub const ra8_lvd_edge_rise: Ra8LvdEdge = 0;
pub const ra8_lvd_edge_fall: Ra8LvdEdge = 1;
pub const ra8_lvd_edge_both: Ra8LvdEdge = 2;

pub const Ra8LvdIrqType = u8;
pub const ra8_lvd_irq_nmi: Ra8LvdIrqType = 0;
pub const ra8_lvd_irq_maskable: Ra8LvdIrqType = 1;

pub const Ra8LvdResponse = u8;
pub const ra8_lvd_response_none: Ra8LvdResponse = 0;
pub const ra8_lvd_response_interrupt: Ra8LvdResponse = 1;
pub const ra8_lvd_response_nmi: Ra8LvdResponse = 2;
pub const ra8_lvd_response_reset: Ra8LvdResponse = 3;
pub const ra8_lvd_response_reset_on_rise: Ra8LvdResponse = 4;

pub const Ra8LvdNegate = u8;
pub const ra8_lvd_negate_after_voltage: Ra8LvdNegate = 0;
pub const ra8_lvd_negate_after_assert: Ra8LvdNegate = 1;

pub const Ra8LvdHysteresis = u8;
pub const ra8_lvd_hysteresis_lvd: Ra8LvdHysteresis = 0;
pub const ra8_lvd_hysteresis_hvd: Ra8LvdHysteresis = 1;

pub const Ra8LvdPvdlvl = u8;
pub const ra8_lvd_pvdlvl_min: Ra8LvdPvdlvl = 0x03;
pub const ra8_lvd_pvdlvl_3_86v: Ra8LvdPvdlvl = 0x03;
pub const ra8_lvd_pvdlvl_3_14v: Ra8LvdPvdlvl = 0x04;
pub const ra8_lvd_pvdlvl_3_10v: Ra8LvdPvdlvl = 0x05;
pub const ra8_lvd_pvdlvl_3_08v: Ra8LvdPvdlvl = 0x06;
pub const ra8_lvd_pvdlvl_2_85v: Ra8LvdPvdlvl = 0x07;
pub const ra8_lvd_pvdlvl_2_83v: Ra8LvdPvdlvl = 0x08;
pub const ra8_lvd_pvdlvl_2_80v: Ra8LvdPvdlvl = 0x09;
pub const ra8_lvd_pvdlvl_2_62v: Ra8LvdPvdlvl = 0x0A;
pub const ra8_lvd_pvdlvl_2_33v: Ra8LvdPvdlvl = 0x0B;
pub const ra8_lvd_pvdlvl_1_90v: Ra8LvdPvdlvl = 0x0C;
pub const ra8_lvd_pvdlvl_1_86v: Ra8LvdPvdlvl = 0x0D;
pub const ra8_lvd_pvdlvl_1_74v: Ra8LvdPvdlvl = 0x0E;
pub const ra8_lvd_pvdlvl_1_71v: Ra8LvdPvdlvl = 0x0F;
pub const ra8_lvd_pvdlvl_max: Ra8LvdPvdlvl = 0x0F;

pub const Ra8LvdLocoDiv = u8;
pub const ra8_lvd_loco_div_2: Ra8LvdLocoDiv = 0;
pub const ra8_lvd_loco_div_4: Ra8LvdLocoDiv = 1;
pub const ra8_lvd_loco_div_8: Ra8LvdLocoDiv = 2;
pub const ra8_lvd_loco_div_16: Ra8LvdLocoDiv = 3;
pub const ra8_lvd_loco_div_max: Ra8LvdLocoDiv = 3;

pub const Ra8LvdChannel = u8;
pub const ra8_lvd_ch1: Ra8LvdChannel = 1;
pub const ra8_lvd_ch2: Ra8LvdChannel = 2;
pub const ra8_lvd_ch4: Ra8LvdChannel = 4;
pub const ra8_lvd_ch5: Ra8LvdChannel = 5;

pub const Ra8LvdCfg = extern struct {
    threshold: Ra8LvdPvdlvl = 0,
    edge: Ra8LvdEdge = 0,
    irq_type: Ra8LvdIrqType = 0,
    response: Ra8LvdResponse = 0,
    negate: Ra8LvdNegate = 0,
    hysteresis: Ra8LvdHysteresis = 0,
    filter_div: Ra8LvdLocoDiv = 0,
    filter_en: bool = false,
    irq_enable: bool = false,
    clear_status: bool = false,
};

pub const Ra8LvdStatus = extern struct {
    crossed: bool = false,
    above: bool = false,
};

pub const Ra8LvdEventFn = ?*const fn (?*anyopaque, Ra8LvdChannel) callconv(.c) void;

// ---- NPU quantisation (libs/hal/ra8_hal/inc/ra8_npu_quant) -------------------
pub const Ra8NpuQuantRange = i32;
pub const ra8_npu_quant_i8_min: Ra8NpuQuantRange = -128;
pub const ra8_npu_quant_i8_max: Ra8NpuQuantRange = 127;
pub const ra8_npu_quant_u8_min: Ra8NpuQuantRange = 0;
pub const ra8_npu_quant_u8_max: Ra8NpuQuantRange = 255;

// ---- Path hygiene (libs/core/if/inc/ra8_path) ---------------------------------
pub const Ra8PathLimits = u16;
pub const ra8_path_segment_cap_min: Ra8PathLimits = 2;
pub const ra8_path_cap: Ra8PathLimits = 512;

// ---- SSIE (ra8_hal ssie) ---------------------------------------------------
pub const Ra8SsieRole = u8;
pub const ra8_ssie_role_peripheral: Ra8SsieRole = 0;
pub const ra8_ssie_role_controller: Ra8SsieRole = 1;

pub const Ra8SsieFormat = u8;
pub const ra8_ssie_format_i2s: Ra8SsieFormat = 0;
pub const ra8_ssie_format_left_just: Ra8SsieFormat = 1;
pub const ra8_ssie_format_right_just: Ra8SsieFormat = 2;
pub const ra8_ssie_format_monaural: Ra8SsieFormat = 3;
pub const ra8_ssie_format_tdm_4: Ra8SsieFormat = 4;
pub const ra8_ssie_format_tdm_6: Ra8SsieFormat = 5;
pub const ra8_ssie_format_tdm_8: Ra8SsieFormat = 6;
pub const ra8_ssie_format_tdm: Ra8SsieFormat = 4;

pub const Ra8SsieDataWord = u8;
pub const ra8_ssie_dwl_8: Ra8SsieDataWord = 0;
pub const ra8_ssie_dwl_16: Ra8SsieDataWord = 1;
pub const ra8_ssie_dwl_18: Ra8SsieDataWord = 2;
pub const ra8_ssie_dwl_20: Ra8SsieDataWord = 3;
pub const ra8_ssie_dwl_22: Ra8SsieDataWord = 4;
pub const ra8_ssie_dwl_24: Ra8SsieDataWord = 5;
pub const ra8_ssie_dwl_32: Ra8SsieDataWord = 6;

pub const Ra8SsieSystemWord = u8;
pub const ra8_ssie_swl_8: Ra8SsieSystemWord = 0;
pub const ra8_ssie_swl_16: Ra8SsieSystemWord = 1;
pub const ra8_ssie_swl_24: Ra8SsieSystemWord = 2;
pub const ra8_ssie_swl_32: Ra8SsieSystemWord = 3;
pub const ra8_ssie_swl_48: Ra8SsieSystemWord = 4;
pub const ra8_ssie_swl_64: Ra8SsieSystemWord = 5;
pub const ra8_ssie_swl_128: Ra8SsieSystemWord = 6;
pub const ra8_ssie_swl_256: Ra8SsieSystemWord = 7;

pub const Ra8SsieBclkDiv = u8;
pub const ra8_ssie_bclk_div_1: Ra8SsieBclkDiv = 0x0;
pub const ra8_ssie_bclk_div_2: Ra8SsieBclkDiv = 0x1;
pub const ra8_ssie_bclk_div_4: Ra8SsieBclkDiv = 0x2;
pub const ra8_ssie_bclk_div_8: Ra8SsieBclkDiv = 0x3;
pub const ra8_ssie_bclk_div_16: Ra8SsieBclkDiv = 0x4;
pub const ra8_ssie_bclk_div_32: Ra8SsieBclkDiv = 0x5;
pub const ra8_ssie_bclk_div_64: Ra8SsieBclkDiv = 0x6;
pub const ra8_ssie_bclk_div_128: Ra8SsieBclkDiv = 0x7;
pub const ra8_ssie_bclk_div_6: Ra8SsieBclkDiv = 0x8;
pub const ra8_ssie_bclk_div_12: Ra8SsieBclkDiv = 0x9;
pub const ra8_ssie_bclk_div_24: Ra8SsieBclkDiv = 0xA;
pub const ra8_ssie_bclk_div_48: Ra8SsieBclkDiv = 0xB;
pub const ra8_ssie_bclk_div_96: Ra8SsieBclkDiv = 0xC;

pub const Ra8SsieDir = u8;
pub const ra8_ssie_dir_rx: Ra8SsieDir = 1;
pub const ra8_ssie_dir_tx: Ra8SsieDir = 2;
pub const ra8_ssie_dir_tx_rx: Ra8SsieDir = 3;

pub const Ra8SsieEvent = u8;
pub const ra8_ssie_evt_none: Ra8SsieEvent = 0x00;
pub const ra8_ssie_evt_idle: Ra8SsieEvent = 0x01;
pub const ra8_ssie_evt_tx_empty: Ra8SsieEvent = 0x02;
pub const ra8_ssie_evt_rx_full: Ra8SsieEvent = 0x04;
pub const ra8_ssie_evt_tx_under: Ra8SsieEvent = 0x08;
pub const ra8_ssie_evt_tx_over: Ra8SsieEvent = 0x10;
pub const ra8_ssie_evt_rx_under: Ra8SsieEvent = 0x20;
pub const ra8_ssie_evt_rx_over: Ra8SsieEvent = 0x40;
pub const ra8_ssie_evt_error: Ra8SsieEvent = 0x78;

pub const Ra8SsieTestConst = u16;
pub const ra8_ssie_test_ch0: Ra8SsieTestConst = 0;
pub const ra8_ssie_test_ch1: Ra8SsieTestConst = 1;
pub const ra8_ssie_test_ch_bad: Ra8SsieTestConst = 2;
pub const ra8_ssie_test_ch_way: Ra8SsieTestConst = 250;
pub const ra8_ssie_test_sample_a: Ra8SsieTestConst = 0xCAFE;
pub const ra8_ssie_test_sample_b: Ra8SsieTestConst = 0xBEEF;
pub const ra8_ssie_test_dma_tx: Ra8SsieTestConst = 3;
pub const ra8_ssie_test_dma_rx: Ra8SsieTestConst = 4;
pub const ra8_ssie_test_dma_bad: Ra8SsieTestConst = 100;

pub const Ra8SsieTestStatus = u32;
pub const ra8_ssie_test_ssifsr_demo: Ra8SsieTestStatus = (0x0A << 24) | (0x05 << 8) | 0x00010001;
pub const ra8_ssie_test_ssisr_err: Ra8SsieTestStatus = 0x04000000 | 0x10000000;

pub const Ra8SsieCfg = extern struct {
    role: Ra8SsieRole = 0,
    format: Ra8SsieFormat = 0,
    data_word: Ra8SsieDataWord = 0,
    system_word: Ra8SsieSystemWord = 0,
    bclk_div: Ra8SsieBclkDiv = 0,
    use_gpt_clk: bool = false,
    long_frame: bool = false,
    bckp_rising: bool = false,
    lrckp_low: bool = false,
    spdp_high: bool = false,
    byte_swap: bool = false,
    lr_continue: bool = false,
    bck_idle_stop: bool = false,
    enable_aucke: bool = false,
    tx_threshold: u8 = 0,
    rx_threshold: u8 = 0,
};

pub const Ra8SsieStatus = extern struct {
    ssisr: u32 = 0,
    ssifsr: u32 = 0,
    rx_count: u8 = 0,
    tx_count: u8 = 0,
    rx_full: bool = false,
    tx_empty: bool = false,
    idle: bool = false,
    @"error": bool = false,
    events: u8 = 0,
};

pub const Ra8SsieDmaCfg = extern struct {
    tx_dma_channel: u8 = 0,
    rx_dma_channel: u8 = 0,
    tx_buffer: ?[*]u32 = null,
    rx_buffer: ?[*]u32 = null,
    tx_samples: u16 = 0,
    rx_samples: u16 = 0,
};

pub const Ra8SsieEventFn = ?*const fn (?*anyopaque, u8, u8, u32) callconv(.c) void;

// ---- ULPT (libs/hal/ra8_hal/inc/ra8_ulpt) ------------------------------------
pub const Ra8UlptEventFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;
