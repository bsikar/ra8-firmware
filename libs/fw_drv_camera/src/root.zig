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
pub const burst_timelapse = @import("burst_timelapse.zig");
pub const ae_awb_guard = @import("ae_awb_guard.zig");
pub const jpeg_budget = @import("jpeg_budget.zig");
pub const fault_recovery = @import("fault_recovery.zig");

pub const Imx708 = imx708.Imx708;
pub const Dw9807 = dw9807.Dw9807;
pub const AfController = af_controller.AfController;
pub const AeController = exposure.AeController;
pub const CameraCapturePipeline = burst_pipeline.CameraCapturePipeline;
pub const CaptureSessionFsm = burst_timelapse.CaptureSessionFsm;
pub const AeAwbCoordinator = ae_awb_guard.AeAwbCoordinator;
pub const JpegRateController = jpeg_budget.RateController;
pub const SensorHealthMonitor = fault_recovery.SensorHealthMonitor;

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

test "fw_drv_camera Phase 4 burst session + AE/AWB convergence + JPEG budget + recovery" {
    const std = @import("std");
    var session = try CaptureSessionFsm.init(.{
        .mode = .burst,
        .target_frames = 2,
        .min_inter_frame_ms = 100,
        .max_warmup_frames = 4,
    });
    var coord = try AeAwbCoordinator.init(.{
        .required_stable_frames = 2,
        .flicker = .{ .mode = .force_60hz },
    });
    var mon = try SensorHealthMonitor.init(.{ .max_frozen_frames = 4, .hash_sample_step = 4 });
    var rc = try JpegRateController.init(.{
        .target_max_bytes = 2048,
        .min_quality = 25,
        .max_quality = 90,
        .initial_quality = 85,
    });

    try session.start(0, true);
    const geom = imx708.Mode.binned_1536x864.geometry();

    // Warm up AE/AWB to convergence.
    var t_ms: u32 = 0;
    while (session.state == .warming_up) : (t_ms += 33) {
        try std.testing.expectEqual(burst_timelapse.Action.settle_preview, session.poll(t_ms));
        const res = coord.step(
            .{ .mean_luma = 120, .weighted_luma = 120 },
            .{ .mean_r = 120, .mean_g = 120, .mean_b = 120, .valid_quads = 32, .rejected_quads = 0 },
            0,
            .off,
            geom,
        );
        try session.reportWarmupFrame(res.joint_converged);
    }

    // Capture 2 frames within JPEG size budget while monitoring frame health.
    var rgb: [16 * 16 * 3]u8 = undefined;
    var jpeg_out: [2048]u8 = undefined;
    for (0..2) |idx| {
        const act = session.poll(t_ms);
        try std.testing.expectEqual(@as(u32, @intCast(idx)), act.capture.frame_index);
        for (0..rgb.len) |i| rgb[i] = @truncate((i * 17 + idx * 53) & 0xFF);
        try std.testing.expectEqual(fault_recovery.FaultKind.none, mon.observeFrame(&rgb).fault);
        const enc = try rc.encodeRgb(&rgb, 16, 16, 16 * 3, &jpeg_out);
        try std.testing.expect(enc.encoded_bytes <= 2048);
        try session.reportCaptureSuccess(t_ms);
        t_ms += 100;
    }
    try std.testing.expectEqual(burst_timelapse.Action.completed, session.poll(t_ms));
    try std.testing.expectEqual(@as(u32, 2), rc.frames_encoded);
}
