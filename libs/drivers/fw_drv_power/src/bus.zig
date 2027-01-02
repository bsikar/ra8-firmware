//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical freestanding hardware bus traits (`I2cBus`, `GpioPin`, `Clock`,
//! `PowerGatedI2cBus`, `FourCcI2cProxy`) re-exported directly from
//! `fw_if.drv_bus` across all `fw_drv_power` IC drivers.

const drv_bus = @import("fw_if").drv_bus;

pub const BusError = drv_bus.I2cError;
pub const I2cError = drv_bus.I2cError;
pub const I2cBus = drv_bus.I2cBus;
pub const GpioError = drv_bus.GpioError;
pub const GpioLevel = drv_bus.GpioLevel;
pub const GpioPin = drv_bus.GpioPin;
pub const Clock = drv_bus.Clock;
pub const PowerGatedI2cBus = drv_bus.PowerGatedI2cBus;
pub const FourCcI2cProxy = drv_bus.FourCcI2cProxy;
