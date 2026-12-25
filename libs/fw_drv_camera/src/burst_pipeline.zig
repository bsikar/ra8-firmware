//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified zero-heap `CameraCapturePipeline` composing:
//! `Imx708` (`0x1A`) + `Dw9807` (`0x0C`) + `FlashDriver` (`TPS61052` `0x33` hook) +
//! `AfController` + `AeController` + `isp` + `jpeg_encoder` + `exif`.
//!
//! End-to-end flow:
//! 1. `open()`: strict `PWUP` sequencing -> `0x0708` chip ID verify -> VCM wake -> stream
//! 2. `previewFrame()`: 2×2 Bayer preview bin -> 3×3 sharpen -> 16-gray 4-bpp E-Ink frame + AE tick
//! 3. `tapToFocus()`: hybrid PDAF/contrast `AfController` + `Dw9807` sweep (with safe torch assist)
//! 4. `capturePhoto()`: optional `TPS61052` pre-fire AE -> strobe capture -> bilinear RGB ->
//!    baseline YCbCr 4:2:0 JPEG + EXIF APP1 + grayscale thumbnail JPEG
//! 5. Guaranteed reverse-order rail shutdown (`flash off -> stop stream -> VCM power-down ->
//!    sensor PWUP/PWR_EN off`) on every error path and explicit `safeShutdown()`.

const std = @import("std");
const bus_mod = @import("bus.zig");
const imx708 = @import("imx708.zig");
const dw9807 = @import("dw9807.zig");
const af_controller = @import("af_controller.zig");
const isp = @import("isp.zig");
const exposure = @import("exposure.zig");
const jpeg_encoder = @import("jpeg_encoder.zig");
const exif = @import("exif.zig");

/// Errors returned by `FlashDriver` implementations (e.g. `fw_drv_display.tps61052`).
pub const FlashError = error{
    ThermalLockout,
    CooldownActive,
    HardwareFault,
    IoError,
};

/// Zero-dep flash/torch controller trait matching `fw_drv_display.tps61052.Driver`.
pub const FlashDriver = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        enableTorch: *const fn (ctx: *anyopaque, requested_ma: u16) FlashError!u16,
        triggerFlash: *const fn (ctx: *anyopaque, requested_ma: u16, duration_ms: u16) FlashError!u16,
        shutdown: *const fn (ctx: *anyopaque) void,
    };

    pub fn enableTorch(self: FlashDriver, requested_ma: u16) FlashError!u16 {
        return self.vtable.enableTorch(self.ctx, requested_ma);
    }

    pub fn triggerFlash(self: FlashDriver, requested_ma: u16, duration_ms: u16) FlashError!u16 {
        return self.vtable.triggerFlash(self.ctx, requested_ma, duration_ms);
    }

    pub fn shutdown(self: FlashDriver) void {
        self.vtable.shutdown(self.ctx);
    }
};

/// Errors returned by low-level MIPI CSI-2 / `VIN0` frame capture hooks.
pub const GrabError = error{
    CaptureTimeout,
    DmaFault,
    BufferTooSmall,
    SensorNotStreaming,
};

/// Zero-heap raw 8-bit Bayer frame capture trait (binds to RA8P1 `VIN0` or host mock).
pub const FrameGrabber = struct {
    ctx: *anyopaque,
    grabBayerFn: *const fn (ctx: *anyopaque, dst_bayer: []u8, width: u16, height: u16) GrabError!void,

    pub fn grabBayer(self: FrameGrabber, dst_bayer: []u8, width: u16, height: u16) GrabError!void {
        return self.grabBayerFn(self.ctx, dst_bayer, width, height);
    }
};

/// Focus sharpness / PDAF sample hook used during `tapToFocus`.
pub const FocusProbe = struct {
    ctx: *anyopaque,
    sampleFn: *const fn (ctx: *anyopaque, vcm_code: u16) GrabError!af_controller.FrameMetric,

    pub fn sample(self: FocusProbe, vcm_code: u16) GrabError!af_controller.FrameMetric {
        return self.sampleFn(self.ctx, vcm_code);
    }
};

/// Flash firing policy during `capturePhoto`.
pub const FlashMode = enum(u8) {
    off,
    auto,
    force_on,
};

/// Pipeline configuration.
pub const Config = struct {
    sensor_mode: imx708.Mode = .binned_1536x864,
    bayer_pattern: isp.BayerPattern = .rggb,
    wb: isp.WbGains = .{},
    preview_sharpen_q4: u8 = 6,
    tone: isp.ToneConfig = .{},
    ae: exposure.Config = .{},
    af: af_controller.AfConfig = .{},
    vcm_sac: dw9807.SacConfig = .{},
    /// Default `TPS61052` pre-flash torch current (mA, <= 100 mA board budget).
    preflash_torch_ma: u16 = 100,
    /// Default `TPS61052` main flash strobe current (mA, <= 500 mA board budget).
    main_flash_ma: u16 = 500,
    /// Default `TPS61052` strobe duration (ms, <= 200 ms board budget).
    main_flash_ms: u16 = 200,
    /// Settle delay (ms) after enabling pre-flash torch before metering.
    preflash_settle_ms: u32 = 15,
};

/// Parameters for a single still capture.
pub const CaptureRequest = struct {
    /// Raw Bayer frame width and height (must be even, >= 2).
    bayer_width: u16,
    bayer_height: u16,
    jpeg_quality: u8 = 82,
    thumb_quality: u8 = 70,
    flash_mode: FlashMode = .auto,
    orientation: exif.Orientation = .normal,
    timestamp: [exif.timestamp_len]u8 = "2026:12:25 00:00:00".*,
    temp_c: i8 = 25,
    shutdown_after_capture: bool = true,
};

/// Caller-provided zero-heap scratch and output slices for `capturePhoto`.
pub const CaptureBuffers = struct {
    /// Raw 8-bit Bayer buffer (`>= bayer_width * bayer_height`).
    bayer: []u8,
    /// Full-resolution demosaiced RGB888 buffer (`>= bayer_width * bayer_height * 3`).
    rgb: []u8,
    /// Half-resolution luma scratch (`>= (bayer_width/2) * (bayer_height/2)`) for metering & thumbnail.
    half_luma: []u8,
    /// Intermediate raw JPEG scratch before EXIF APP1 injection.
    raw_jpeg: []u8,
    /// Final baseline YCbCr 4:2:0 JPEG + EXIF APP1 output buffer.
    out_jpeg: []u8,
    /// Grayscale thumbnail JPEG (`(bayer_width/2) × (bayer_height/2)`) output buffer.
    out_thumb_jpeg: []u8,
};

/// Result summary of a single E-Ink viewfinder preview tick.
pub const PreviewResult = struct {
    preview_width: u16,
    preview_height: u16,
    metering: exposure.MeteringStats,
    ae: ?exposure.AeDecision,
};

/// Result summary of a completed photo capture.
pub const CaptureResult = struct {
    jpeg_len: usize,
    thumb_jpeg_len: usize,
    flash_fired: bool,
    effective_flash_ma: u16,
    locked_vcm_code: u16,
    exposure_us: u32,
    iso: u16,
};

/// Pipeline error union.
pub const Error = error{
    NotOpen,
    InvalidConfig,
    FocusFailed,
} || imx708.Error || af_controller.Error ||
    exposure.Error || isp.Error || jpeg_encoder.Error || exif.Error ||
    FlashError || GrabError;

/// Unified camera capture pipeline with guaranteed reverse-order rail shutdown.
pub const CameraCapturePipeline = struct {
    sensor: *imx708.Imx708,
    vcm: *dw9807.Dw9807,
    grabber: FrameGrabber,
    clock: bus_mod.Clock,
    flash: ?FlashDriver = null,
    config: Config = .{},

    ae: exposure.AeController = undefined,
    af: af_controller.AfController = undefined,
    tone_curve: isp.ToneCurve = isp.ToneCurve.identity(),
    is_open: bool = false,
    last_needs_flash: bool = false,
    shutdown_count: u32 = 0,

    /// Power on rails in forward order, verify `IMX708` chip ID `0x0708`,
    /// wake `DW9807`, initialize AE/AF/ISP state, and enter MIPI streaming.
    /// Automatically executes `safeShutdown()` on any error.
    pub fn open(self: *CameraCapturePipeline) Error!void {
        self.ae = try exposure.AeController.init(self.config.ae);
        self.af = try af_controller.AfController.init(self.vcm, self.clock, null, self.config.af);
        self.tone_curve = try isp.ToneCurve.init(self.config.tone);

        errdefer self.safeShutdown();

        try self.sensor.powerOn();
        _ = try self.sensor.verifyChipId();
        try self.sensor.configureMode(self.config.sensor_mode);
        try self.vcm.wake(self.config.vcm_sac);
        try self.sensor.startStreaming();
        self.is_open = true;
    }

    /// Execute one 8 Hz E-Ink viewfinder preview tick:
    /// grab Bayer -> 2×2 preview bin -> 3×3 sharpen -> 16-gray 4-bpp -> closed-loop AE.
    pub fn previewFrame(
        self: *CameraCapturePipeline,
        bayer_width: u16,
        bayer_height: u16,
        bayer_buf: []u8,
        luma_a: []u8,
        luma_b: ?[]u8,
        eink_4bpp_out: []u8,
        eink_stride: usize,
        run_ae: bool,
    ) Error!PreviewResult {
        if (!self.is_open) return error.NotOpen;
        if (bayer_width < 2 or bayer_height < 2 or (bayer_width & 1) != 0 or (bayer_height & 1) != 0) {
            return error.InvalidDimensions;
        }
        errdefer self.safeShutdown();

        try self.grabber.grabBayer(bayer_buf, bayer_width, bayer_height);
        try isp.bayerToEinkPreview4bpp(
            bayer_buf,
            bayer_width,
            bayer_height,
            bayer_width,
            self.config.bayer_pattern,
            self.config.wb,
            self.config.preview_sharpen_q4,
            &self.tone_curve,
            luma_a,
            luma_b,
            eink_4bpp_out,
            eink_stride,
        );

        const pw: u16 = bayer_width / 2;
        const ph: u16 = bayer_height / 2;
        const metering = try exposure.computeMeteringStats(luma_a, pw, ph, pw, 245, 16);
        var ae_dec: ?exposure.AeDecision = null;
        if (run_ae) {
            const dec = try self.ae.stepAndApply(self.sensor, metering);
            self.last_needs_flash = dec.needs_flash;
            ae_dec = dec;
        }
        return .{
            .preview_width = pw,
            .preview_height = ph,
            .metering = metering,
            .ae = ae_dec,
        };
    }

    /// Run closed-loop tap-to-focus sweep on `DW9807` using `AfController`.
    /// Optional torch AF-assist is guaranteed off on exit or error.
    pub fn tapToFocus(
        self: *CameraCapturePipeline,
        probe: FocusProbe,
        low_light: bool,
        max_steps: u16,
    ) Error!u16 {
        if (!self.is_open) return error.NotOpen;
        errdefer self.safeShutdown();

        var torch_on = false;
        defer if (torch_on) {
            if (self.flash) |fl| fl.shutdown();
        };

        if (low_light) {
            if (self.flash) |fl| {
                _ = fl.enableTorch(self.config.preflash_torch_ma) catch 0;
                torch_on = true;
            }
        }

        const scene_luma: u8 = if (low_light) 0 else 255;
        try self.af.startSingleShot(scene_luma);
        var steps: u16 = 0;
        while (steps < max_steps) : (steps += 1) {
            self.clock.delayMs(self.config.af.settle_ms);
            const obs = try probe.sample(self.vcm.position);
            const st = try self.af.step(obs);
            if (st == .locked) return self.vcm.position;
            if (st == .failed) return error.FocusFailed;
        }
        return self.vcm.position;
    }

    /// Capture a full-resolution still photo with optional `TPS61052` pre-fire AE,
    /// bilinear RGB demosaic, YCbCr 4:2:0 JPEG + EXIF APP1, and grayscale thumbnail.
    /// Guarantees reverse-order rail shutdown on ANY error path.
    pub fn capturePhoto(
        self: *CameraCapturePipeline,
        req: CaptureRequest,
        bufs: *CaptureBuffers,
    ) Error!CaptureResult {
        if (!self.is_open) return error.NotOpen;
        if (req.bayer_width < 2 or req.bayer_height < 2 or
            (req.bayer_width & 1) != 0 or (req.bayer_height & 1) != 0)
        {
            return error.InvalidDimensions;
        }

        // Strict safety guarantee: any failure mid-capture powers down flash, stream, VCM, and sensor.
        errdefer self.safeShutdown();

        const pw: u16 = req.bayer_width / 2;
        const ph: u16 = req.bayer_height / 2;
        const geom = self.sensor.mode.geometry();

        const use_flash = (self.flash != null) and switch (req.flash_mode) {
            .off => false,
            .force_on => true,
            .auto => self.last_needs_flash,
        };

        var flash_fired = false;
        var eff_flash_ma: u16 = 0;
        var capture_exp_us = self.ae.exposure_us;
        var capture_gain_milli = self.ae.ana_gain_milli;

        if (use_flash) {
            const fl = self.flash.?;
            // 1. Ambient metering frame.
            try self.grabber.grabBayer(bufs.bayer, req.bayer_width, req.bayer_height);
            try isp.demosaicPreview2x2Luma(
                bufs.bayer,
                req.bayer_width,
                req.bayer_height,
                req.bayer_width,
                self.config.bayer_pattern,
                self.config.wb,
                bufs.half_luma,
                pw,
            );
            const amb = try exposure.computeMeteringStats(bufs.half_luma, pw, ph, pw, 245, 16);

            // 2. Pre-flash torch metering frame (guaranteed shut off on scope exit).
            const pre_ma = try fl.enableTorch(self.config.preflash_torch_ma);
            {
                defer fl.shutdown();
                self.clock.delayMs(self.config.preflash_settle_ms);
                try self.grabber.grabBayer(bufs.bayer, req.bayer_width, req.bayer_height);
            }
            try isp.demosaicPreview2x2Luma(
                bufs.bayer,
                req.bayer_width,
                req.bayer_height,
                req.bayer_width,
                self.config.bayer_pattern,
                self.config.wb,
                bufs.half_luma,
                pw,
            );
            const pre = try exposure.computeMeteringStats(bufs.half_luma, pw, ph, pw, 245, 16);

            // 3. Scale exposure/gain for main flash strobe & apply atomically to IMX708.
            const flash_plan = self.ae.computeFlashCapturePlan(
                amb,
                pre,
                pre_ma,
                self.config.main_flash_ma,
                geom,
            );
            try self.sensor.applyAeUpdate(flash_plan.update);
            capture_exp_us = flash_plan.capture_exposure_us;
            capture_gain_milli = flash_plan.capture_ana_gain_milli;

            // 4. Fire TPS61052 main flash strobe during capture and extinguish immediately.
            eff_flash_ma = try fl.triggerFlash(flash_plan.effective_flash_ma, self.config.main_flash_ms);
            flash_fired = true;
            {
                defer fl.shutdown();
                try self.grabber.grabBayer(bufs.bayer, req.bayer_width, req.bayer_height);
            }
        } else {
            try self.grabber.grabBayer(bufs.bayer, req.bayer_width, req.bayer_height);
        }

        // 5. Full-resolution bilinear demosaic -> baseline YCbCr 4:2:0 JPEG.
        const rgb_stride = @as(usize, req.bayer_width) * 3;
        try isp.demosaicBilinearRgb(
            bufs.bayer,
            req.bayer_width,
            req.bayer_height,
            req.bayer_width,
            self.config.bayer_pattern,
            self.config.wb,
            bufs.rgb,
            rgb_stride,
        );
        const raw_jpg_len = try jpeg_encoder.encodeRgbYCbCr420(
            bufs.rgb,
            req.bayer_width,
            req.bayer_height,
            rgb_stride,
            req.jpeg_quality,
            bufs.raw_jpeg,
        );

        // 6. Build and inject EXIF APP1 metadata.
        const locked_vcm_code = self.vcm.position;
        const iso_u32 = (@as(u32, 100) * capture_gain_milli) / 1000;
        const iso: u16 = @intCast(std.math.clamp(iso_u32, 100, 6400));
        const meta = exif.ExifMetadata{
            .orientation = req.orientation,
            .timestamp = req.timestamp,
            .exposure_us = capture_exp_us,
            .iso = iso,
            .af_vcm_code = locked_vcm_code,
            .flash_fired = flash_fired,
            .flash_ma = eff_flash_ma,
            .temp_c = req.temp_c,
        };
        const final_jpg_len = try exif.injectIntoJpeg(bufs.raw_jpeg[0..raw_jpg_len], &meta, bufs.out_jpeg);

        // 7. Encode fast grayscale thumbnail JPEG.
        try isp.demosaicPreview2x2Luma(
            bufs.bayer,
            req.bayer_width,
            req.bayer_height,
            req.bayer_width,
            self.config.bayer_pattern,
            self.config.wb,
            bufs.half_luma,
            pw,
        );
        const thumb_len = try jpeg_encoder.encodeGrayscale(
            bufs.half_luma,
            pw,
            ph,
            pw,
            req.thumb_quality,
            bufs.out_thumb_jpeg,
        );

        if (req.shutdown_after_capture) {
            self.safeShutdown();
        }

        return .{
            .jpeg_len = final_jpg_len,
            .thumb_jpeg_len = thumb_len,
            .flash_fired = flash_fired,
            .effective_flash_ma = eff_flash_ma,
            .locked_vcm_code = locked_vcm_code,
            .exposure_us = capture_exp_us,
            .iso = iso,
        };
    }

    /// Guaranteed non-failing reverse-order hardware rail shutdown:
    /// 1. `TPS61052` flash/torch off
    /// 2. `IMX708` stop streaming
    /// 3. `DW9807` VCM power-down
    /// 4. `IMX708` power-off (`PWUP` LOW -> `CAM_PWR_EN` LOW)
    pub fn safeShutdown(self: *CameraCapturePipeline) void {
        if (self.flash) |fl| fl.shutdown();
        if (self.sensor.powered and self.sensor.streaming) {
            self.sensor.stopStreaming() catch {};
        }
        if (self.sensor.powered) {
            self.vcm.powerDown() catch {};
            self.sensor.powerOff() catch {};
        }
        self.is_open = false;
        self.shutdown_count += 1;
    }
};

const MockFlash = struct {
    active: bool = false,
    torch_calls: u32 = 0,
    strobe_calls: u32 = 0,
    shutdown_calls: u32 = 0,
    last_ma: u16 = 0,
    fail_strobe: ?FlashError = null,

    fn driver(self: *MockFlash) FlashDriver {
        return .{
            .ctx = self,
            .vtable = &.{
                .enableTorch = enableTorchImpl,
                .triggerFlash = triggerFlashImpl,
                .shutdown = shutdownImpl,
            },
        };
    }

    fn enableTorchImpl(ctx: *anyopaque, ma: u16) FlashError!u16 {
        const self: *MockFlash = @ptrCast(@alignCast(ctx));
        self.torch_calls += 1;
        self.active = true;
        self.last_ma = @min(ma, 100);
        return self.last_ma;
    }

    fn triggerFlashImpl(ctx: *anyopaque, ma: u16, _: u16) FlashError!u16 {
        const self: *MockFlash = @ptrCast(@alignCast(ctx));
        if (self.fail_strobe) |err| return err;
        self.strobe_calls += 1;
        self.active = true;
        self.last_ma = @min(ma, 500);
        return self.last_ma;
    }

    fn shutdownImpl(ctx: *anyopaque) void {
        const self: *MockFlash = @ptrCast(@alignCast(ctx));
        self.shutdown_calls += 1;
        self.active = false;
    }
};

const MockGrabber = struct {
    calls: u32 = 0,
    fail_on_call: ?u32 = null,
    flash: *const MockFlash,

    fn interface(self: *MockGrabber) FrameGrabber {
        return .{ .ctx = self, .grabBayerFn = grabImpl };
    }

    fn grabImpl(ctx: *anyopaque, dst: []u8, width: u16, height: u16) GrabError!void {
        const self: *MockGrabber = @ptrCast(@alignCast(ctx));
        self.calls += 1;
        if (self.fail_on_call) |n| {
            if (self.calls == n) return error.DmaFault;
        }
        if (dst.len < @as(usize, width) * height) return error.BufferTooSmall;
        // Brighter scene whenever mock flash/torch is active.
        const boost: u8 = if (self.flash.active) 80 else 0;
        for (0..height) |y| {
            for (0..width) |x| {
                const grad: u8 = @intCast(((x * 7 + y * 9) * 140) / @max(@as(usize, 1), (width - 1) * 7 + (height - 1) * 9));
                dst[y * width + x] = grad +| 20 +| boost;
            }
        }
    }
};

test "burst_pipeline runs E-Ink preview -> tap-to-focus -> flash pre-fire AE -> JPEG+EXIF -> thumbnail -> rail shutdown" {
    var mock_i2c: bus_mod.MockI2cBus = .{};
    var pwr_en: bus_mod.MockGpioPin = .{};
    var pwup: bus_mod.MockGpioPin = .{};
    var clk: bus_mod.MockClock = .{};
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id, 0x07);
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id + 1, 0x08);

    var sensor = imx708.Imx708.init(.{
        .i2c = mock_i2c.bus(),
        .clock = clk.clock(),
        .pwr_en = pwr_en.pin(),
        .pwup = pwup.pin(),
    });
    var vcm = dw9807.Dw9807.init(mock_i2c.bus(), clk.clock());
    var flash = MockFlash{};
    var grabber = MockGrabber{ .flash = &flash };

    var pipe = CameraCapturePipeline{
        .sensor = &sensor,
        .vcm = &vcm,
        .grabber = grabber.interface(),
        .clock = clk.clock(),
        .flash = flash.driver(),
    };
    try pipe.open();
    try std.testing.expect(pipe.is_open and sensor.powered and sensor.streaming);

    // 1. E-Ink 4-bpp viewfinder preview tick.
    const w: u16 = 32;
    const h: u16 = 24;
    var bayer: [w * h]u8 = undefined;
    var luma_a: [(w / 2) * (h / 2)]u8 = undefined;
    var luma_b: [(w / 2) * (h / 2)]u8 = undefined;
    const stride4 = comptime isp.packedGray4Stride(w / 2);
    var preview4: [(h / 2) * stride4]u8 = undefined;

    const pv = try pipe.previewFrame(w, h, &bayer, &luma_a, &luma_b, &preview4, stride4, true);
    try std.testing.expectEqual(@as(u16, 16), pv.preview_width);
    try std.testing.expectEqual(@as(u16, 12), pv.preview_height);
    try std.testing.expect(pv.ae != null);

    // 2. Tap-to-focus with unimodal peak at VCM code 500.
    const probe = FocusProbe{
        .ctx = &vcm,
        .sampleFn = struct {
            fn f(_: *anyopaque, code: u16) GrabError!af_controller.FrameMetric {
                const dist: i32 = @as(i32, code) - 500;
                const score: u32 = @intCast(@max(1, 5000 - @abs(dist) * 8));
                return .{ .contrast_score = score };
            }
        }.f,
    };
    const locked = try pipe.tapToFocus(probe, false, 64);
    try std.testing.expect(locked >= 450 and locked <= 550);

    // 3. Full still capture with forced flash pre-fire AE -> JPEG+EXIF -> thumbnail -> auto rail shutdown.
    var rgb: [w * h * 3]u8 = undefined;
    var raw_jpg: [8192]u8 = undefined;
    var out_jpg: [8192]u8 = undefined;
    var thumb_jpg: [4096]u8 = undefined;
    var bufs = CaptureBuffers{
        .bayer = &bayer,
        .rgb = &rgb,
        .half_luma = &luma_a,
        .raw_jpeg = &raw_jpg,
        .out_jpeg = &out_jpg,
        .out_thumb_jpeg = &thumb_jpg,
    };
    const cap = try pipe.capturePhoto(.{
        .bayer_width = w,
        .bayer_height = h,
        .flash_mode = .force_on,
        .orientation = .rot90_cw,
        .timestamp = "2026:12:25 04:40:00".*,
        .temp_c = 27,
        .shutdown_after_capture = true,
    }, &bufs);

    try std.testing.expect(cap.jpeg_len > 200);
    try std.testing.expect(cap.thumb_jpeg_len > 100);
    try std.testing.expect(cap.flash_fired);
    try std.testing.expectEqual(@as(u16, 500), cap.effective_flash_ma);
    try std.testing.expectEqual(@as(u32, 1), flash.torch_calls);
    try std.testing.expectEqual(@as(u32, 1), flash.strobe_calls);
    try std.testing.expect(!flash.active);

    // Verify embedded EXIF matches capture state.
    const meta = try exif.extractFromJpeg(out_jpg[0..cap.jpeg_len]);
    try std.testing.expectEqual(exif.Orientation.rot90_cw, meta.orientation);
    try std.testing.expectEqual(cap.locked_vcm_code, meta.af_vcm_code);
    try std.testing.expect(meta.flash_fired);
    try std.testing.expectEqual(@as(u16, 500), meta.flash_ma);
    try std.testing.expectEqual(@as(i8, 27), meta.temp_c);

    // Reverse-order rail shutdown left flash, stream, VCM, PWUP, and CAM_PWR_EN safely OFF.
    try std.testing.expect(!pipe.is_open);
    try std.testing.expect(!sensor.powered);
    try std.testing.expect(!sensor.streaming);
    try std.testing.expectEqual(bus_mod.GpioLevel.low, pwup.level);
    try std.testing.expectEqual(bus_mod.GpioLevel.low, pwr_en.level);
    try std.testing.expect(vcm.powered_down);
}

test "burst_pipeline guarantees reverse-order rail shutdown on mid-capture DMA and flash faults" {
    var mock_i2c: bus_mod.MockI2cBus = .{};
    var pwr_en: bus_mod.MockGpioPin = .{};
    var pwup: bus_mod.MockGpioPin = .{};
    var clk: bus_mod.MockClock = .{};
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id, 0x07);
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id + 1, 0x08);

    var sensor = imx708.Imx708.init(.{
        .i2c = mock_i2c.bus(),
        .clock = clk.clock(),
        .pwr_en = pwr_en.pin(),
        .pwup = pwup.pin(),
    });
    var vcm = dw9807.Dw9807.init(mock_i2c.bus(), clk.clock());
    var flash = MockFlash{};
    var grabber = MockGrabber{ .flash = &flash, .fail_on_call = 3 }; // fail right during strobe grab!

    var pipe = CameraCapturePipeline{
        .sensor = &sensor,
        .vcm = &vcm,
        .grabber = grabber.interface(),
        .clock = clk.clock(),
        .flash = flash.driver(),
    };
    try pipe.open();

    const w: u16 = 16;
    const h: u16 = 16;
    var bayer: [w * h]u8 = undefined;
    var rgb: [w * h * 3]u8 = undefined;
    var half_luma: [(w / 2) * (h / 2)]u8 = undefined;
    var raw_jpg: [4096]u8 = undefined;
    var out_jpg: [4096]u8 = undefined;
    var thumb_jpg: [2048]u8 = undefined;
    var bufs = CaptureBuffers{
        .bayer = &bayer,
        .rgb = &rgb,
        .half_luma = &half_luma,
        .raw_jpeg = &raw_jpg,
        .out_jpeg = &out_jpg,
        .out_thumb_jpeg = &thumb_jpg,
    };

    try std.testing.expectError(error.DmaFault, pipe.capturePhoto(.{
        .bayer_width = w,
        .bayer_height = h,
        .flash_mode = .force_on,
        .shutdown_after_capture = false,
    }, &bufs));

    // Even with shutdown_after_capture=false, DmaFault triggered full reverse-order shutdown!
    try std.testing.expect(!flash.active);
    try std.testing.expect(!pipe.is_open);
    try std.testing.expect(!sensor.powered);
    try std.testing.expect(!sensor.streaming);
    try std.testing.expectEqual(bus_mod.GpioLevel.low, pwup.level);
    try std.testing.expectEqual(bus_mod.GpioLevel.low, pwr_en.level);
    try std.testing.expect(vcm.powered_down);

    // Case 2: ThermalLockout from flash strobe also triggers full reverse-order rail shutdown.
    grabber.fail_on_call = null;
    flash.fail_strobe = error.ThermalLockout;
    try pipe.open();
    try std.testing.expectError(error.ThermalLockout, pipe.capturePhoto(.{
        .bayer_width = w,
        .bayer_height = h,
        .flash_mode = .force_on,
        .shutdown_after_capture = false,
    }, &bufs));
    try std.testing.expect(!flash.active);
    try std.testing.expect(!sensor.powered);
    try std.testing.expectEqual(bus_mod.GpioLevel.low, pwr_en.level);
    try std.testing.expect(vcm.powered_down);

    // Case 3: Chip ID mismatch during open() also rolls back rails cleanly.
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id, 0xFF);
    try std.testing.expectError(error.UnexpectedChipId, pipe.open());
    try std.testing.expect(!pipe.is_open);
    try std.testing.expect(!sensor.powered);
    try std.testing.expectEqual(bus_mod.GpioLevel.low, pwup.level);
    try std.testing.expectEqual(bus_mod.GpioLevel.low, pwr_en.level);
}
