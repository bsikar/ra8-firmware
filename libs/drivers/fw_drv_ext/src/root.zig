//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public facade for `fw_drv_ext`: standalone, zero-heap, freestanding ARMv8-M
//! off-chip IC drivers operating over abstract bus traits (`SpiBus`, `I2cBus`,
//! `GpioPin`, `Clock`) with zero direct MMIO accesses:
//!   - `max31865`: SPI Pt100/Pt1000 RTD converter (Callendar-Van Dusen + faults)
//!   - `nau7802`: I2C 24-bit dual-channel load-cell/scale ADC (`0x2A`)
//!   - `gt911`: I2C 5-point capacitive touch controller (`0x5D`/`0x14`)
//!   - `pcf85063`: I2C external real-time clock (`0x51`)
//!   - `ac_zero_cross`: Deterministic 50/60 Hz zero-cross & full-cycle Bresenham SSR/TRIAC modulator

const std = @import("std");

pub const bus = @import("bus.zig");
pub const max31865 = @import("max31865.zig");
pub const nau7802 = @import("nau7802.zig");
pub const gt911 = @import("gt911.zig");
pub const pcf85063 = @import("pcf85063.zig");
pub const ac_zero_cross = @import("ac_zero_cross.zig");

// Bus traits
pub const BusError = bus.BusError;
pub const I2cBus = bus.I2cBus;
pub const SpiBus = bus.SpiBus;
pub const GpioError = bus.GpioError;
pub const GpioLevel = bus.GpioLevel;
pub const GpioDirection = bus.GpioDirection;
pub const GpioPin = bus.GpioPin;
pub const Clock = bus.Clock;

// Primary driver types
pub const Max31865 = max31865.Max31865;
pub const Max31865Config = max31865.Config;
pub const Max31865Sample = max31865.Sample;
pub const Max31865FaultKind = max31865.FaultKind;

pub const Nau7802 = nau7802.Nau7802;
pub const Nau7802Config = nau7802.Config;
pub const Nau7802ScaleSample = nau7802.ScaleSample;

pub const Gt911 = gt911.Gt911;
pub const Gt911Config = gt911.Config;
pub const Gt911TouchPoint = gt911.TouchPoint;
pub const Gt911TouchFrame = gt911.TouchFrame;
pub const Gt911Transform = gt911.Transform;
pub const Gt911TouchEvent = gt911.TouchEvent;

pub const Pcf85063 = pcf85063.Pcf85063;
pub const Pcf85063DateTime = pcf85063.DateTime;
pub const Pcf85063Alarm = pcf85063.Alarm;
pub const Pcf85063ClkoutFreq = pcf85063.ClkoutFreq;
pub const Pcf85063TimerConfig = pcf85063.TimerConfig;

pub const AcConfig = ac_zero_cross.AcConfig;
pub const ZeroCrossStatus = ac_zero_cross.ZeroCrossStatus;
pub const ActuatorOutputs = ac_zero_cross.ActuatorOutputs;
pub const ActuatorPins = ac_zero_cross.ActuatorPins;
pub const FullCycleBresenham = ac_zero_cross.FullCycleBresenham;
pub const BldcController = ac_zero_cross.BldcController;
pub const AcActuatorEngine = ac_zero_cross.AcActuatorEngine;

comptime {
    _ = bus;
    _ = max31865;
    _ = nau7802;
    _ = gt911;
    _ = pcf85063;
    _ = ac_zero_cross;
}

test "fw_drv_ext pulls in all submodule tests" {
    std.testing.refAllDecls(@This());
}
