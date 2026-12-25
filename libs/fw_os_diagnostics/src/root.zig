//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_os_diagnostics`: standalone, zero-dependency, freestanding-compatible
//! pure-Zig hardware bringup, manufacturing POST, burn-in soak runner,
//! CRC-32 `'MFG1'` certificate, black-box flight recorder, thermal/rail
//! telemetry, and boot-metrics library for Cortex-M85 / M33.

const std = @import("std");

pub const suite = @import("suite.zig");
pub const telemetry_export = @import("telemetry_export.zig");
pub const burnin = @import("burnin.zig");
pub const flight_recorder = @import("flight_recorder.zig");
pub const support_bundle = @import("support_bundle.zig");
pub const thermal_telemetry = @import("thermal_telemetry.zig");
pub const boot_metrics = @import("boot_metrics.zig");

pub const StageId = suite.StageId;
pub const StageOutcome = suite.StageOutcome;
pub const StageDetail = suite.StageDetail;
pub const StageResult = suite.StageResult;
pub const ProbeTable = suite.ProbeTable;
pub const SuiteConfig = suite.SuiteConfig;
pub const SuiteReport = suite.SuiteReport;
pub const SuiteRunner = suite.SuiteRunner;
pub const Clock = suite.Clock;
pub const MockClock = suite.MockClock;

pub const EinkLayout = telemetry_export.EinkLayout;
pub const MfgCertificate = telemetry_export.MfgCertificate;
pub const ExportError = telemetry_export.ExportError;

pub const BurnInConfig = burnin.BurnInConfig;
pub const BurnInReport = burnin.BurnInReport;
pub const BurnInRunner = burnin.BurnInRunner;
pub const StressHooks = burnin.StressHooks;
pub const StopReason = burnin.StopReason;

pub const EventDomain = flight_recorder.EventDomain;
pub const Severity = flight_recorder.Severity;
pub const FlightEvent = flight_recorder.FlightEvent;
pub const FlightRecorder = flight_recorder.FlightRecorder;
pub const DefaultFlightRecorder = flight_recorder.DefaultFlightRecorder;

pub const CrashSummary = support_bundle.CrashSummary;
pub const SupportBundleInput = support_bundle.SupportBundleInput;
pub const BundleExportStats = support_bundle.BundleExportStats;

pub const ThermalZone = thermal_telemetry.ThermalZone;
pub const ThermalSample = thermal_telemetry.ThermalSample;
pub const ZoneTrendRing = thermal_telemetry.ZoneTrendRing;
pub const ThrottleLevel = thermal_telemetry.ThrottleLevel;
pub const SkinBudgetConfig = thermal_telemetry.SkinBudgetConfig;
pub const SkinStatus = thermal_telemetry.SkinStatus;
pub const SkinThrottleTracker = thermal_telemetry.SkinThrottleTracker;
pub const RailId = thermal_telemetry.RailId;
pub const DroopBucket = thermal_telemetry.DroopBucket;
pub const RailDroopHistogram = thermal_telemetry.RailDroopHistogram;
pub const ThermalTelemetry = thermal_telemetry.ThermalTelemetry;

pub const BootStage = boot_metrics.BootStage;
pub const StageTiming = boot_metrics.StageTiming;
pub const BootTimingLedger = boot_metrics.BootTimingLedger;
pub const ResetReason = boot_metrics.ResetReason;
pub const ResetReasonCounters = boot_metrics.ResetReasonCounters;
pub const HealthGrade = boot_metrics.HealthGrade;
pub const WatchdogHealth = boot_metrics.WatchdogHealth;
pub const WatchdogMarginScorer = boot_metrics.WatchdogMarginScorer;

test {
    _ = suite;
    _ = telemetry_export;
    _ = burnin;
    _ = flight_recorder;
    _ = support_bundle;
    _ = thermal_telemetry;
    _ = boot_metrics;
}

test "end-to-end manufacturing bringup, burn-in soak, MFG1 seal, JSON and E-Ink export" {
    var clk = MockClock{};
    const Ctx = struct {
        vcom_mv: i32 = -1_880,
        temp_mc: i32 = 33_500,
    };
    var ctx = Ctx{};
    var probes = ProbeTable{ .ctx = &ctx };
    probes.set(.power_rails, struct {
        fn p(_: *anyopaque, d: *StageDetail) StageOutcome {
            return suite.validatePowerRails(.{
                .vcc_3v3_mv = 3_300,
                .vcc_1v8_mv = 1_800,
                .vcc_sdram_mv = 3_300,
                .audio_aux_pg = true,
                .hv_desk_off = true,
            }, d);
        }
    }.p);
    probes.set(.charger_fuel_gauge, struct {
        fn p(_: *anyopaque, d: *StageDetail) StageOutcome {
            return suite.checkRangeI32(3_960, 3_000, 4_450, "BQ25895 OK", "VBAT OOR", d);
        }
    }.p);
    probes.set(.usb_pd, struct {
        fn p(_: *anyopaque, d: *StageDetail) StageOutcome {
            return suite.checkRangeI32(9_000, 4_750, 20_500, "PD 9V", "PD fault", d);
        }
    }.p);
    probes.set(.thermal, struct {
        fn p(ptr: *anyopaque, d: *StageDetail) StageOutcome {
            const c: *Ctx = @ptrCast(@alignCast(ptr));
            return suite.validateThermalZone(c.temp_mc, false, d);
        }
    }.p);
    probes.set(.audio_post, struct {
        fn p(_: *anyopaque, d: *StageDetail) StageOutcome {
            d.measured_i32 = 0x3F;
            d.setNote("audio POST 0x3F");
            return .pass;
        }
    }.p);
    probes.set(.epd_vcom, struct {
        fn p(ptr: *anyopaque, d: *StageDetail) StageOutcome {
            const c: *Ctx = @ptrCast(@alignCast(ptr));
            return suite.validateEpdVcom(c.vcom_mv, true, d);
        }
    }.p);
    probes.set(.sensors, struct {
        fn p(_: *anyopaque, d: *StageDetail) StageOutcome {
            return suite.validateAccelNormMg(5, -10, 1_002, d);
        }
    }.p);
    probes.set(.comms, struct {
        fn p(_: *anyopaque, d: *StageDetail) StageOutcome {
            d.measured_i32 = -48;
            d.setNote("C6+SDHI OK");
            return .pass;
        }
    }.p);
    probes.set(.camera, struct {
        fn p(_: *anyopaque, d: *StageDetail) StageOutcome {
            d.measured_i32 = 0x0708;
            d.setNote("IMX708 OK");
            return .pass;
        }
    }.p);
    probes.set(.rtc, struct {
        fn p(_: *anyopaque, d: *StageDetail) StageOutcome {
            return suite.checkRangeI32(32_768, 32_760, 32_776, "RTC OK", "RTC fail", d);
        }
    }.p);

    const cfg = SuiteConfig{ .board_rev = 0x0101, .serial_hash = 0xDEAD_BEEF_1234_5678 };
    const diag_report = (SuiteRunner{ .cfg = cfg }).run(probes, clk.clock());
    try std.testing.expect(diag_report.allPassed());

    var soak = BurnInRunner.init(.{ .target_cycles = 4, .cycle_interval_ms = 25, .suite_cfg = cfg });
    const soak_report = soak.runToCompletion(probes, null, clk.clock());
    try std.testing.expect(soak_report.passed());

    const cert = MfgCertificate.fromSuiteAndBurnin(
        &diag_report,
        suite.all_stages_mask,
        1_766_610_000,
        "RA8-MFG-02",
        soak_report.toCertSummary(),
    );
    try std.testing.expect(cert.isFactoryPass());

    var nvm: [telemetry_export.cert_bytes]u8 = undefined;
    try cert.encode(&nvm);
    const decoded = try MfgCertificate.decode(&nvm);
    try std.testing.expect(decoded.isFactoryPass());
    try std.testing.expectEqual(@as(i16, -1_880), decoded.epd_vcom_mv);

    var json_buf: [2048]u8 = undefined;
    const json = try telemetry_export.formatSuiteJson(&diag_report, &json_buf);
    try std.testing.expect(std.mem.indexOf(u8, json, "\"verdict\":\"PASS\"") != null);

    var eink_buf: [1024]u8 = undefined;
    const screen = try telemetry_export.formatEinkReport(&diag_report, .{}, &eink_buf);
    try std.testing.expect(std.mem.indexOf(u8, screen, "RA8 BRINGUP DIAGNOSTICS [PASS]") != null);

    var one_line: [256]u8 = undefined;
    const summary = try telemetry_export.formatOneLineSummary(&diag_report, &one_line);
    try std.testing.expect(std.mem.startsWith(u8, summary, "DIAG PASS rev=0x0101"));

    // Phase 2 integration: record black-box events -> FLR1 CRC-32 snapshot -> scrubbed support bundle.
    var rec = DefaultFlightRecorder.init(.{});
    _ = rec.record(100, .power, .info, 1, 3_300, "bringup_ok");
    _ = rec.record(200, .wifi, .warn, 4, -78, "ssid=PrivateLab");
    var snap_buf: [DefaultFlightRecorder.max_snapshot_bytes]u8 = undefined;
    const snap_len = try rec.encodeSnapshot(&snap_buf);
    const restored = try DefaultFlightRecorder.decodeSnapshot(snap_buf[0..snap_len], .{});

    var bundle_buf: [4096]u8 = undefined;
    const bstats = try support_bundle.exportFromRecorder(64, &restored, .{
        .cert = &decoded,
        .suite_report = &diag_report,
        .device_note = "contact=ops@example.org",
    }, &bundle_buf);
    try std.testing.expectEqual(@as(usize, 2), bstats.events_exported);
    try std.testing.expect(bstats.redactions_applied >= 2);
    try std.testing.expect(std.mem.indexOf(u8, bstats.json, "PrivateLab") == null);
    try std.testing.expect(std.mem.indexOf(u8, bstats.json, "ops@example.org") == null);

    // Phase 3 integration: thermal trend/droop telemetry + monotonic boot metrics + WDT health.
    var therm = ThermalTelemetry.init(.{});
    try therm.recordZone(.board_skin, 1_000, 39_000);
    try therm.recordZone(.board_skin, 31_000, 41_000);
    try std.testing.expectEqual(ThermalZone.board_skin, therm.hottestZone().zone);
    try std.testing.expectEqual(DroopBucket.ok_nominal, therm.recordRail(.vcc_3v3, 3_300, 3_290));

    var ledger = BootTimingLedger{};
    try ledger.beginStage(.clocks_and_sdram, 1_000);
    _ = try ledger.endStage(.clocks_and_sdram, 45_000);
    var resets = ResetReasonCounters{};
    resets.recordBoot(.power_on, @intCast(ledger.totalBootTimeUs()));
    var reset_nvm: [boot_metrics.reset_nvm_bytes]u8 = undefined;
    resets.encode(&reset_nvm);
    const decoded_resets = try ResetReasonCounters.decode(&reset_nvm);
    try std.testing.expectEqual(@as(u32, 1), decoded_resets.total_boots);

    var wdt = try WatchdogMarginScorer.init(4_000);
    _ = wdt.recordFeed(900);
    try std.testing.expectEqual(HealthGrade.healthy, wdt.health().grade);
}
