//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for peripheral/utility tests in
//! `misc_part2`: `ra8_io_i2c_bus`, `ra8_io_spi_bus`, `ra8_lvd`, `ra8_mpc`,
//! `fw_net_urlguard`, `ra8_npu_quant`, `ra8_path`, `ra8_port_constants`,
//! `ra8_i2c` (RIIC peripheral), `ra8_i3c`, `ra8_spi`, `ra8_sci_spi`,
//! `ra8_smbus`, `ra8_ssie`, and `ra8_ulpt`.

const std = @import("std");
const common = @import("host_common_api");
const fw_net_policy = @import("fw_net_policy");

// ---- Error codes & host fake seams (re-exported from host_common_api) -----
pub const Ra8Err = common.Ra8Err;
pub const k_ra8_ok = common.k_ra8_ok;
pub const k_ra8_err_no_mem = common.k_ra8_err_no_mem;
pub const k_ra8_err_invalid_arg = common.k_ra8_err_invalid_arg;
pub const k_ra8_err_invalid_state = common.k_ra8_err_invalid_state;
pub const k_ra8_err_invalid_size = common.k_ra8_err_invalid_size;
pub const k_ra8_err_not_found = common.k_ra8_err_not_found;
pub const k_ra8_err_not_supported = common.k_ra8_err_not_supported;
pub const k_ra8_err_busy = common.k_ra8_err_busy;
pub const k_ra8_err_not_initialized = common.k_ra8_err_not_initialized;
pub const k_ra8_err_hw_timeout = common.k_ra8_err_hw_timeout;
pub const k_ra8_err_gpio_invalid_port = common.k_ra8_err_gpio_invalid_port;
pub const k_ra8_err_gpio_invalid_pin = common.k_ra8_err_gpio_invalid_pin;
pub const k_ra8_err_crc_mismatch = common.k_ra8_err_crc_mismatch;
pub const k_ra8_err_null_ptr = common.k_ra8_err_null_ptr;

pub const ra8_fake_mmap_reset = common.ra8_fake_mmap_reset;
pub const ra8_fake_mmio_reset = common.ra8_fake_mmio_reset;
pub const ra8_fake_mmio_fail_wait = common.ra8_fake_mmio_fail_wait;
pub const ra8_mstp_init = common.ra8_mstp_init;

// ---- Port & pin constants (libs/core/fw_core/inc/ra8_port_constants.h) ----------
pub const Ra8Port = u8;
pub const k_ra8_port_0: Ra8Port = 0;
pub const k_ra8_port_1: Ra8Port = 1;
pub const k_ra8_port_2: Ra8Port = 2;
pub const k_ra8_port_3: Ra8Port = 3;
pub const k_ra8_port_4: Ra8Port = 4;
pub const k_ra8_port_5: Ra8Port = 5;
pub const k_ra8_port_6: Ra8Port = 6;
pub const k_ra8_port_7: Ra8Port = 7;
pub const k_ra8_port_8: Ra8Port = 8;
pub const k_ra8_port_9: Ra8Port = 9;
pub const k_ra8_port_10: Ra8Port = 10;
pub const k_ra8_port_11: Ra8Port = 11;
pub const k_ra8_port_12: Ra8Port = 12;
pub const k_ra8_port_13: Ra8Port = 13;
pub const k_ra8_port_14: Ra8Port = 14;
pub const k_ra8_port_count: Ra8Port = 15;
pub const k_ra8_port_max: Ra8Port = 14;

pub const Ra8Pin = u8;
pub const k_ra8_pin_0: Ra8Pin = 0;
pub const k_ra8_pin_1: Ra8Pin = 1;
pub const k_ra8_pin_2: Ra8Pin = 2;
pub const k_ra8_pin_3: Ra8Pin = 3;
pub const k_ra8_pin_4: Ra8Pin = 4;
pub const k_ra8_pin_5: Ra8Pin = 5;
pub const k_ra8_pin_6: Ra8Pin = 6;
pub const k_ra8_pin_7: Ra8Pin = 7;
pub const k_ra8_pin_8: Ra8Pin = 8;
pub const k_ra8_pin_9: Ra8Pin = 9;
pub const k_ra8_pin_10: Ra8Pin = 10;
pub const k_ra8_pin_11: Ra8Pin = 11;
pub const k_ra8_pin_12: Ra8Pin = 12;
pub const k_ra8_pin_13: Ra8Pin = 13;
pub const k_ra8_pin_14: Ra8Pin = 14;
pub const k_ra8_pin_15: Ra8Pin = 15;
pub const k_ra8_pin_count: Ra8Pin = 16;
pub const k_ra8_pin_max: Ra8Pin = 15;

pub const Ra8PortPin = u16;
pub const k_ra8_pin_none: Ra8PortPin = 0xFFFF;
pub const k_ra8_pin_led1: Ra8PortPin = 0x0600;
pub const k_ra8_pin_led2: Ra8PortPin = 0x0303;
pub const k_ra8_pin_led3: Ra8PortPin = 0x0A07;
pub const k_ra8_pin_lcd_reset_l: Ra8PortPin = 0x0606;
pub const k_ra8_pin_lcd_blen: Ra8PortPin = 0x050E;

pub inline fn RA8_PIN(port: Ra8Port, pin: Ra8Pin) Ra8PortPin {
    return (@as(u16, port) << 8) | @as(u16, pin);
}

pub inline fn RA8_PIN_PORT(p: Ra8PortPin) Ra8Port {
    return @truncate((p >> 8) & 0xFF);
}

pub inline fn RA8_PIN_PIN(p: Ra8PortPin) Ra8Pin {
    return @truncate(p & 0xFF);
}

// ---- I2C / RIIC & bus ops (ra8_i2c.h, ra8_i2c_bus_ops.h, ra8_i2c_internal.h)
pub const Ra8I2cSpeed = u32;
pub const k_ra8_i2c_speed_standard: Ra8I2cSpeed = 100_000;
pub const k_ra8_i2c_speed_fast: Ra8I2cSpeed = 400_000;
pub const k_ra8_i2c_speed_fast_plus: Ra8I2cSpeed = 1_000_000;

pub const Ra8I2cCfg = extern struct {
    bus_hz: u32 = 0,
    pclkb_hz: u32 = 0,
};

pub const Ra8I2cErrMask = u8;
pub const k_ra8_i2c_err_none: Ra8I2cErrMask = 0x00;
pub const k_ra8_i2c_err_arb_lost: Ra8I2cErrMask = 0x01;
pub const k_ra8_i2c_err_nack: Ra8I2cErrMask = 0x02;
pub const k_ra8_i2c_err_timeout: Ra8I2cErrMask = 0x04;

pub const Ra8I2cBusOps = extern struct {
    write: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, bool) callconv(.c) Ra8Err = null,
    read: ?*const fn (?*anyopaque, u8, ?[*]u8, u32) callconv(.c) Ra8Err = null,
    transfer: ?*const fn (?*anyopaque, u8, ?[*]const u8, u32, ?[*]u8, u32) callconv(.c) Ra8Err = null,
    ctx: ?*anyopaque = null,
};

pub const Ra8I2cPeripheralSlot = u8;
pub const k_ra8_i2c_peripheral_slot_0: Ra8I2cPeripheralSlot = 0;
pub const k_ra8_i2c_peripheral_slot_1: Ra8I2cPeripheralSlot = 1;
pub const k_ra8_i2c_peripheral_slot_2: Ra8I2cPeripheralSlot = 2;

pub const Ra8I2cPeripheralEvent = u8;
pub const k_ra8_i2c_peripheral_event_none: Ra8I2cPeripheralEvent = 0;
pub const k_ra8_i2c_peripheral_event_write: Ra8I2cPeripheralEvent = 1;
pub const k_ra8_i2c_peripheral_event_read: Ra8I2cPeripheralEvent = 2;
pub const k_ra8_i2c_peripheral_event_stop: Ra8I2cPeripheralEvent = 3;

pub const Ra8I2cPeripheralEventFn = ?*const fn (?*anyopaque, Ra8I2cPeripheralEvent) callconv(.c) void;

pub const Ra8I2cPeripheralCfg = extern struct {
    own_addr_7b: u8 = 0,
    slot: Ra8I2cPeripheralSlot = 0,
    general_call: bool = false,
    clock_stretch: bool = false,
    irq_enable: bool = false,
};

pub extern fn ra8_i2c_init(channel: u8, cfg: ?*const Ra8I2cCfg) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_init(channel: u8, cfg: ?*const Ra8I2cPeripheralCfg) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_poll(channel: u8, out_event: ?*Ra8I2cPeripheralEvent) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_receive(channel: u8, buf: ?[*]u8, capacity: u32, out_received: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_transmit(channel: u8, data: ?[*]const u8, len: u32, out_sent: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_attach_handler(channel: u8, fn_ptr: Ra8I2cPeripheralEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_i2c_peripheral_dispatch(channel: u8) callconv(.c) void;

pub extern fn priv_ra8_i2c_internal_peripheral_poll_done(icsr1: u8, icsr2: u8) callconv(.c) bool;
pub extern fn priv_ra8_i2c_internal_peripheral_rx_continue(icsr2: u8, received: u32, capacity: u32) callconv(.c) bool;
pub extern fn priv_ra8_i2c_internal_peripheral_tx_done(icsr2: u8) callconv(.c) bool;
pub extern fn priv_ra8_i2c_internal_peripheral_tx_continue(icsr2: u8, sent: u32, len: u32) callconv(.c) bool;

// ---- I3C / I3C_I2C (ra8_i3c.h, ra8_i3c_i2c.h) ------------------------------
pub const Ra8I3cMode = u8;
pub const k_ra8_i3c_mode_native: Ra8I3cMode = 0;
pub const k_ra8_i3c_mode_i2c: Ra8I3cMode = 1;

pub const Ra8I3cCfg = extern struct {
    mode: Ra8I3cMode = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const Ra8I3cI2cSpeed = u32;
pub const k_ra8_i3c_i2c_speed_standard: Ra8I3cI2cSpeed = 100_000;
pub const k_ra8_i3c_i2c_speed_fast: Ra8I3cI2cSpeed = 400_000;
pub const k_ra8_i3c_i2c_speed_fast_plus: Ra8I3cI2cSpeed = 1_000_000;

pub extern fn ra8_i3c_init(channel: u8, cfg: ?*const Ra8I3cCfg) callconv(.c) Ra8Err;
pub extern fn ra8_i3c_deinit(channel: u8) callconv(.c) Ra8Err;

// ---- SPI / SCI_SPI & bus ops (ra8_spi.h, ra8_spi_bus_ops.h, ra8_sci_spi.h) -
pub const Ra8SpiMode = u8;
pub const k_ra8_spi_mode_0: Ra8SpiMode = 0;
pub const k_ra8_spi_mode_1: Ra8SpiMode = 1;
pub const k_ra8_spi_mode_2: Ra8SpiMode = 2;
pub const k_ra8_spi_mode_3: Ra8SpiMode = 3;

pub const Ra8SpiBitWidth = u8;
pub const k_ra8_spi_width_8: Ra8SpiBitWidth = 7;
pub const k_ra8_spi_width_16: Ra8SpiBitWidth = 15;
pub const k_ra8_spi_width_32: Ra8SpiBitWidth = 31;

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

pub extern fn ra8_spi_init(channel: u8, cfg: ?*const Ra8SpiCfg) callconv(.c) Ra8Err;
pub extern fn ra8_spi_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_sci_spi_init(channel: u8, cfg: ?*const Ra8SciSpiCfg) callconv(.c) Ra8Err;
pub extern fn ra8_sci_spi_deinit(channel: u8) callconv(.c) Ra8Err;

// ---- ra8_io I2C / SPI bus handles (ra8_io_i2c_bus.h, ra8_io_spi_bus*.h) ----
pub const Ra8IoI2cBusIface = opaque {};
pub const Ra8IoI2cBus = extern struct {
    iface: ?*const Ra8IoI2cBusIface = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_io_i2c_bus_write(bus: ?*const Ra8IoI2cBus, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) callconv(.c) Ra8Err;
pub extern fn ra8_io_i2c_bus_read(bus: ?*const Ra8IoI2cBus, addr: u8, data: ?[*]u8, len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_io_i2c_bus_transfer(bus: ?*const Ra8IoI2cBus, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) callconv(.c) Ra8Err;
pub extern fn ra8_io_i2c_bus_as_ops(bus: ?*const Ra8IoI2cBus, out: ?*Ra8I2cBusOps) callconv(.c) Ra8Err;
pub extern fn ra8_io_i2c_bus_bind_riic(bus: ?*Ra8IoI2cBus, channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_io_i2c_bus_bind_i3c(bus: ?*Ra8IoI2cBus, channel: u8) callconv(.c) Ra8Err;

pub const Ra8IoSpiBusIface = opaque {};
pub const Ra8IoSpiBus = extern struct {
    iface: ?*const Ra8IoSpiBusIface = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_io_spi_bus_xfer8(bus: ?*const Ra8IoSpiBus, tx: u8, rx: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_io_spi_bus_write_read(bus: ?*const Ra8IoSpiBus, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, width: Ra8SpiBitWidth) callconv(.c) Ra8Err;
pub extern fn ra8_io_spi_bus_set_clock(bus: ?*const Ra8IoSpiBus, baud_hz: u32, pclk_hz: u32) callconv(.c) Ra8Err;
pub extern fn ra8_io_spi_bus_as_ops(bus: ?*const Ra8IoSpiBus, out: ?*Ra8SpiBusOps) callconv(.c) Ra8Err;
pub extern fn ra8_io_spi_bus_bind_spi_b(bus: ?*Ra8IoSpiBus, channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_io_spi_bus_bind_sci_spi(bus: ?*Ra8IoSpiBus, channel: u8) callconv(.c) Ra8Err;

// ---- SMBus (ra8_smbus.h) ---------------------------------------------------
pub const Ra8SmbusLimits = u16;
pub const k_ra8_smbus_block_max: Ra8SmbusLimits = 255;
pub const k_ra8_smbus_frame_max: Ra8SmbusLimits = 258;
pub const k_ra8_smbus_alert_addr_7b: Ra8SmbusLimits = 0x0C;

pub const Ra8SmbusCfg = extern struct {
    bus: Ra8I2cBusOps = .{},
    pec_enabled: bool = false,
};

pub const Ra8SmbusAlertFn = ?*const fn (?*anyopaque, u8, u8) callconv(.c) void;

pub extern fn ra8_smbus_init(cfg: ?*const Ra8SmbusCfg) callconv(.c) Ra8Err;
pub extern fn ra8_smbus_deinit() callconv(.c) Ra8Err;
pub extern fn ra8_smbus_send_byte(target_7b: u8, data: u8) callconv(.c) Ra8Err;
pub extern fn ra8_smbus_receive_byte(target_7b: u8, out_data: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_smbus_write_byte_data(target_7b: u8, cmd: u8, data: u8) callconv(.c) Ra8Err;
pub extern fn ra8_smbus_read_byte_data(target_7b: u8, cmd: u8, out_data: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_smbus_block_write(target_7b: u8, cmd: u8, data: ?[*]const u8, len: u8) callconv(.c) Ra8Err;
pub extern fn ra8_smbus_block_read(target_7b: u8, cmd: u8, buf: ?[*]u8, cap: u8, out_len: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_smbus_alert_register_callback(fn_ptr: Ra8SmbusAlertFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_smbus_alert_dispatch() callconv(.c) Ra8Err;
pub extern fn ra8_smbus_pec(data: ?[*]const u8, len: u32) callconv(.c) u8;

// ---- LVD / PVD (ra8_lvd_types.h, ra8_lvd_api.h) ----------------------------
pub const Ra8LvdEdge = u8;
pub const k_ra8_lvd_edge_rise: Ra8LvdEdge = 0;
pub const k_ra8_lvd_edge_fall: Ra8LvdEdge = 1;
pub const k_ra8_lvd_edge_both: Ra8LvdEdge = 2;

pub const Ra8LvdIrqType = u8;
pub const k_ra8_lvd_irq_nmi: Ra8LvdIrqType = 0;
pub const k_ra8_lvd_irq_maskable: Ra8LvdIrqType = 1;

pub const Ra8LvdResponse = u8;
pub const k_ra8_lvd_response_none: Ra8LvdResponse = 0;
pub const k_ra8_lvd_response_interrupt: Ra8LvdResponse = 1;
pub const k_ra8_lvd_response_nmi: Ra8LvdResponse = 2;
pub const k_ra8_lvd_response_reset: Ra8LvdResponse = 3;
pub const k_ra8_lvd_response_reset_on_rise: Ra8LvdResponse = 4;

pub const Ra8LvdNegate = u8;
pub const k_ra8_lvd_negate_after_voltage: Ra8LvdNegate = 0;
pub const k_ra8_lvd_negate_after_assert: Ra8LvdNegate = 1;

pub const Ra8LvdHysteresis = u8;
pub const k_ra8_lvd_hysteresis_lvd: Ra8LvdHysteresis = 0;
pub const k_ra8_lvd_hysteresis_hvd: Ra8LvdHysteresis = 1;

pub const Ra8LvdPvdlvl = u8;
pub const k_ra8_lvd_pvdlvl_min: Ra8LvdPvdlvl = 0x03;
pub const k_ra8_lvd_pvdlvl_3_86v: Ra8LvdPvdlvl = 0x03;
pub const k_ra8_lvd_pvdlvl_3_14v: Ra8LvdPvdlvl = 0x04;
pub const k_ra8_lvd_pvdlvl_3_10v: Ra8LvdPvdlvl = 0x05;
pub const k_ra8_lvd_pvdlvl_3_08v: Ra8LvdPvdlvl = 0x06;
pub const k_ra8_lvd_pvdlvl_2_85v: Ra8LvdPvdlvl = 0x07;
pub const k_ra8_lvd_pvdlvl_2_83v: Ra8LvdPvdlvl = 0x08;
pub const k_ra8_lvd_pvdlvl_2_80v: Ra8LvdPvdlvl = 0x09;
pub const k_ra8_lvd_pvdlvl_2_62v: Ra8LvdPvdlvl = 0x0A;
pub const k_ra8_lvd_pvdlvl_2_33v: Ra8LvdPvdlvl = 0x0B;
pub const k_ra8_lvd_pvdlvl_1_90v: Ra8LvdPvdlvl = 0x0C;
pub const k_ra8_lvd_pvdlvl_1_86v: Ra8LvdPvdlvl = 0x0D;
pub const k_ra8_lvd_pvdlvl_1_74v: Ra8LvdPvdlvl = 0x0E;
pub const k_ra8_lvd_pvdlvl_1_71v: Ra8LvdPvdlvl = 0x0F;
pub const k_ra8_lvd_pvdlvl_max: Ra8LvdPvdlvl = 0x0F;

pub const Ra8LvdLocoDiv = u8;
pub const k_ra8_lvd_loco_div_2: Ra8LvdLocoDiv = 0;
pub const k_ra8_lvd_loco_div_4: Ra8LvdLocoDiv = 1;
pub const k_ra8_lvd_loco_div_8: Ra8LvdLocoDiv = 2;
pub const k_ra8_lvd_loco_div_16: Ra8LvdLocoDiv = 3;
pub const k_ra8_lvd_loco_div_max: Ra8LvdLocoDiv = 3;

pub const Ra8LvdChannel = u8;
pub const k_ra8_lvd_ch1: Ra8LvdChannel = 1;
pub const k_ra8_lvd_ch2: Ra8LvdChannel = 2;
pub const k_ra8_lvd_ch4: Ra8LvdChannel = 4;
pub const k_ra8_lvd_ch5: Ra8LvdChannel = 5;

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

pub extern fn ra8_lvd_channel_init(channel: Ra8LvdChannel, cfg: ?*const Ra8LvdCfg) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_channel_deinit(channel: Ra8LvdChannel) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_set_threshold(channel: Ra8LvdChannel, threshold: Ra8LvdPvdlvl) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_enable_irq(channel: Ra8LvdChannel) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_disable_irq(channel: Ra8LvdChannel) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_enable_reset(channel: Ra8LvdChannel) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_disable_reset(channel: Ra8LvdChannel) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_enable_cmpe(channel: Ra8LvdChannel) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_disable_cmpe(channel: Ra8LvdChannel) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_set_filter(channel: Ra8LvdChannel, filter_div: Ra8LvdLocoDiv, filter_en: bool) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_set_hysteresis_mode(channel: Ra8LvdChannel, hyst: Ra8LvdHysteresis) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_set_negate_mode(channel: Ra8LvdChannel, negate: Ra8LvdNegate) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_set_irq_edge(channel: Ra8LvdChannel, edge: Ra8LvdEdge) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_set_irq_kind(channel: Ra8LvdChannel, kind: Ra8LvdIrqType) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_set_security(mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_unlock_n_channels() callconv(.c) Ra8Err;
pub extern fn ra8_lvd_relock_n_channels() callconv(.c) Ra8Err;
pub extern fn ra8_lvd_get_status(channel: Ra8LvdChannel, out: ?*Ra8LvdStatus) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_clear_status(channel: Ra8LvdChannel) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_enable_elc_event(channel: Ra8LvdChannel) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_disable_elc_event(channel: Ra8LvdChannel) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_configure_for_standby(channel: Ra8LvdChannel) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_cancel_deep_standby_path() callconv(.c) Ra8Err;
pub extern fn ra8_lvd_filter_delay_us(div: Ra8LvdLocoDiv, loco_hz: u32) callconv(.c) u32;
pub extern fn ra8_lvd_attach_handler(fn_ptr: Ra8LvdEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_attach_channel_handler(channel: Ra8LvdChannel, fn_ptr: Ra8LvdEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_lvd_dispatch(channel: Ra8LvdChannel) callconv(.c) void;

// ---- URL guard (fw_net_policy) --------------------------------------------------
pub const FwNetUrlguardLimits = u16;
pub const k_ra8_net_urlguard_host_cap: FwNetUrlguardLimits = fw_net_policy.limits.host_cap;

pub const Ra8NetAddrClass = u8;
pub const k_ra8_net_addr_public: Ra8NetAddrClass = @backingInt(fw_net_policy.AddrClass.public);
pub const k_ra8_net_addr_loopback: Ra8NetAddrClass = @backingInt(fw_net_policy.AddrClass.loopback);
pub const k_ra8_net_addr_private: Ra8NetAddrClass = @backingInt(fw_net_policy.AddrClass.private);
pub const k_ra8_net_addr_linklocal: Ra8NetAddrClass = @backingInt(fw_net_policy.AddrClass.linklocal);
pub const k_ra8_net_addr_unknown: Ra8NetAddrClass = @backingInt(fw_net_policy.AddrClass.unknown);

pub fn fw_net_urlguard_scheme_allowed(url: ?[*:0]const u8) bool {
    const text = url orelse return false;
    return fw_net_policy.schemeAllowed(std.mem.span(text));
}

pub fn fw_net_urlguard_classify_ip(ip: ?[*:0]const u8) Ra8NetAddrClass {
    const text = ip orelse return k_ra8_net_addr_unknown;
    return @backingInt(fw_net_policy.classifyIp(std.mem.span(text)));
}

pub fn fw_net_urlguard_addr_fetchable(cls: Ra8NetAddrClass, allow_private: bool) bool {
    return fw_net_policy.addrFetchableRaw(cls, allow_private);
}

pub fn fw_net_urlguard_size_exceeds(have: u64, add: u64, cap: u64) bool {
    return fw_net_policy.sizeExceeds(have, add, cap);
}

pub fn fw_net_urlguard_host(url: ?[*:0]const u8, out: ?[*]u8, cap: usize) Ra8Err {
    const buffer = out orelse return fw_net_policy.err.invalid_arg;
    if (cap == 0) return fw_net_policy.err.invalid_arg;
    buffer[0] = 0;
    const text = url orelse return fw_net_policy.err.invalid_arg;
    return fw_net_policy.copyHost(std.mem.span(text), buffer[0..cap]);
}

pub fn fw_net_urlguard_path(url: ?[*:0]const u8, out: ?[*]u8, cap: usize) Ra8Err {
    const buffer = out orelse return fw_net_policy.err.invalid_arg;
    if (cap == 0) return fw_net_policy.err.invalid_arg;
    buffer[0] = 0;
    const text = url orelse return fw_net_policy.err.invalid_arg;
    return fw_net_policy.copyPath(std.mem.span(text), buffer[0..cap]);
}

// ---- NPU quantisation (libs/hal/ra8_hal/inc/ra8_npu_quant.h) -------------------
pub const Ra8NpuQuantRange = i32;
pub const k_ra8_npu_quant_i8_min: Ra8NpuQuantRange = -128;
pub const k_ra8_npu_quant_i8_max: Ra8NpuQuantRange = 127;
pub const k_ra8_npu_quant_u8_min: Ra8NpuQuantRange = 0;
pub const k_ra8_npu_quant_u8_max: Ra8NpuQuantRange = 255;

pub extern fn ra8_npu_quantize_i8(in: ?[*]const f32, out: ?[*]i8, count: usize, scale: f32, zero_point: i32) callconv(.c) Ra8Err;
pub extern fn ra8_npu_dequantize_i8(in: ?[*]const i8, out: ?[*]f32, count: usize, scale: f32, zero_point: i32) callconv(.c) Ra8Err;
pub extern fn ra8_npu_quantize_u8(in: ?[*]const f32, out: ?[*]u8, count: usize, scale: f32, zero_point: i32) callconv(.c) Ra8Err;
pub extern fn ra8_npu_dequantize_u8(in: ?[*]const u8, out: ?[*]f32, count: usize, scale: f32, zero_point: i32) callconv(.c) Ra8Err;

// ---- Path hygiene (libs/core/if/inc/ra8_path.h) ---------------------------------
pub const Ra8PathLimits = u16;
pub const k_ra8_path_segment_cap_min: Ra8PathLimits = 2;
pub const k_ra8_path_cap: Ra8PathLimits = 512;

pub extern fn ra8_path_sanitize_segment(raw: ?[*:0]const u8, out: ?[*]u8, cap: usize, out_verbatim: ?*bool) callconv(.c) Ra8Err;
pub extern fn ra8_path_join_under(parent: ?[*:0]const u8, seg: ?[*:0]const u8, out: ?[*]u8, cap: usize) callconv(.c) Ra8Err;
pub extern fn ra8_path_contained(parent: ?[*:0]const u8, candidate: ?[*:0]const u8, out_contained: ?*bool) callconv(.c) Ra8Err;

// ---- SSIE (libs/hal/ra8_hal/inc/ra8_ssie.h, tests/support/inc/ssie_test_util.h)
pub const Ra8SsieRole = u8;
pub const k_ra8_ssie_role_peripheral: Ra8SsieRole = 0;
pub const k_ra8_ssie_role_controller: Ra8SsieRole = 1;

pub const Ra8SsieFormat = u8;
pub const k_ra8_ssie_format_i2s: Ra8SsieFormat = 0;
pub const k_ra8_ssie_format_left_just: Ra8SsieFormat = 1;
pub const k_ra8_ssie_format_right_just: Ra8SsieFormat = 2;
pub const k_ra8_ssie_format_monaural: Ra8SsieFormat = 3;
pub const k_ra8_ssie_format_tdm_4: Ra8SsieFormat = 4;
pub const k_ra8_ssie_format_tdm_6: Ra8SsieFormat = 5;
pub const k_ra8_ssie_format_tdm_8: Ra8SsieFormat = 6;
pub const k_ra8_ssie_format_tdm: Ra8SsieFormat = 4;

pub const Ra8SsieDataWord = u8;
pub const k_ra8_ssie_dwl_8: Ra8SsieDataWord = 0;
pub const k_ra8_ssie_dwl_16: Ra8SsieDataWord = 1;
pub const k_ra8_ssie_dwl_18: Ra8SsieDataWord = 2;
pub const k_ra8_ssie_dwl_20: Ra8SsieDataWord = 3;
pub const k_ra8_ssie_dwl_22: Ra8SsieDataWord = 4;
pub const k_ra8_ssie_dwl_24: Ra8SsieDataWord = 5;
pub const k_ra8_ssie_dwl_32: Ra8SsieDataWord = 6;

pub const Ra8SsieSystemWord = u8;
pub const k_ra8_ssie_swl_8: Ra8SsieSystemWord = 0;
pub const k_ra8_ssie_swl_16: Ra8SsieSystemWord = 1;
pub const k_ra8_ssie_swl_24: Ra8SsieSystemWord = 2;
pub const k_ra8_ssie_swl_32: Ra8SsieSystemWord = 3;
pub const k_ra8_ssie_swl_48: Ra8SsieSystemWord = 4;
pub const k_ra8_ssie_swl_64: Ra8SsieSystemWord = 5;
pub const k_ra8_ssie_swl_128: Ra8SsieSystemWord = 6;
pub const k_ra8_ssie_swl_256: Ra8SsieSystemWord = 7;

pub const Ra8SsieBclkDiv = u8;
pub const k_ra8_ssie_bclk_div_1: Ra8SsieBclkDiv = 0x0;
pub const k_ra8_ssie_bclk_div_2: Ra8SsieBclkDiv = 0x1;
pub const k_ra8_ssie_bclk_div_4: Ra8SsieBclkDiv = 0x2;
pub const k_ra8_ssie_bclk_div_8: Ra8SsieBclkDiv = 0x3;
pub const k_ra8_ssie_bclk_div_16: Ra8SsieBclkDiv = 0x4;
pub const k_ra8_ssie_bclk_div_32: Ra8SsieBclkDiv = 0x5;
pub const k_ra8_ssie_bclk_div_64: Ra8SsieBclkDiv = 0x6;
pub const k_ra8_ssie_bclk_div_128: Ra8SsieBclkDiv = 0x7;
pub const k_ra8_ssie_bclk_div_6: Ra8SsieBclkDiv = 0x8;
pub const k_ra8_ssie_bclk_div_12: Ra8SsieBclkDiv = 0x9;
pub const k_ra8_ssie_bclk_div_24: Ra8SsieBclkDiv = 0xA;
pub const k_ra8_ssie_bclk_div_48: Ra8SsieBclkDiv = 0xB;
pub const k_ra8_ssie_bclk_div_96: Ra8SsieBclkDiv = 0xC;

pub const Ra8SsieDir = u8;
pub const k_ra8_ssie_dir_rx: Ra8SsieDir = 1;
pub const k_ra8_ssie_dir_tx: Ra8SsieDir = 2;
pub const k_ra8_ssie_dir_tx_rx: Ra8SsieDir = 3;

pub const Ra8SsieEvent = u8;
pub const k_ra8_ssie_evt_none: Ra8SsieEvent = 0x00;
pub const k_ra8_ssie_evt_idle: Ra8SsieEvent = 0x01;
pub const k_ra8_ssie_evt_tx_empty: Ra8SsieEvent = 0x02;
pub const k_ra8_ssie_evt_rx_full: Ra8SsieEvent = 0x04;
pub const k_ra8_ssie_evt_tx_under: Ra8SsieEvent = 0x08;
pub const k_ra8_ssie_evt_tx_over: Ra8SsieEvent = 0x10;
pub const k_ra8_ssie_evt_rx_under: Ra8SsieEvent = 0x20;
pub const k_ra8_ssie_evt_rx_over: Ra8SsieEvent = 0x40;
pub const k_ra8_ssie_evt_error: Ra8SsieEvent = 0x78;

pub const Ra8SsieTestConst = u16;
pub const k_ra8_ssie_test_ch0: Ra8SsieTestConst = 0;
pub const k_ra8_ssie_test_ch1: Ra8SsieTestConst = 1;
pub const k_ra8_ssie_test_ch_bad: Ra8SsieTestConst = 2;
pub const k_ra8_ssie_test_ch_way: Ra8SsieTestConst = 250;
pub const k_ra8_ssie_test_sample_a: Ra8SsieTestConst = 0xCAFE;
pub const k_ra8_ssie_test_sample_b: Ra8SsieTestConst = 0xBEEF;
pub const k_ra8_ssie_test_dma_tx: Ra8SsieTestConst = 3;
pub const k_ra8_ssie_test_dma_rx: Ra8SsieTestConst = 4;
pub const k_ra8_ssie_test_dma_bad: Ra8SsieTestConst = 100;

pub const Ra8SsieTestStatus = u32;
pub const k_ra8_ssie_test_ssifsr_demo: Ra8SsieTestStatus = (0x0A << 24) | (0x05 << 8) | 0x00010001;
pub const k_ra8_ssie_test_ssisr_err: Ra8SsieTestStatus = 0x04000000 | 0x10000000;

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

pub extern fn ra8_ssie_init(channel: u8, cfg: ?*const Ra8SsieCfg) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_start(channel: u8, dir: Ra8SsieDir) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_start_recovery(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_mute(channel: u8, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_set_thresholds(channel: u8, tx_threshold: u8, rx_threshold: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_set_fifo_threshold(channel: u8, tx_threshold: u8, rx_threshold: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_attach_dma_pair(channel: u8, tx_dma_channel: u8, rx_dma_channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_send_iso(channel: u8, buffer: ?[*]const u32, samples: u16) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_recv_iso(channel: u8, buffer: ?[*]u32, max_samples: u16, out_got: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_write_sample(channel: u8, sample: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_read_sample(channel: u8, out: ?*u32) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_write_buffer(channel: u8, buffer: ?[*]const u32, samples: u16, out_written: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_read_buffer(channel: u8, buffer: ?[*]u32, samples: u16, out_read: ?*u16) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_attach_dma(channel: u8, dma: ?*const Ra8SsieDmaCfg) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_detach_dma(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_get_status(channel: u8, out: ?*Ra8SsieStatus) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_clear_status(channel: u8, mask: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_attach_handler(fn_ptr: Ra8SsieEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_dispatch(channel: u8) callconv(.c) void;
pub extern fn ra8_ssie_set_irq_enable(channel: u8, mask: u32, enable: bool) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_enter_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ssie_exit_stop(channel: u8) callconv(.c) Ra8Err;

// ---- ULPT (libs/hal/ra8_hal/inc/ra8_ulpt.h) ------------------------------------
pub const Ra8UlptEventFn = ?*const fn (?*anyopaque, u8) callconv(.c) void;

pub extern fn ra8_ulpt_init() callconv(.c) Ra8Err;
pub extern fn ra8_ulpt_start(channel: u8, period: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ulpt_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ulpt_deinit(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ulpt_set_period(channel: u8, period: u32) callconv(.c) Ra8Err;
pub extern fn ra8_ulpt_get_status(channel: u8, out_mask: ?*u8) callconv(.c) Ra8Err;
pub extern fn ra8_ulpt_attach_handler(fn_ptr: Ra8UlptEventFn, ctx: ?*anyopaque) callconv(.c) Ra8Err;
pub extern fn ra8_ulpt_dispatch(channel: u8) callconv(.c) void;
pub extern fn ra8_ulpt_enter_stop(channel: u8) callconv(.c) Ra8Err;
pub extern fn ra8_ulpt_exit_stop(channel: u8) callconv(.c) Ra8Err;
