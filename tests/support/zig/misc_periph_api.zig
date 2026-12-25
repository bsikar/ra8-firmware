//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host-test compatibility surface for peripheral/utility tests in
//! `misc_part2`: `ra8_io_i2c_bus`, `ra8_io_spi_bus`, `ra8_lvd`, `ra8_mpc`,
//! `fw_net_urlguard`, `ra8_npu_quant`, `ra8_path`, `ra8_port_constants`,
//! `ra8_i2c` (RIIC peripheral), `ra8_i3c`, `ra8_spi`, `ra8_sci_spi`,
//! `ra8_smbus`, `ra8_ssie`, and `ra8_ulpt`.

const common = @import("host_common_api");

// ---- Error codes & host fake seams (re-exported from host_common_api) -----
pub const ra8_err_t = common.ra8_err_t;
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
pub const ra8_port_t = u8;
pub const k_ra8_port_0: ra8_port_t = 0;
pub const k_ra8_port_1: ra8_port_t = 1;
pub const k_ra8_port_2: ra8_port_t = 2;
pub const k_ra8_port_3: ra8_port_t = 3;
pub const k_ra8_port_4: ra8_port_t = 4;
pub const k_ra8_port_5: ra8_port_t = 5;
pub const k_ra8_port_6: ra8_port_t = 6;
pub const k_ra8_port_7: ra8_port_t = 7;
pub const k_ra8_port_8: ra8_port_t = 8;
pub const k_ra8_port_9: ra8_port_t = 9;
pub const k_ra8_port_10: ra8_port_t = 10;
pub const k_ra8_port_11: ra8_port_t = 11;
pub const k_ra8_port_12: ra8_port_t = 12;
pub const k_ra8_port_13: ra8_port_t = 13;
pub const k_ra8_port_14: ra8_port_t = 14;
pub const k_ra8_port_count: ra8_port_t = 15;
pub const k_ra8_port_max: ra8_port_t = 14;

pub const ra8_pin_t = u8;
pub const k_ra8_pin_0: ra8_pin_t = 0;
pub const k_ra8_pin_1: ra8_pin_t = 1;
pub const k_ra8_pin_2: ra8_pin_t = 2;
pub const k_ra8_pin_3: ra8_pin_t = 3;
pub const k_ra8_pin_4: ra8_pin_t = 4;
pub const k_ra8_pin_5: ra8_pin_t = 5;
pub const k_ra8_pin_6: ra8_pin_t = 6;
pub const k_ra8_pin_7: ra8_pin_t = 7;
pub const k_ra8_pin_8: ra8_pin_t = 8;
pub const k_ra8_pin_9: ra8_pin_t = 9;
pub const k_ra8_pin_10: ra8_pin_t = 10;
pub const k_ra8_pin_11: ra8_pin_t = 11;
pub const k_ra8_pin_12: ra8_pin_t = 12;
pub const k_ra8_pin_13: ra8_pin_t = 13;
pub const k_ra8_pin_14: ra8_pin_t = 14;
pub const k_ra8_pin_15: ra8_pin_t = 15;
pub const k_ra8_pin_count: ra8_pin_t = 16;
pub const k_ra8_pin_max: ra8_pin_t = 15;

pub const ra8_port_pin_t = u16;
pub const k_ra8_pin_none: ra8_port_pin_t = 0xFFFF;
pub const k_ra8_pin_led1: ra8_port_pin_t = 0x0600;
pub const k_ra8_pin_led2: ra8_port_pin_t = 0x0303;
pub const k_ra8_pin_led3: ra8_port_pin_t = 0x0A07;
pub const k_ra8_pin_lcd_reset_l: ra8_port_pin_t = 0x0606;
pub const k_ra8_pin_lcd_blen: ra8_port_pin_t = 0x050E;

pub inline fn RA8_PIN(port: ra8_port_t, pin: ra8_pin_t) ra8_port_pin_t {
    return (@as(u16, port) << 8) | @as(u16, pin);
}

pub inline fn RA8_PIN_PORT(p: ra8_port_pin_t) ra8_port_t {
    return @truncate((p >> 8) & 0xFF);
}

pub inline fn RA8_PIN_PIN(p: ra8_port_pin_t) ra8_pin_t {
    return @truncate(p & 0xFF);
}

// ---- I2C / RIIC & bus ops (ra8_i2c.h, ra8_i2c_bus_ops.h, ra8_i2c_internal.h)
pub const ra8_i2c_speed_t = u32;
pub const k_ra8_i2c_speed_standard: ra8_i2c_speed_t = 100_000;
pub const k_ra8_i2c_speed_fast: ra8_i2c_speed_t = 400_000;
pub const k_ra8_i2c_speed_fast_plus: ra8_i2c_speed_t = 1_000_000;

pub const ra8_i2c_cfg_t = extern struct {
    bus_hz: u32 = 0,
    pclkb_hz: u32 = 0,
};

pub const ra8_i2c_err_mask_t = u8;
pub const k_ra8_i2c_err_none: ra8_i2c_err_mask_t = 0x00;
pub const k_ra8_i2c_err_arb_lost: ra8_i2c_err_mask_t = 0x01;
pub const k_ra8_i2c_err_nack: ra8_i2c_err_mask_t = 0x02;
pub const k_ra8_i2c_err_timeout: ra8_i2c_err_mask_t = 0x04;

pub const ra8_i2c_bus_ops_t = extern struct {
    write: ?*const fn (?*anyopaque, u8, [*c]const u8, u32, bool) callconv(.c) ra8_err_t = null,
    read: ?*const fn (?*anyopaque, u8, [*c]u8, u32) callconv(.c) ra8_err_t = null,
    transfer: ?*const fn (?*anyopaque, u8, [*c]const u8, u32, [*c]u8, u32) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_i2c_peripheral_slot_t = u8;
pub const k_ra8_i2c_peripheral_slot_0: ra8_i2c_peripheral_slot_t = 0;
pub const k_ra8_i2c_peripheral_slot_1: ra8_i2c_peripheral_slot_t = 1;
pub const k_ra8_i2c_peripheral_slot_2: ra8_i2c_peripheral_slot_t = 2;

pub const ra8_i2c_peripheral_event_t = u8;
pub const k_ra8_i2c_peripheral_event_none: ra8_i2c_peripheral_event_t = 0;
pub const k_ra8_i2c_peripheral_event_write: ra8_i2c_peripheral_event_t = 1;
pub const k_ra8_i2c_peripheral_event_read: ra8_i2c_peripheral_event_t = 2;
pub const k_ra8_i2c_peripheral_event_stop: ra8_i2c_peripheral_event_t = 3;

pub const ra8_i2c_peripheral_event_fn_t = ?*const fn (?*anyopaque, ra8_i2c_peripheral_event_t) callconv(.c) void;

pub const ra8_i2c_peripheral_cfg_t = extern struct {
    own_addr_7b: u8 = 0,
    slot: ra8_i2c_peripheral_slot_t = 0,
    general_call: bool = false,
    clock_stretch: bool = false,
    irq_enable: bool = false,
};

pub extern fn ra8_i2c_init(channel: u8, cfg: ?*const ra8_i2c_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_init(channel: u8, cfg: ?*const ra8_i2c_peripheral_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_poll(channel: u8, out_event: ?*ra8_i2c_peripheral_event_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_receive(channel: u8, buf: [*c]u8, capacity: u32, out_received: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_transmit(channel: u8, data: [*c]const u8, len: u32, out_sent: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_attach_handler(channel: u8, fn_ptr: ra8_i2c_peripheral_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_i2c_peripheral_dispatch(channel: u8) callconv(.c) void;

pub extern fn priv_ra8_i2c_internal_peripheral_poll_done(icsr1: u8, icsr2: u8) callconv(.c) bool;
pub extern fn priv_ra8_i2c_internal_peripheral_rx_continue(icsr2: u8, received: u32, capacity: u32) callconv(.c) bool;
pub extern fn priv_ra8_i2c_internal_peripheral_tx_done(icsr2: u8) callconv(.c) bool;
pub extern fn priv_ra8_i2c_internal_peripheral_tx_continue(icsr2: u8, sent: u32, len: u32) callconv(.c) bool;

// ---- I3C / I3C_I2C (ra8_i3c.h, ra8_i3c_i2c.h) ------------------------------
pub const ra8_i3c_mode_t = u8;
pub const k_ra8_i3c_mode_native: ra8_i3c_mode_t = 0;
pub const k_ra8_i3c_mode_i2c: ra8_i3c_mode_t = 1;

pub const ra8_i3c_cfg_t = extern struct {
    mode: ra8_i3c_mode_t = 0,
    bus_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub const ra8_i3c_i2c_speed_t = u32;
pub const k_ra8_i3c_i2c_speed_standard: ra8_i3c_i2c_speed_t = 100_000;
pub const k_ra8_i3c_i2c_speed_fast: ra8_i3c_i2c_speed_t = 400_000;
pub const k_ra8_i3c_i2c_speed_fast_plus: ra8_i3c_i2c_speed_t = 1_000_000;

pub extern fn ra8_i3c_init(channel: u8, cfg: ?*const ra8_i3c_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_i3c_deinit(channel: u8) callconv(.c) ra8_err_t;

// ---- SPI / SCI_SPI & bus ops (ra8_spi.h, ra8_spi_bus_ops.h, ra8_sci_spi.h) -
pub const ra8_spi_mode_t = u8;
pub const k_ra8_spi_mode_0: ra8_spi_mode_t = 0;
pub const k_ra8_spi_mode_1: ra8_spi_mode_t = 1;
pub const k_ra8_spi_mode_2: ra8_spi_mode_t = 2;
pub const k_ra8_spi_mode_3: ra8_spi_mode_t = 3;

pub const ra8_spi_bit_width_t = u8;
pub const k_ra8_spi_width_8: ra8_spi_bit_width_t = 7;
pub const k_ra8_spi_width_16: ra8_spi_bit_width_t = 15;
pub const k_ra8_spi_width_32: ra8_spi_bit_width_t = 31;

pub const ra8_spi_cfg_t = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: ra8_spi_mode_t = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

pub const ra8_spi_bus_ops_t = extern struct {
    xfer8: ?*const fn (?*anyopaque, u8, ?*u8) callconv(.c) ra8_err_t = null,
    ctx: ?*anyopaque = null,
};

pub const ra8_sci_spi_cfg_t = extern struct {
    baud_hz: u32 = 0,
    pclk_hz: u32 = 0,
    mode: ra8_spi_mode_t = 0,
    lsb_first: bool = false,
};

pub extern fn ra8_spi_init(channel: u8, cfg: ?*const ra8_spi_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_spi_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_spi_init(channel: u8, cfg: ?*const ra8_sci_spi_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_sci_spi_deinit(channel: u8) callconv(.c) ra8_err_t;

// ---- ra8_io I2C / SPI bus handles (ra8_io_i2c_bus.h, ra8_io_spi_bus*.h) ----
pub const ra8_io_i2c_bus_iface_t = opaque {};
pub const ra8_io_i2c_bus_t = extern struct {
    iface: ?*const ra8_io_i2c_bus_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_io_i2c_bus_write(bus: ?*const ra8_io_i2c_bus_t, addr: u8, data: [*c]const u8, len: u32, send_stop: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_io_i2c_bus_read(bus: ?*const ra8_io_i2c_bus_t, addr: u8, data: [*c]u8, len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_i2c_bus_transfer(bus: ?*const ra8_io_i2c_bus_t, addr: u8, wr: [*c]const u8, wr_len: u32, rd: [*c]u8, rd_len: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_i2c_bus_as_ops(bus: ?*const ra8_io_i2c_bus_t, out: ?*ra8_i2c_bus_ops_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_i2c_bus_bind_riic(bus: ?*ra8_io_i2c_bus_t, channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_i2c_bus_bind_i3c(bus: ?*ra8_io_i2c_bus_t, channel: u8) callconv(.c) ra8_err_t;

pub const ra8_io_spi_bus_iface_t = opaque {};
pub const ra8_io_spi_bus_t = extern struct {
    iface: ?*const ra8_io_spi_bus_iface_t = null,
    ctx: ?*anyopaque = null,
};

pub extern fn ra8_io_spi_bus_xfer8(bus: ?*const ra8_io_spi_bus_t, tx: u8, rx: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_spi_bus_write_read(bus: ?*const ra8_io_spi_bus_t, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, width: ra8_spi_bit_width_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_spi_bus_set_clock(bus: ?*const ra8_io_spi_bus_t, baud_hz: u32, pclk_hz: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_io_spi_bus_as_ops(bus: ?*const ra8_io_spi_bus_t, out: ?*ra8_spi_bus_ops_t) callconv(.c) ra8_err_t;
pub extern fn ra8_io_spi_bus_bind_spi_b(bus: ?*ra8_io_spi_bus_t, channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_io_spi_bus_bind_sci_spi(bus: ?*ra8_io_spi_bus_t, channel: u8) callconv(.c) ra8_err_t;

// ---- SMBus (ra8_smbus.h) ---------------------------------------------------
pub const ra8_smbus_limits_t = u16;
pub const k_ra8_smbus_block_max: ra8_smbus_limits_t = 255;
pub const k_ra8_smbus_frame_max: ra8_smbus_limits_t = 258;
pub const k_ra8_smbus_alert_addr_7b: ra8_smbus_limits_t = 0x0C;

pub const ra8_smbus_cfg_t = extern struct {
    bus: ra8_i2c_bus_ops_t = .{},
    pec_enabled: bool = false,
};

pub const ra8_smbus_alert_fn_t = ?*const fn (?*anyopaque, u8, u8) callconv(.c) void;

pub extern fn ra8_smbus_init(cfg: ?*const ra8_smbus_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_smbus_deinit() callconv(.c) ra8_err_t;
pub extern fn ra8_smbus_send_byte(target_7b: u8, data: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_smbus_receive_byte(target_7b: u8, out_data: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_smbus_write_byte_data(target_7b: u8, cmd: u8, data: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_smbus_read_byte_data(target_7b: u8, cmd: u8, out_data: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_smbus_block_write(target_7b: u8, cmd: u8, data: [*c]const u8, len: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_smbus_block_read(target_7b: u8, cmd: u8, buf: [*c]u8, cap: u8, out_len: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_smbus_alert_register_callback(fn_ptr: ra8_smbus_alert_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_smbus_alert_dispatch() callconv(.c) ra8_err_t;
pub extern fn ra8_smbus_pec(data: [*c]const u8, len: u32) callconv(.c) u8;

// ---- LVD / PVD (ra8_lvd_types.h, ra8_lvd_api.h) ----------------------------
pub const ra8_lvd_edge_t = u8;
pub const k_ra8_lvd_edge_rise: ra8_lvd_edge_t = 0;
pub const k_ra8_lvd_edge_fall: ra8_lvd_edge_t = 1;
pub const k_ra8_lvd_edge_both: ra8_lvd_edge_t = 2;

pub const ra8_lvd_irq_type_t = u8;
pub const k_ra8_lvd_irq_nmi: ra8_lvd_irq_type_t = 0;
pub const k_ra8_lvd_irq_maskable: ra8_lvd_irq_type_t = 1;

pub const ra8_lvd_response_t = u8;
pub const k_ra8_lvd_response_none: ra8_lvd_response_t = 0;
pub const k_ra8_lvd_response_interrupt: ra8_lvd_response_t = 1;
pub const k_ra8_lvd_response_nmi: ra8_lvd_response_t = 2;
pub const k_ra8_lvd_response_reset: ra8_lvd_response_t = 3;
pub const k_ra8_lvd_response_reset_on_rise: ra8_lvd_response_t = 4;

pub const ra8_lvd_negate_t = u8;
pub const k_ra8_lvd_negate_after_voltage: ra8_lvd_negate_t = 0;
pub const k_ra8_lvd_negate_after_assert: ra8_lvd_negate_t = 1;

pub const ra8_lvd_hysteresis_t = u8;
pub const k_ra8_lvd_hysteresis_lvd: ra8_lvd_hysteresis_t = 0;
pub const k_ra8_lvd_hysteresis_hvd: ra8_lvd_hysteresis_t = 1;

pub const ra8_lvd_pvdlvl_t = u8;
pub const k_ra8_lvd_pvdlvl_min: ra8_lvd_pvdlvl_t = 0x03;
pub const k_ra8_lvd_pvdlvl_3_86v: ra8_lvd_pvdlvl_t = 0x03;
pub const k_ra8_lvd_pvdlvl_3_14v: ra8_lvd_pvdlvl_t = 0x04;
pub const k_ra8_lvd_pvdlvl_3_10v: ra8_lvd_pvdlvl_t = 0x05;
pub const k_ra8_lvd_pvdlvl_3_08v: ra8_lvd_pvdlvl_t = 0x06;
pub const k_ra8_lvd_pvdlvl_2_85v: ra8_lvd_pvdlvl_t = 0x07;
pub const k_ra8_lvd_pvdlvl_2_83v: ra8_lvd_pvdlvl_t = 0x08;
pub const k_ra8_lvd_pvdlvl_2_80v: ra8_lvd_pvdlvl_t = 0x09;
pub const k_ra8_lvd_pvdlvl_2_62v: ra8_lvd_pvdlvl_t = 0x0A;
pub const k_ra8_lvd_pvdlvl_2_33v: ra8_lvd_pvdlvl_t = 0x0B;
pub const k_ra8_lvd_pvdlvl_1_90v: ra8_lvd_pvdlvl_t = 0x0C;
pub const k_ra8_lvd_pvdlvl_1_86v: ra8_lvd_pvdlvl_t = 0x0D;
pub const k_ra8_lvd_pvdlvl_1_74v: ra8_lvd_pvdlvl_t = 0x0E;
pub const k_ra8_lvd_pvdlvl_1_71v: ra8_lvd_pvdlvl_t = 0x0F;
pub const k_ra8_lvd_pvdlvl_max: ra8_lvd_pvdlvl_t = 0x0F;

pub const ra8_lvd_loco_div_t = u8;
pub const k_ra8_lvd_loco_div_2: ra8_lvd_loco_div_t = 0;
pub const k_ra8_lvd_loco_div_4: ra8_lvd_loco_div_t = 1;
pub const k_ra8_lvd_loco_div_8: ra8_lvd_loco_div_t = 2;
pub const k_ra8_lvd_loco_div_16: ra8_lvd_loco_div_t = 3;
pub const k_ra8_lvd_loco_div_max: ra8_lvd_loco_div_t = 3;

pub const ra8_lvd_channel_t = u8;
pub const k_ra8_lvd_ch1: ra8_lvd_channel_t = 1;
pub const k_ra8_lvd_ch2: ra8_lvd_channel_t = 2;
pub const k_ra8_lvd_ch4: ra8_lvd_channel_t = 4;
pub const k_ra8_lvd_ch5: ra8_lvd_channel_t = 5;

pub const ra8_lvd_cfg_t = extern struct {
    threshold: ra8_lvd_pvdlvl_t = 0,
    edge: ra8_lvd_edge_t = 0,
    irq_type: ra8_lvd_irq_type_t = 0,
    response: ra8_lvd_response_t = 0,
    negate: ra8_lvd_negate_t = 0,
    hysteresis: ra8_lvd_hysteresis_t = 0,
    filter_div: ra8_lvd_loco_div_t = 0,
    filter_en: bool = false,
    irq_enable: bool = false,
    clear_status: bool = false,
};

pub const ra8_lvd_status_t = extern struct {
    crossed: bool = false,
    above: bool = false,
};

pub const ra8_lvd_event_fn_t = ?*const fn (?*anyopaque, ra8_lvd_channel_t) callconv(.c) void;

pub extern fn ra8_lvd_channel_init(channel: ra8_lvd_channel_t, cfg: ?*const ra8_lvd_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_channel_deinit(channel: ra8_lvd_channel_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_set_threshold(channel: ra8_lvd_channel_t, threshold: ra8_lvd_pvdlvl_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_enable_irq(channel: ra8_lvd_channel_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_disable_irq(channel: ra8_lvd_channel_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_enable_reset(channel: ra8_lvd_channel_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_disable_reset(channel: ra8_lvd_channel_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_enable_cmpe(channel: ra8_lvd_channel_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_disable_cmpe(channel: ra8_lvd_channel_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_set_filter(channel: ra8_lvd_channel_t, filter_div: ra8_lvd_loco_div_t, filter_en: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_set_hysteresis_mode(channel: ra8_lvd_channel_t, hyst: ra8_lvd_hysteresis_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_set_negate_mode(channel: ra8_lvd_channel_t, negate: ra8_lvd_negate_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_set_irq_edge(channel: ra8_lvd_channel_t, edge: ra8_lvd_edge_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_set_irq_kind(channel: ra8_lvd_channel_t, kind: ra8_lvd_irq_type_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_set_security(mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_unlock_n_channels() callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_relock_n_channels() callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_get_status(channel: ra8_lvd_channel_t, out: ?*ra8_lvd_status_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_clear_status(channel: ra8_lvd_channel_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_enable_elc_event(channel: ra8_lvd_channel_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_disable_elc_event(channel: ra8_lvd_channel_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_configure_for_standby(channel: ra8_lvd_channel_t) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_cancel_deep_standby_path() callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_filter_delay_us(div: ra8_lvd_loco_div_t, loco_hz: u32) callconv(.c) u32;
pub extern fn ra8_lvd_attach_handler(fn_ptr: ra8_lvd_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_attach_channel_handler(channel: ra8_lvd_channel_t, fn_ptr: ra8_lvd_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_lvd_dispatch(channel: ra8_lvd_channel_t) callconv(.c) void;

// ---- URL guard (libs/net/fw_net_policy/inc/fw_net_urlguard.h) ------------------
pub const fw_net_urlguard_limits_t = u16;
pub const k_ra8_net_urlguard_host_cap: fw_net_urlguard_limits_t = 262;

pub const ra8_net_addr_class_t = u8;
pub const k_ra8_net_addr_public: ra8_net_addr_class_t = 0;
pub const k_ra8_net_addr_loopback: ra8_net_addr_class_t = 1;
pub const k_ra8_net_addr_private: ra8_net_addr_class_t = 2;
pub const k_ra8_net_addr_linklocal: ra8_net_addr_class_t = 3;
pub const k_ra8_net_addr_unknown: ra8_net_addr_class_t = 4;

pub extern fn fw_net_urlguard_scheme_allowed(url: [*c]const u8) callconv(.c) bool;
pub extern fn fw_net_urlguard_classify_ip(ip: [*c]const u8) callconv(.c) ra8_net_addr_class_t;
pub extern fn fw_net_urlguard_addr_fetchable(cls: ra8_net_addr_class_t, allow_private: bool) callconv(.c) bool;
pub extern fn fw_net_urlguard_size_exceeds(have: u64, add: u64, cap: u64) callconv(.c) bool;
pub extern fn fw_net_urlguard_host(url: [*c]const u8, out: [*c]u8, cap: usize) callconv(.c) ra8_err_t;
pub extern fn fw_net_urlguard_path(url: [*c]const u8, out: [*c]u8, cap: usize) callconv(.c) ra8_err_t;

// ---- NPU quantisation (libs/hal/ra8_hal/inc/ra8_npu_quant.h) -------------------
pub const ra8_npu_quant_range_t = i32;
pub const k_ra8_npu_quant_i8_min: ra8_npu_quant_range_t = -128;
pub const k_ra8_npu_quant_i8_max: ra8_npu_quant_range_t = 127;
pub const k_ra8_npu_quant_u8_min: ra8_npu_quant_range_t = 0;
pub const k_ra8_npu_quant_u8_max: ra8_npu_quant_range_t = 255;

pub extern fn ra8_npu_quantize_i8(in: [*c]const f32, out: [*c]i8, count: usize, scale: f32, zero_point: i32) callconv(.c) ra8_err_t;
pub extern fn ra8_npu_dequantize_i8(in: [*c]const i8, out: [*c]f32, count: usize, scale: f32, zero_point: i32) callconv(.c) ra8_err_t;
pub extern fn ra8_npu_quantize_u8(in: [*c]const f32, out: [*c]u8, count: usize, scale: f32, zero_point: i32) callconv(.c) ra8_err_t;
pub extern fn ra8_npu_dequantize_u8(in: [*c]const u8, out: [*c]f32, count: usize, scale: f32, zero_point: i32) callconv(.c) ra8_err_t;

// ---- Path hygiene (libs/core/if/inc/ra8_path.h) ---------------------------------
pub const ra8_path_limits_t = u16;
pub const k_ra8_path_segment_cap_min: ra8_path_limits_t = 2;
pub const k_ra8_path_cap: ra8_path_limits_t = 512;

pub extern fn ra8_path_sanitize_segment(raw: [*c]const u8, out: [*c]u8, cap: usize, out_verbatim: ?*bool) callconv(.c) ra8_err_t;
pub extern fn ra8_path_join_under(parent: [*c]const u8, seg: [*c]const u8, out: [*c]u8, cap: usize) callconv(.c) ra8_err_t;
pub extern fn ra8_path_contained(parent: [*c]const u8, candidate: [*c]const u8, out_contained: ?*bool) callconv(.c) ra8_err_t;

// ---- SSIE (libs/hal/ra8_hal/inc/ra8_ssie.h, tests/support/inc/ssie_test_util.h)
pub const ra8_ssie_role_t = u8;
pub const k_ra8_ssie_role_peripheral: ra8_ssie_role_t = 0;
pub const k_ra8_ssie_role_controller: ra8_ssie_role_t = 1;

pub const ra8_ssie_format_t = u8;
pub const k_ra8_ssie_format_i2s: ra8_ssie_format_t = 0;
pub const k_ra8_ssie_format_left_just: ra8_ssie_format_t = 1;
pub const k_ra8_ssie_format_right_just: ra8_ssie_format_t = 2;
pub const k_ra8_ssie_format_monaural: ra8_ssie_format_t = 3;
pub const k_ra8_ssie_format_tdm_4: ra8_ssie_format_t = 4;
pub const k_ra8_ssie_format_tdm_6: ra8_ssie_format_t = 5;
pub const k_ra8_ssie_format_tdm_8: ra8_ssie_format_t = 6;
pub const k_ra8_ssie_format_tdm: ra8_ssie_format_t = 4;

pub const ra8_ssie_data_word_t = u8;
pub const k_ra8_ssie_dwl_8: ra8_ssie_data_word_t = 0;
pub const k_ra8_ssie_dwl_16: ra8_ssie_data_word_t = 1;
pub const k_ra8_ssie_dwl_18: ra8_ssie_data_word_t = 2;
pub const k_ra8_ssie_dwl_20: ra8_ssie_data_word_t = 3;
pub const k_ra8_ssie_dwl_22: ra8_ssie_data_word_t = 4;
pub const k_ra8_ssie_dwl_24: ra8_ssie_data_word_t = 5;
pub const k_ra8_ssie_dwl_32: ra8_ssie_data_word_t = 6;

pub const ra8_ssie_system_word_t = u8;
pub const k_ra8_ssie_swl_8: ra8_ssie_system_word_t = 0;
pub const k_ra8_ssie_swl_16: ra8_ssie_system_word_t = 1;
pub const k_ra8_ssie_swl_24: ra8_ssie_system_word_t = 2;
pub const k_ra8_ssie_swl_32: ra8_ssie_system_word_t = 3;
pub const k_ra8_ssie_swl_48: ra8_ssie_system_word_t = 4;
pub const k_ra8_ssie_swl_64: ra8_ssie_system_word_t = 5;
pub const k_ra8_ssie_swl_128: ra8_ssie_system_word_t = 6;
pub const k_ra8_ssie_swl_256: ra8_ssie_system_word_t = 7;

pub const ra8_ssie_bclk_div_t = u8;
pub const k_ra8_ssie_bclk_div_1: ra8_ssie_bclk_div_t = 0x0;
pub const k_ra8_ssie_bclk_div_2: ra8_ssie_bclk_div_t = 0x1;
pub const k_ra8_ssie_bclk_div_4: ra8_ssie_bclk_div_t = 0x2;
pub const k_ra8_ssie_bclk_div_8: ra8_ssie_bclk_div_t = 0x3;
pub const k_ra8_ssie_bclk_div_16: ra8_ssie_bclk_div_t = 0x4;
pub const k_ra8_ssie_bclk_div_32: ra8_ssie_bclk_div_t = 0x5;
pub const k_ra8_ssie_bclk_div_64: ra8_ssie_bclk_div_t = 0x6;
pub const k_ra8_ssie_bclk_div_128: ra8_ssie_bclk_div_t = 0x7;
pub const k_ra8_ssie_bclk_div_6: ra8_ssie_bclk_div_t = 0x8;
pub const k_ra8_ssie_bclk_div_12: ra8_ssie_bclk_div_t = 0x9;
pub const k_ra8_ssie_bclk_div_24: ra8_ssie_bclk_div_t = 0xA;
pub const k_ra8_ssie_bclk_div_48: ra8_ssie_bclk_div_t = 0xB;
pub const k_ra8_ssie_bclk_div_96: ra8_ssie_bclk_div_t = 0xC;

pub const ra8_ssie_dir_t = u8;
pub const k_ra8_ssie_dir_rx: ra8_ssie_dir_t = 1;
pub const k_ra8_ssie_dir_tx: ra8_ssie_dir_t = 2;
pub const k_ra8_ssie_dir_tx_rx: ra8_ssie_dir_t = 3;

pub const ra8_ssie_event_t = u8;
pub const k_ra8_ssie_evt_none: ra8_ssie_event_t = 0x00;
pub const k_ra8_ssie_evt_idle: ra8_ssie_event_t = 0x01;
pub const k_ra8_ssie_evt_tx_empty: ra8_ssie_event_t = 0x02;
pub const k_ra8_ssie_evt_rx_full: ra8_ssie_event_t = 0x04;
pub const k_ra8_ssie_evt_tx_under: ra8_ssie_event_t = 0x08;
pub const k_ra8_ssie_evt_tx_over: ra8_ssie_event_t = 0x10;
pub const k_ra8_ssie_evt_rx_under: ra8_ssie_event_t = 0x20;
pub const k_ra8_ssie_evt_rx_over: ra8_ssie_event_t = 0x40;
pub const k_ra8_ssie_evt_error: ra8_ssie_event_t = 0x78;

pub const ra8_ssie_test_const_t = u16;
pub const k_ra8_ssie_test_ch0: ra8_ssie_test_const_t = 0;
pub const k_ra8_ssie_test_ch1: ra8_ssie_test_const_t = 1;
pub const k_ra8_ssie_test_ch_bad: ra8_ssie_test_const_t = 2;
pub const k_ra8_ssie_test_ch_way: ra8_ssie_test_const_t = 250;
pub const k_ra8_ssie_test_sample_a: ra8_ssie_test_const_t = 0xCAFE;
pub const k_ra8_ssie_test_sample_b: ra8_ssie_test_const_t = 0xBEEF;
pub const k_ra8_ssie_test_dma_tx: ra8_ssie_test_const_t = 3;
pub const k_ra8_ssie_test_dma_rx: ra8_ssie_test_const_t = 4;
pub const k_ra8_ssie_test_dma_bad: ra8_ssie_test_const_t = 100;

pub const ra8_ssie_test_status_t = u32;
pub const k_ra8_ssie_test_ssifsr_demo: ra8_ssie_test_status_t = (0x0A << 24) | (0x05 << 8) | 0x00010001;
pub const k_ra8_ssie_test_ssisr_err: ra8_ssie_test_status_t = 0x04000000 | 0x10000000;

pub const ra8_ssie_cfg_t = extern struct {
    role: ra8_ssie_role_t = 0,
    format: ra8_ssie_format_t = 0,
    data_word: ra8_ssie_data_word_t = 0,
    system_word: ra8_ssie_system_word_t = 0,
    bclk_div: ra8_ssie_bclk_div_t = 0,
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

pub const ra8_ssie_status_t = extern struct {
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

pub const ra8_ssie_dma_cfg_t = extern struct {
    tx_dma_channel: u8 = 0,
    rx_dma_channel: u8 = 0,
    tx_buffer: [*c]u32 = null,
    rx_buffer: [*c]u32 = null,
    tx_samples: u16 = 0,
    rx_samples: u16 = 0,
};

pub const ra8_ssie_event_fn_t = ?*const fn (?*anyopaque, u8, u8, u32) callconv(.c) void;

pub extern fn ra8_ssie_init(channel: u8, cfg: ?*const ra8_ssie_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_start(channel: u8, dir: ra8_ssie_dir_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_start_recovery(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_mute(channel: u8, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_set_thresholds(channel: u8, tx_threshold: u8, rx_threshold: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_set_fifo_threshold(channel: u8, tx_threshold: u8, rx_threshold: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_attach_dma_pair(channel: u8, tx_dma_channel: u8, rx_dma_channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_send_iso(channel: u8, buffer: [*c]const u32, samples: u16) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_recv_iso(channel: u8, buffer: [*c]u32, max_samples: u16, out_got: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_write_sample(channel: u8, sample: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_read_sample(channel: u8, out: ?*u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_write_buffer(channel: u8, buffer: [*c]const u32, samples: u16, out_written: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_read_buffer(channel: u8, buffer: [*c]u32, samples: u16, out_read: ?*u16) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_attach_dma(channel: u8, dma: ?*const ra8_ssie_dma_cfg_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_detach_dma(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_get_status(channel: u8, out: ?*ra8_ssie_status_t) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_clear_status(channel: u8, mask: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_attach_handler(fn_ptr: ra8_ssie_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_dispatch(channel: u8) callconv(.c) void;
pub extern fn ra8_ssie_set_irq_enable(channel: u8, mask: u32, enable: bool) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_enter_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ssie_exit_stop(channel: u8) callconv(.c) ra8_err_t;

// ---- ULPT (libs/hal/ra8_hal/inc/ra8_ulpt.h) ------------------------------------
pub const ra8_ulpt_event_fn_t = ?*const fn (?*anyopaque, u8) callconv(.c) void;

pub extern fn ra8_ulpt_init() callconv(.c) ra8_err_t;
pub extern fn ra8_ulpt_start(channel: u8, period: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ulpt_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ulpt_deinit(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ulpt_set_period(channel: u8, period: u32) callconv(.c) ra8_err_t;
pub extern fn ra8_ulpt_get_status(channel: u8, out_mask: ?*u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ulpt_attach_handler(fn_ptr: ra8_ulpt_event_fn_t, ctx: ?*anyopaque) callconv(.c) ra8_err_t;
pub extern fn ra8_ulpt_dispatch(channel: u8) callconv(.c) void;
pub extern fn ra8_ulpt_enter_stop(channel: u8) callconv(.c) ra8_err_t;
pub extern fn ra8_ulpt_exit_stop(channel: u8) callconv(.c) ra8_err_t;
