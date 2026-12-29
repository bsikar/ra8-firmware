//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `ra8_hal.abi` forwarders for serial, I2C, I3C, SMBus, SPI, and CANFD.

const hal_common = @import("../hal_common.zig");
const Err = u16;
const direct = @import("../direct.zig");
const root = @import("../ra8_hal.zig");
const sci = root.sci;
const sci_spi = root.sci_spi;
pub inline fn ra8_i2c_init(_p0: u8, _p1: ?*const anyopaque) Err {
    const target = @import("../i2c_config.zig").ra8_i2c_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_i2c_deinit(_p0: u8) Err {
    const target = @import("../i2c_config.zig").ra8_i2c_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_i2c_write(_p0: u8, _p1: u8, _p2: ?[*]const u8, _p3: u32, _p4: bool) Err {
    const target = @import("../i2c_xfer.zig").ra8_i2c_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_i2c_read(_p0: u8, _p1: u8, _p2: ?[*]u8, _p3: u32) Err {
    const target = @import("../i2c_xfer.zig").ra8_i2c_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_spi_init(channel: u8, cfg: ?*const anyopaque) Err {
    return direct.ra8_spi_init(channel, cfg);
}
pub inline fn ra8_spi_deinit(channel: u8) Err {
    return direct.ra8_spi_deinit(channel);
}
pub inline fn ra8_spi_write(channel: u8, tx: ?*const anyopaque, len: u32, bit_width: u8) Err {
    return direct.ra8_spi_write(channel, tx, len, bit_width);
}
pub inline fn ra8_spi_write_read(channel: u8, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, bit_width: u8) Err {
    return direct.ra8_spi_write_read(channel, tx, rx, len, bit_width);
}
pub inline fn ra8_sci_init(_p0: u8, _p1: ?*const sci.Cfg) Err {
    const target = @import("../direct/sci.zig").ra8_sci_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_sci_deinit(channel: u8) Err {
    return direct.ra8_sci_deinit(channel);
}
pub inline fn ra8_sci_write_polling(_p0: u8, _p1: ?[*]const u8, _p2: u32) Err {
    const target = @import("../direct/sci.zig").ra8_sci_write_polling;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_sci_getc_polling(_p0: u8, _p1: ?*u8) Err {
    const target = @import("../direct/sci.zig").ra8_sci_getc_polling;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_sci_flush(_p0: u8) Err {
    const target = @import("../direct/sci.zig").ra8_sci_flush;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_sci_spi_init(channel: u8, cfg: ?*const anyopaque) Err {
    return direct.ra8_sci_spi_init(channel, cfg);
}
pub inline fn ra8_sci_spi_set_clock(channel: u8, baud_hz: u32, pclk_hz: u32) Err {
    return direct.ra8_sci_spi_set_clock(channel, baud_hz, pclk_hz);
}
pub inline fn ra8_sci_spi_xfer(channel: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) Err {
    return direct.ra8_sci_spi_xfer(channel, tx, rx, len);
}
pub inline fn ra8_sci_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) Err {
    return @import("../direct/sci_spi.zig").ra8_sci_spi_xfer8(channel, tx, rx);
}
pub inline fn ra8_spi_set_clock(channel: u8, baud_hz: u32, pclka_hz: u32) Err {
    return @import("../direct/spi_b_clock.zig").ra8_spi_set_clock(channel, baud_hz, pclka_hz);
}
pub inline fn ra8_sci_putc_polling(_p0: u8, _p1: u8) Err {
    const target = @import("../direct/sci.zig").ra8_sci_putc_polling;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_i3c_init(_p0: u8, _p1: ?*const anyopaque) Err {
    const target = @import("../direct/i3c_life.zig").ra8_i3c_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_i3c_write(_p0: u8, _p1: u8, _p2: ?[*]const u8, _p3: u32, _p4: bool) Err {
    const target = @import("../i3c_xfer.zig").ra8_i3c_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_i3c_read(_p0: u8, _p1: u8, _p2: ?[*]u8, _p3: u32, _p4: bool) Err {
    const target = @import("../i3c_xfer.zig").ra8_i3c_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) Err {
    return direct.ra8_spi_xfer8(channel, tx, rx);
}
pub inline fn ra8_spi_read(channel: u8, rx: ?*anyopaque, len: u32, bit_width: u8) Err {
    return direct.ra8_spi_read(channel, rx, len, bit_width);
}
pub inline fn i2c_target_drain_rx(_p0: ?*volatile anyopaque, _p1: ?*anyopaque, _p2: u32, _p3: ?*anyopaque) Err {
    const target = @import("../i2c_target.zig").targetDrainRx;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn i2c_target_peripheral_poll_done(_p0: u8, _p1: u8) bool {
    const target = @import("../i2c_target.zig").peripheralPollDone;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(bool, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn i2c_target_peripheral_rx_continue(_p0: u8, _p1: u32, _p2: u32) bool {
    const target = @import("../i2c_target.zig").peripheralRxContinue;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(bool, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn i2c_target_peripheral_tx_continue(_p0: u8, _p1: u32, _p2: u32) bool {
    const target = @import("../i2c_target.zig").peripheralTxContinue;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(bool, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn i2c_target_peripheral_tx_done(_p0: u8) bool {
    const target = @import("../i2c_target.zig").peripheralTxDone;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(bool, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_canfd_deinit(_p0: u8) Err {
    const target = @import("../canfd_init.zig").ra8_canfd_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_canfd_filter_set(_p0: u16, _p1: u32, _p2: u32, _p3: u8) Err {
    const target = @import("../canfd_filter.zig").ra8_canfd_filter_set;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_canfd_init(_p0: u8) Err {
    const target = @import("../canfd_init.zig").ra8_canfd_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_i2c_peripheral_attach_handler(_p0: u8, _p1: ?*const anyopaque, _p2: ?*anyopaque) Err {
    const target = @import("../i2c_target.zig").ra8_i2c_peripheral_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_i2c_peripheral_deinit(_p0: u8) Err {
    const target = @import("../i2c_target.zig").ra8_i2c_peripheral_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_i2c_peripheral_dispatch(_p0: u8) void {
    const target = @import("../i2c_target.zig").ra8_i2c_peripheral_dispatch;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0));
}
pub inline fn ra8_i2c_peripheral_init(_p0: u8, _p1: ?*const anyopaque) Err {
    const target = @import("../i2c_target.zig").ra8_i2c_peripheral_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_i2c_peripheral_poll(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../i2c_target.zig").ra8_i2c_peripheral_poll;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_i2c_peripheral_receive(_p0: u8, _p1: ?*anyopaque, _p2: u32, _p3: ?*anyopaque) Err {
    const target = @import("../i2c_target.zig").ra8_i2c_peripheral_receive;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_i2c_peripheral_transmit(_p0: u8, _p1: ?*const anyopaque, _p2: u32, _p3: ?*anyopaque) Err {
    const target = @import("../i2c_target.zig").ra8_i2c_peripheral_transmit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_i2c_scan(_p0: u8, _p1: u8, _p2: ?*anyopaque) Err {
    const target = @import("../i2c_xfer.zig").ra8_i2c_scan;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_i2c_transfer(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque, _p5: u32) Err {
    const target = @import("../i2c_xfer.zig").ra8_i2c_transfer;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
}
pub inline fn ra8_i3c_i2c_deinit(_p0: u8) Err {
    const target = @import("../i3c_i2c.zig").ra8_i3c_i2c_deinit;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_i3c_i2c_init(_p0: u8, _p1: ?*const anyopaque) Err {
    const target = @import("../i3c_i2c.zig").ra8_i3c_i2c_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_i3c_i2c_read(_p0: u8, _p1: u8, _p2: ?*anyopaque, _p3: u32, _p4: bool) Err {
    const target = @import("../i3c_i2c.zig").ra8_i3c_i2c_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_i3c_i2c_set_clock(_p0: u8, _p1: u32, _p2: u32) Err {
    const target = @import("../i3c_i2c.zig").ra8_i3c_i2c_set_clock;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_i3c_i2c_transfer(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque, _p5: u32) Err {
    const target = @import("../i3c_i2c.zig").ra8_i3c_i2c_transfer;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
}
pub inline fn ra8_i3c_i2c_write(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: bool) Err {
    const target = @import("../i3c_i2c.zig").ra8_i3c_i2c_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_i3c_transfer(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: u32, _p4: ?*anyopaque, _p5: u32) Err {
    const target = @import("../i3c_xfer.zig").ra8_i3c_transfer;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4), hal_common.coerceArg(P[5].?, _p5)));
}
pub inline fn ra8_smbus_alert_dispatch() Err {
    const target = @import("../smbus.zig").ra8_smbus_alert_dispatch;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_smbus_alert_register_callback(_p0: ?*const anyopaque, _p1: ?*anyopaque) Err {
    const target = @import("../smbus.zig").ra8_smbus_alert_register_callback;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_smbus_block_read(_p0: u8, _p1: u8, _p2: ?*anyopaque, _p3: u8, _p4: ?*anyopaque) Err {
    const target = @import("../smbus.zig").ra8_smbus_block_read;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3), hal_common.coerceArg(P[4].?, _p4)));
}
pub inline fn ra8_smbus_block_write(_p0: u8, _p1: u8, _p2: ?*const anyopaque, _p3: u8) Err {
    const target = @import("../smbus.zig").ra8_smbus_block_write;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2), hal_common.coerceArg(P[3].?, _p3)));
}
pub inline fn ra8_smbus_deinit() Err {
    const target = @import("../smbus.zig").ra8_smbus_deinit;
    return hal_common.coerceRet(Err, target());
}
pub inline fn ra8_smbus_init(_p0: ?*const anyopaque) Err {
    const target = @import("../smbus.zig").ra8_smbus_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_smbus_pec(_p0: ?*const anyopaque, _p1: u32) u8 {
    const target = @import("../smbus.zig").ra8_smbus_pec;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u8, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_smbus_read_byte_data(_p0: u8, _p1: u8, _p2: ?*anyopaque) Err {
    const target = @import("../smbus.zig").ra8_smbus_read_byte_data;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_smbus_receive_byte(_p0: u8, _p1: ?*anyopaque) Err {
    const target = @import("../smbus.zig").ra8_smbus_receive_byte;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_smbus_send_byte(_p0: u8, _p1: u8) Err {
    const target = @import("../smbus.zig").ra8_smbus_send_byte;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_smbus_write_byte_data(_p0: u8, _p1: u8, _p2: u8) Err {
    const target = @import("../smbus.zig").ra8_smbus_write_byte_data;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(Err, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
