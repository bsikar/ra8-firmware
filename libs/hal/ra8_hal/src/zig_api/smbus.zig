//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Typed Zig facade for `ra8_hal.smbus`.

pub const alertDispatch = @import("../smbus.zig").ra8_smbus_alert_dispatch;
pub const alertRegisterCallback = @import("../smbus.zig").ra8_smbus_alert_register_callback;
pub const blockRead = @import("../smbus.zig").ra8_smbus_block_read;
pub const blockWrite = @import("../smbus.zig").ra8_smbus_block_write;
pub const deinit = @import("../smbus.zig").ra8_smbus_deinit;
pub const init = @import("../smbus.zig").ra8_smbus_init;
pub const pec = @import("../smbus.zig").ra8_smbus_pec;
pub const readByteData = @import("../smbus.zig").ra8_smbus_read_byte_data;
pub const receiveByte = @import("../smbus.zig").ra8_smbus_receive_byte;
pub const sendByte = @import("../smbus.zig").ra8_smbus_send_byte;
pub const writeByteData = @import("../smbus.zig").ra8_smbus_write_byte_data;

pub const Cfg = @import("../smbus.zig").Cfg;
pub const BusOps = @import("fw_if").i2c_bus_ops.BusOps;
