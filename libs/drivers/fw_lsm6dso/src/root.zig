//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig root module for `fw_lsm6dso` (no static C-ABI archive).

pub const core = @import("internal/root.zig");
pub const driver = @import("fw_lsm6dso.zig");
pub const binder = @import("fw_lsm6dso_bind.zig");
pub const framing = @import("internal/i2c_bind.zig");

pub const Device = driver.Device;
pub const Bus = driver.Bus;
pub const Xyz = driver.Xyz;
pub const I2cCtx = binder.I2cCtx;
pub const BusOps = binder.BusOps;
pub const init = driver.fw_lsm6dso_init;
pub const whoAmI = driver.fw_lsm6dso_who_am_i;
pub const setAccelRange = driver.fw_lsm6dso_set_accel_range;
pub const setGyroRange = driver.fw_lsm6dso_set_gyro_range;
pub const setOdr = driver.fw_lsm6dso_set_odr;
pub const readAccel = driver.fw_lsm6dso_read_accel;
pub const readGyro = driver.fw_lsm6dso_read_gyro;
pub const readTemp = driver.fw_lsm6dso_read_temp;
pub const bindI2c = binder.fw_lsm6dso_bind_i2c;
