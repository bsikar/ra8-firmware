//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` I3C controller in legacy I2C mode.

const impl = @import("../internal/i3c_i2c.zig");
const err_impl = @import("../internal/i3c_i2c_errors.zig");
const periph_impl = @import("../internal/i3c_i2c_peripheral.zig");
const unit = @import("../i3c_i2c.zig");
const d_ctl = @import("../direct/i3c_i2c_control.zig");
const d_periph = @import("../direct/i3c_i2c_peripheral.zig");

pub const Cfg = impl.Cfg;
pub const Err = err_impl.Err;
pub const PeripheralCfg = periph_impl.Cfg;
pub const PeripheralStatus = periph_impl.Status;
pub const CompleteFn = *const fn (ctx: ?*anyopaque, err_mask: u8) void;

pub const channel_count = impl.channel_count;
pub const speed_fast_plus = impl.speed_fast_plus;

pub const init = unit.ra8_i3c_i2c_init;
pub const deinit = unit.ra8_i3c_i2c_deinit;
pub const setClock = unit.ra8_i3c_i2c_set_clock;
pub const write = unit.ra8_i3c_i2c_write;
pub const read = unit.ra8_i3c_i2c_read;
pub const transfer = unit.ra8_i3c_i2c_transfer;
pub const getErrors = d_ctl.ra8_i3c_i2c_get_errors;
pub const clearErrors = d_ctl.ra8_i3c_i2c_clear_errors;
pub const scan = d_ctl.ra8_i3c_i2c_scan;
pub const abort = d_ctl.ra8_i3c_i2c_abort;
pub const attachHandler = d_ctl.ra8_i3c_i2c_attach_handler;
pub const dispatchEri = d_ctl.ra8_i3c_i2c_dispatch_eri;
pub const peripheralOpen = d_periph.ra8_i3c_i2c_peripheral_open;
pub const peripheralClose = d_periph.ra8_i3c_i2c_peripheral_close;
pub const peripheralSend = d_periph.ra8_i3c_i2c_peripheral_send;
pub const peripheralReceive = d_periph.ra8_i3c_i2c_peripheral_receive;
pub const peripheralStatus = d_periph.ra8_i3c_i2c_peripheral_status;

pub const lenBufInvalid = @import("../internal/i3c_i2c.zig").lenBufInvalid;
pub const shouldDispatch = @import("../internal/i3c_i2c.zig").shouldDispatch;
