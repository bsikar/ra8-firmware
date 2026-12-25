//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig, zero-dependency camera driver package for `ereader_rev1`:
//! - `imx708`: Sony IMX708 (`0x1A`, RPi Camera Module 3 / SC1223) 2-lane CSI-2 sensor
//! - `dw9807`: Dongwoon DW9807 (`0x0C`) 10-bit VCM autofocus lens driver
//! - `af_controller`: Hybrid PDAF + contrast autofocus state machine
//! - `bus`: Freestanding `I2cBus`, `GpioPin`, `Clock`, and `FlashAssist` traits

pub const bus = @import("bus.zig");
pub const imx708 = @import("imx708.zig");
pub const dw9807 = @import("dw9807.zig");
pub const af_controller = @import("af_controller.zig");
pub const isp = @import("isp.zig");
pub const exposure = @import("exposure.zig");
pub const jpeg_encoder = @import("jpeg_encoder.zig");
pub const exif = @import("exif.zig");
pub const burst_pipeline = @import("burst_pipeline.zig");

pub const Imx708 = imx708.Imx708;
pub const Dw9807 = dw9807.Dw9807;
pub const AfController = af_controller.AfController;
pub const AeController = exposure.AeController;
pub const CameraCapturePipeline = burst_pipeline.CameraCapturePipeline;

test "fw_drv_camera end-to-end camera bringup + AF lock on shared IIC1_CAM mock bus" {
    const std = @import("std");
    var mock_i2c: bus.MockI2cBus = .{};
    var pwr_en: bus.MockGpioPin = .{};
    var pwup: bus.MockGpioPin = .{};
    var clk: bus.MockClock = .{};
    var flash: bus.MockFlashAssist = .{};

    // Seed IMX708 chip ID on 0x1A while DW9807 shares bus at 0x0C
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id, 0x07);
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id + 1, 0x08);

    var sensor = Imx708.init(.{
        .i2c = mock_i2c.bus(),
        .clock = clk.clock(),
        .pwr_en = pwr_en.pin(),
        .pwup = pwup.pin(),
    });
    var vcm = Dw9807.init(mock_i2c.bus(), clk.clock());

    try sensor.powerOn();
    try std.testing.expectEqual(@as(u16, 0x0708), try sensor.verifyChipId());
    try sensor.configureMode(.binned_2304x1296);
    try sensor.startStreaming();
    try vcm.wake(.{ .sac_mode = .sac3, .ring_enable = true });

    var af = try AfController.init(&vcm, clk.clock(), flash.assist(), .{ .settle_ms = 10 });
    try af.startSingleShot(30);
    try std.testing.expect(flash.enabled);

    clk.delayMs(10);
    _ = try af.step(.{ .contrast_score = 900, .pdaf = .{ .phase_q4 = 0, .confidence = 200, .valid_zones = 4 } });
    clk.delayMs(10);
    try std.testing.expectEqual(af_controller.State.locked, try af.step(.{
        .contrast_score = 910,
        .pdaf = .{ .phase_q4 = 0, .confidence = 210, .valid_zones = 4 },
    }));
    try std.testing.expect(!flash.enabled);

    try vcm.powerDown();
    try sensor.powerOff();
}
