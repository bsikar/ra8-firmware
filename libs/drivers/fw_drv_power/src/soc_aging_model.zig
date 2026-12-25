//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap fixed-point coulomb-counter SoC drift observer and 2S LiPo aging
//! model. Complements `MAX17261` telemetry with independent mAs integration,
//! relaxed OCV-based drift correction, equivalent full cycle (EFC) accounting,
//! load-step internal resistance (DC-IR) estimation, SOH health grading, and
//! CRC-32 NVM persistence across deep sleep and reboots.

const std = @import("std");
const max17261 = @import("max17261.zig");

pub const Error = error{
    InvalidConfig,
    InvalidMagic,
    UnsupportedVersion,
    CorruptSnapshot,
};

pub const HealthBand = enum(u8) {
    excellent,
    good,
    degraded,
    replace_recommended,
};

pub const Config = struct {
    /// Design capacity of the 2S1P pack (mAh).
    design_cap_mah: u16 = 3500,
    /// Number of series cells (2 for 2S1P Rev 1.1 pack).
    cell_count: u8 = 2,
    /// Baseline fresh-pack DC internal resistance (mOhm).
    baseline_ir_mohm: u16 = 90,
    /// Maximum |current| considered relaxed for OCV sampling (mA).
    rest_current_ma: u16 = 25,
    /// Minimum continuous relaxed dwell before OCV anchor is accepted (ms).
    rest_dwell_ms: u32 = 600_000,
    /// Maximum single-step OCV drift nudge applied per relaxed anchor (permille).
    max_ocv_correction_permille: u16 = 40,
    /// Gauge vs coulomb drift threshold that flags recalibration (permille).
    recal_drift_threshold_permille: u16 = 50,
    /// Minimum current step delta required to sample pack DC-IR (mA).
    ir_min_delta_ma: u16 = 400,
    /// High-temperature calendar stress threshold (milli-degC; 45.0 C).
    high_temp_stress_mc: i32 = 45_000,

    pub fn validate(self: Config) Error!void {
        if (self.design_cap_mah < 100 or self.cell_count == 0 or self.cell_count > 4) {
            return Error.InvalidConfig;
        }
        if (self.baseline_ir_mohm == 0 or self.rest_dwell_ms == 0 or self.ir_min_delta_ma < 100) {
            return Error.InvalidConfig;
        }
        if (self.max_ocv_correction_permille == 0 or self.max_ocv_correction_permille > 200) {
            return Error.InvalidConfig;
        }
    }
};

pub const Report = struct {
    coulomb_soc_permille: u16,
    gauge_soc_permille: u16,
    /// Signed drift: `coulomb_soc_permille - gauge_soc_permille`.
    gauge_drift_permille: i16,
    /// Last relaxed OCV-derived SoC if an anchor has been observed.
    ocv_soc_permille: ?u16,
    /// Effective full charge capacity (mAh) accounting for aging & gauge learn.
    effective_full_cap_mah: u16,
    /// State of health in permille (`0..1000`, 1000 = 100.0%).
    soh_permille: u16,
    health_band: HealthBand,
    /// Equivalent full cycles in hundredths (e.g., 125 = 1.25 EFC).
    efc_centi: u32,
    /// Smoothed DC internal resistance estimate (mOhm).
    dc_ir_mohm: u16,
    /// Cumulative high-temperature stress duration (seconds).
    high_temp_seconds: u32,
    recalibration_recommended: bool,
};

/// 11-point single-cell LiPo relaxed OCV curve (mV -> permille SoC).
const ocv_table_mv = [_]u16{ 3000, 3450, 3620, 3690, 3740, 3790, 3840, 3910, 3990, 4080, 4200 };
const ocv_table_permille = [_]u16{ 0, 100, 200, 300, 400, 500, 600, 700, 800, 900, 1000 };

/// Piecewise-linear relaxed OCV-to-SoC lookup (permille `0..1000`) for one cell.
pub fn ocvCellMvToSocPermille(cell_mv: u16) u16 {
    if (cell_mv <= ocv_table_mv[0]) return 0;
    if (cell_mv >= ocv_table_mv[ocv_table_mv.len - 1]) return 1000;

    var i: usize = 0;
    while (i + 1 < ocv_table_mv.len) : (i += 1) {
        const v_lo = ocv_table_mv[i];
        const v_hi = ocv_table_mv[i + 1];
        if (cell_mv >= v_lo and cell_mv <= v_hi) {
            const dv: u32 = cell_mv - v_lo;
            const span: u32 = v_hi - v_lo;
            const s_lo: u32 = ocv_table_permille[i];
            const s_hi: u32 = ocv_table_permille[i + 1];
            return @intCast(s_lo + ((dv * (s_hi - s_lo)) / span));
        }
    }
    return 1000;
}

/// CRC-32 protected NVM snapshot (`'SAGM'`) for deep-sleep & reboot persistence.
pub const Snapshot = struct {
    pub const magic_bytes = [4]u8{ 'S', 'A', 'G', 'M' };
    pub const current_version: u16 = 1;
    pub const encoded_size: usize = 44;

    version: u16 = current_version,
    design_cap_mah: u16,
    effective_full_cap_mah: u16,
    remaining_mah: u16,
    dc_ir_mohm: u16,
    soh_permille: u16,
    total_discharge_mah: u64,
    high_temp_seconds: u32,
    ocv_corrections: u32,
    crc32: u32 = 0,

    pub fn computeCrc32(self: Snapshot) u32 {
        var buf: [encoded_size - 4]u8 = undefined;
        self.encodeBody(&buf);
        return std.hash.Crc32.hash(&buf);
    }

    pub fn withValidCrc(self: Snapshot) Snapshot {
        var copy = self;
        copy.crc32 = copy.computeCrc32();
        return copy;
    }

    pub fn toBytes(self: Snapshot) [encoded_size]u8 {
        const stamped = self.withValidCrc();
        var out: [encoded_size]u8 = undefined;
        stamped.encodeBody(out[0 .. encoded_size - 4]);
        std.mem.writeInt(u32, out[encoded_size - 4 .. encoded_size], stamped.crc32, .little);
        return out;
    }

    pub fn fromBytes(raw: [encoded_size]u8) Error!Snapshot {
        if (!std.mem.eql(u8, raw[0..4], &magic_bytes)) return Error.InvalidMagic;
        const ver = std.mem.readInt(u16, raw[4..6], .little);
        if (ver != current_version) return Error.UnsupportedVersion;
        const stored_crc = std.mem.readInt(u32, raw[encoded_size - 4 .. encoded_size], .little);
        const calc_crc = std.hash.Crc32.hash(raw[0 .. encoded_size - 4]);
        if (stored_crc != calc_crc) return Error.CorruptSnapshot;

        const design_cap = std.mem.readInt(u16, raw[6..8], .little);
        const eff_cap = std.mem.readInt(u16, raw[8..10], .little);
        const rem_mah = std.mem.readInt(u16, raw[10..12], .little);
        const ir_mohm = std.mem.readInt(u16, raw[12..14], .little);
        const soh = std.mem.readInt(u16, raw[14..16], .little);
        if (design_cap < 100 or eff_cap == 0 or eff_cap > design_cap * 2 or soh > 1000 or ir_mohm == 0) {
            return Error.CorruptSnapshot;
        }

        return .{
            .version = ver,
            .design_cap_mah = design_cap,
            .effective_full_cap_mah = eff_cap,
            .remaining_mah = @min(rem_mah, eff_cap),
            .dc_ir_mohm = ir_mohm,
            .soh_permille = soh,
            .total_discharge_mah = std.mem.readInt(u64, raw[16..24], .little),
            .high_temp_seconds = std.mem.readInt(u32, raw[24..28], .little),
            .ocv_corrections = std.mem.readInt(u32, raw[28..32], .little),
            .crc32 = stored_crc,
        };
    }

    fn encodeBody(self: Snapshot, out: *[encoded_size - 4]u8) void {
        @memset(out, 0);
        @memcpy(out[0..4], &magic_bytes);
        std.mem.writeInt(u16, out[4..6], self.version, .little);
        std.mem.writeInt(u16, out[6..8], self.design_cap_mah, .little);
        std.mem.writeInt(u16, out[8..10], self.effective_full_cap_mah, .little);
        std.mem.writeInt(u16, out[10..12], self.remaining_mah, .little);
        std.mem.writeInt(u16, out[12..14], self.dc_ir_mohm, .little);
        std.mem.writeInt(u16, out[14..16], self.soh_permille, .little);
        std.mem.writeInt(u64, out[16..24], self.total_discharge_mah, .little);
        std.mem.writeInt(u32, out[24..28], self.high_temp_seconds, .little);
        std.mem.writeInt(u32, out[28..32], self.ocv_corrections, .little);
    }
};

/// Zero-heap coulomb counter, drift observer, and battery aging estimator.
pub const SocAgingModel = struct {
    cfg: Config,
    /// Current remaining charge in milli-ampere-seconds (`1 mAh = 3600 mAs`).
    remaining_mas: u64,
    effective_full_cap_mah: u16,
    /// Cumulative discharged charge in mAs for EFC accounting.
    total_discharge_mas: u64 = 0,
    dc_ir_mohm: u16,
    high_temp_ms_acc: u64 = 0,
    high_temp_seconds: u32 = 0,
    ocv_corrections: u32 = 0,
    last_ocv_soc_permille: ?u16 = null,
    last_timestamp_ms: ?u64 = null,
    last_pack_mv: ?u16 = null,
    last_current_ma: ?i32 = null,
    rest_start_ms: ?u64 = null,
    rest_anchored: bool = false,

    pub fn init(cfg: Config, initial_soc_permille: u16) Error!SocAgingModel {
        try cfg.validate();
        const clamped_soc: u64 = @min(initial_soc_permille, 1000);
        const full_mas: u64 = @as(u64, cfg.design_cap_mah) * 3600;
        return .{
            .cfg = cfg,
            .remaining_mas = (full_mas * clamped_soc) / 1000,
            .effective_full_cap_mah = cfg.design_cap_mah,
            .dc_ir_mohm = cfg.baseline_ir_mohm,
        };
    }

    pub fn restoreFromSnapshot(cfg: Config, snap: Snapshot) Error!SocAgingModel {
        try cfg.validate();
        return .{
            .cfg = cfg,
            .remaining_mas = @as(u64, @min(snap.remaining_mah, snap.effective_full_cap_mah)) * 3600,
            .effective_full_cap_mah = snap.effective_full_cap_mah,
            .total_discharge_mas = snap.total_discharge_mah *| 3600,
            .dc_ir_mohm = snap.dc_ir_mohm,
            .high_temp_seconds = snap.high_temp_seconds,
            .ocv_corrections = snap.ocv_corrections,
        };
    }

    pub fn toSnapshot(self: SocAgingModel) Snapshot {
        return (Snapshot{
            .design_cap_mah = self.cfg.design_cap_mah,
            .effective_full_cap_mah = self.effective_full_cap_mah,
            .remaining_mah = @intCast(@min(self.remaining_mas / 3600, self.effective_full_cap_mah)),
            .dc_ir_mohm = self.dc_ir_mohm,
            .soh_permille = self.computeSohPermille(),
            .total_discharge_mah = self.total_discharge_mas / 3600,
            .high_temp_seconds = self.high_temp_seconds,
            .ocv_corrections = self.ocv_corrections,
        }).withValidCrc();
    }

    /// Ingest one `MAX17261` telemetry sample at `timestamp_ms`.
    pub fn update(self: *SocAgingModel, timestamp_ms: u64, tel: max17261.Telemetry) Report {
        const dt_ms: u64 = if (self.last_timestamp_ms) |prev|
            (if (timestamp_ms > prev) timestamp_ms - prev else 0)
        else
            0;
        self.last_timestamp_ms = if (self.last_timestamp_ms) |prev| @max(prev, timestamp_ms) else timestamp_ms;

        if (tel.full_cap_mah >= 100 and tel.full_cap_mah <= self.cfg.design_cap_mah) {
            const cap_u16: u16 = @intCast(tel.full_cap_mah);
            self.effective_full_cap_mah = @intCast((@as(u32, self.effective_full_cap_mah) * 7 + cap_u16) / 8);
            if (self.effective_full_cap_mah < 100) self.effective_full_cap_mah = 100;
        }

        const full_mas: u64 = @as(u64, self.effective_full_cap_mah) * 3600;

        if (dt_ms > 0) {
            const abs_i: u64 = @intCast(@abs(tel.current_ma));
            const delta_mas: u64 = (abs_i *| dt_ms) / 1000;
            if (tel.current_ma >= 0) {
                self.remaining_mas = @min(full_mas, self.remaining_mas +| delta_mas);
            } else {
                self.remaining_mas = self.remaining_mas -| delta_mas;
                self.total_discharge_mas = self.total_discharge_mas +| delta_mas;
            }

            if (tel.temp_milli_c >= self.cfg.high_temp_stress_mc) {
                self.high_temp_ms_acc +|= dt_ms;
                const add_secs = self.high_temp_ms_acc / 1000;
                self.high_temp_ms_acc %= 1000;
                self.high_temp_seconds +|= @intCast(@min(add_secs, std.math.maxInt(u32)));
            }
        }

        if (self.last_pack_mv) |prev_mv| {
            if (self.last_current_ma) |prev_ma| {
                const dv: i64 = @as(i64, tel.pack_mv) - @as(i64, prev_mv);
                const di: i64 = @as(i64, tel.current_ma) - @as(i64, prev_ma);
                const abs_di: u64 = @abs(di);
                if (abs_di >= self.cfg.ir_min_delta_ma and abs_di > 0 and ((dv > 0 and di > 0) or (dv < 0 and di < 0))) {
                    const abs_dv: u64 = @abs(dv);
                    const sample_mohm: u32 = @intCast(std.math.clamp((abs_dv * 1000) / abs_di, 20, 2000));
                    self.dc_ir_mohm = @intCast((@as(u32, self.dc_ir_mohm) * 7 + sample_mohm) / 8);
                }
            }
        }
        self.last_pack_mv = tel.pack_mv;
        self.last_current_ma = tel.current_ma;

        const now_ts = self.last_timestamp_ms orelse timestamp_ms;
        const is_relaxed = @abs(tel.current_ma) <= self.cfg.rest_current_ma and
            tel.temp_milli_c >= 10_000 and tel.temp_milli_c <= 45_000;
        if (is_relaxed) {
            if (self.rest_start_ms) |rs| {
                if (!self.rest_anchored and (now_ts -| rs) >= self.cfg.rest_dwell_ms) {
                    const cells: u16 = @max(@as(u16, self.cfg.cell_count), 1);
                    const cell_mv: u16 = if (tel.cell_mv > 0) tel.cell_mv else tel.pack_mv / cells;
                    const ocv_soc = ocvCellMvToSocPermille(cell_mv);
                    self.last_ocv_soc_permille = ocv_soc;
                    self.applyBoundedOcvCorrection(ocv_soc, full_mas);
                    self.rest_anchored = true;
                }
            } else {
                self.rest_start_ms = now_ts;
                self.rest_anchored = false;
            }
        } else {
            self.rest_start_ms = null;
            self.rest_anchored = false;
        }

        const coulomb_soc: u16 = if (full_mas > 0)
            @intCast(@min(@as(u64, 1000), (self.remaining_mas * 1000) / full_mas))
        else
            0;
        const gauge_soc: u16 = @min(tel.soc_permille, 1000);
        const drift: i16 = @as(i16, @intCast(coulomb_soc)) - @as(i16, @intCast(gauge_soc));
        const soh = self.computeSohPermille();

        return .{
            .coulomb_soc_permille = coulomb_soc,
            .gauge_soc_permille = gauge_soc,
            .gauge_drift_permille = drift,
            .ocv_soc_permille = self.last_ocv_soc_permille,
            .effective_full_cap_mah = self.effective_full_cap_mah,
            .soh_permille = soh,
            .health_band = classifyHealth(soh),
            .efc_centi = self.equivalentFullCyclesCenti(),
            .dc_ir_mohm = self.dc_ir_mohm,
            .high_temp_seconds = self.high_temp_seconds,
            .recalibration_recommended = @abs(drift) >= self.cfg.recal_drift_threshold_permille or tel.por_detected,
        };
    }

    pub fn equivalentFullCyclesCenti(self: SocAgingModel) u32 {
        const full_mas: u64 = @as(u64, self.cfg.design_cap_mah) * 3600;
        if (full_mas == 0) return 0;
        const centi: u64 = (self.total_discharge_mas *| 100) / full_mas;
        return @intCast(@min(centi, std.math.maxInt(u32)));
    }

    pub fn computeSohPermille(self: SocAgingModel) u16 {
        const design_cap: u32 = @max(@as(u32, self.cfg.design_cap_mah), 1);
        const base_ir: u32 = @max(@as(u32, self.cfg.baseline_ir_mohm), 1);
        const cap_soh: u32 = @min(1000, (@as(u32, self.effective_full_cap_mah) * 1000) / design_cap);
        const efc_centi: u32 = self.equivalentFullCyclesCenti();
        const cycle_loss: u32 = @min(400, (efc_centi * 4) / 1000);
        const temp_loss: u32 = @min(150, self.high_temp_seconds / 86_400);
        const ir_thresh: u32 = (base_ir * 3) / 2;
        const ir_loss: u32 = if (self.dc_ir_mohm > ir_thresh)
            @min(200, ((@as(u32, self.dc_ir_mohm) - ir_thresh) * 100) / base_ir)
        else
            0;

        const wear_soh: u32 = 1000 -| (cycle_loss + temp_loss + ir_loss);
        return @intCast(@min(cap_soh, wear_soh));
    }

    pub fn classifyHealth(soh_permille: u16) HealthBand {
        if (soh_permille >= 900) return .excellent;
        if (soh_permille >= 800) return .good;
        if (soh_permille >= 700) return .degraded;
        return .replace_recommended;
    }

    fn applyBoundedOcvCorrection(self: *SocAgingModel, ocv_soc_permille: u16, full_mas: u64) void {
        if (full_mas == 0) return;
        const current_soc: i32 = @intCast((self.remaining_mas * 1000) / full_mas);
        const err: i32 = @as(i32, ocv_soc_permille) - current_soc;
        const cap: i32 = @intCast(self.cfg.max_ocv_correction_permille);
        const step: i32 = std.math.clamp(err, -cap, cap);
        if (step == 0) return;
        const next_soc: u64 = @intCast(std.math.clamp(current_soc + step, 0, 1000));
        self.remaining_mas = (full_mas * next_soc) / 1000;
        self.ocv_corrections +|= 1;
    }
};

fn baseTelemetry() max17261.Telemetry {
    return .{
        .soc_pct = 80,
        .soc_permille = 800,
        .remaining_mah = 2800,
        .full_cap_mah = 3500,
        .cell_mv = 3990,
        .avg_cell_mv = 3990,
        .pack_mv = 7980,
        .current_ma = 0,
        .avg_current_ma = 0,
        .temp_milli_c = 25_000,
        .tte_seconds = null,
        .ttf_seconds = null,
        .por_detected = false,
    };
}

test "soc_aging_model: coulomb integration, EFC tracking, and drift alert" {
    var model = try SocAgingModel.init(.{ .design_cap_mah = 3500 }, 800);
    var tel = baseTelemetry();
    _ = model.update(0, tel);

    tel.current_ma = -1750;
    tel.soc_permille = 380;
    const r = model.update(3_600_000, tel);
    try std.testing.expectEqual(@as(u16, 300), r.coulomb_soc_permille);
    try std.testing.expectEqual(@as(i16, -80), r.gauge_drift_permille);
    try std.testing.expect(r.recalibration_recommended);
    try std.testing.expectEqual(@as(u32, 50), r.efc_centi);
}

test "soc_aging_model: relaxed OCV anchor nudges drifted SoC with bounded step" {
    var model = try SocAgingModel.init(.{
        .design_cap_mah = 3500,
        .rest_current_ma = 25,
        .rest_dwell_ms = 600_000,
        .max_ocv_correction_permille = 40,
    }, 500);

    var tel = baseTelemetry();
    tel.cell_mv = 3990;
    tel.pack_mv = 7980;
    tel.current_ma = -10;
    _ = model.update(0, tel);

    const r_mid = model.update(300_000, tel);
    try std.testing.expectEqual(@as(?u16, null), r_mid.ocv_soc_permille);

    const r_post = model.update(600_000, tel);
    try std.testing.expectEqual(@as(?u16, 800), r_post.ocv_soc_permille);
    try std.testing.expect(r_post.coulomb_soc_permille >= 538 and r_post.coulomb_soc_permille <= 541);
}

test "soc_aging_model: DC-IR load-step estimation, SOH degradation, and CRC-32 snapshot round-trip" {
    try std.testing.expectError(Error.InvalidConfig, SocAgingModel.init(.{ .design_cap_mah = 50 }, 500));

    var model = try SocAgingModel.init(.{ .design_cap_mah = 3500, .baseline_ir_mohm = 90 }, 900);
    var tel = baseTelemetry();
    tel.pack_mv = 8000;
    tel.current_ma = -100;
    _ = model.update(0, tel);

    tel.pack_mv = 7750;
    tel.current_ma = -1100;
    const r_ir = model.update(1000, tel);
    try std.testing.expect(r_ir.dc_ir_mohm > 90);

    model.total_discharge_mas = @as(u64, 3500) * 3600 * 600;
    model.high_temp_seconds = 86_400 * 30;
    const aged_soh = model.computeSohPermille();
    try std.testing.expect(aged_soh < 800);
    try std.testing.expect(SocAgingModel.classifyHealth(aged_soh) != .excellent);

    const bytes = model.toSnapshot().toBytes();
    const decoded = try Snapshot.fromBytes(bytes);
    try std.testing.expectEqual(aged_soh, decoded.soh_permille);
    const restored = try SocAgingModel.restoreFromSnapshot(.{ .design_cap_mah = 3500, .baseline_ir_mohm = 90 }, decoded);
    try std.testing.expectEqual(aged_soh, restored.computeSohPermille());

    var tampered = bytes;
    tampered[20] ^= 0x01;
    try std.testing.expectError(Error.CorruptSnapshot, Snapshot.fromBytes(tampered));

    var bad_magic = bytes;
    bad_magic[0] = 'X';
    try std.testing.expectError(Error.InvalidMagic, Snapshot.fromBytes(bad_magic));
}

test "SocAgingModel handles huge high-temp jump in O(1), non-monotonic rest_start_ms, and zero config divisors" {
    var m = try SocAgingModel.init(.{ .design_cap_mah = 3500, .baseline_ir_mohm = 90 }, 500);
    m.cfg.design_cap_mah = 0;
    m.cfg.baseline_ir_mohm = 0;
    m.cfg.cell_count = 0;
    var t = baseTelemetry();
    t.temp_milli_c = 55_000;
    t.cell_mv = 0;
    _ = m.update(1_000, t);
    m.rest_start_ms = 9_999_999;
    // Huge jump (10^15 ms) must finish in O(1) without hanging or underflowing.
    const r = m.update(1_000_000_000_001_000, t);
    try std.testing.expectEqual(std.math.maxInt(u32), r.high_temp_seconds);
    try std.testing.expect(r.soh_permille <= 1000);
}
