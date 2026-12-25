//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap power and thermal diagnostics: fixed-capacity charge curve
//! telemetry recorder (VBUS/VBAT/VSYS/IBAT/TDIE/SoC/JEITA/PD phase tracking)
//! and monotonic, storm-resistant fault history ring buffer spanning BQ25798,
//! MAX17261, TPS25751S, TMP1075, LTC2954, PowerTreeSequencer, and J201 guards.

const std = @import("std");
const bq25798 = @import("bq25798.zig");
const max17261 = @import("max17261.zig");
const tps25751s = @import("tps25751s.zig");
const tmp1075 = @import("tmp1075.zig");

pub const ChargeSample = struct {
    timestamp_ms: u64 = 0,
    vbus_mv: u16 = 0,
    vbat_mv: u16 = 0,
    vsys_mv: u16 = 0,
    ibat_ma: i16 = 0,
    ibus_ma: i16 = 0,
    tdie_deci_c: i16 = 0,
    pack_temp_milli_c: i32 = 25_000,
    soc_permille: u16 = 0,
    charge_state: bq25798.ChargeState = .not_charging,
    jeita_zone: bq25798.JeitaZone = .normal,
    pd_profile: tps25751s.VoltageProfile = .none,
};

pub const ChargeCurveSummary = struct {
    sample_count: usize = 0,
    total_recorded: u64 = 0,
    dropped_count: u64 = 0,
    min_vbat_mv: u16 = 0,
    max_vbat_mv: u16 = 0,
    peak_charge_ma: i16 = 0,
    peak_discharge_ma: i16 = 0,
    max_tdie_deci_c: i16 = 0,
    max_pack_temp_milli_c: i32 = 0,
    taper_transitions: u32 = 0,
    termination_transitions: u32 = 0,
};

/// Fixed-capacity ring buffer recording charge curve telemetry with zero heap allocation.
pub fn ChargeCurveRing(comptime capacity: usize) type {
    comptime std.debug.assert(capacity > 0);
    return struct {
        const Self = @This();
        pub const max_entries: usize = capacity;

        entries: [capacity]ChargeSample = @splat(.{}),
        head: usize = 0,
        count: usize = 0,
        total_recorded: u64 = 0,
        last_charge_state: bq25798.ChargeState = .not_charging,
        summary_data: ChargeCurveSummary = .{},

        pub fn clear(self: *Self) void {
            self.head = 0;
            self.count = 0;
            self.total_recorded = 0;
            self.last_charge_state = .not_charging;
            self.summary_data = .{};
        }

        pub fn len(self: Self) usize {
            return self.count;
        }

        pub fn droppedCount(self: Self) u64 {
            return if (self.total_recorded > self.count) self.total_recorded - self.count else 0;
        }

        pub fn record(self: *Self, sample: ChargeSample) void {
            const idx = (self.head + self.count) % capacity;
            if (self.count == capacity) {
                self.entries[self.head] = sample;
                self.head = (self.head + 1) % capacity;
            } else {
                self.entries[idx] = sample;
                self.count += 1;
            }

            if (self.total_recorded == 0) {
                self.summary_data.min_vbat_mv = sample.vbat_mv;
                self.summary_data.max_vbat_mv = sample.vbat_mv;
                self.summary_data.peak_charge_ma = @max(sample.ibat_ma, 0);
                self.summary_data.peak_discharge_ma = @min(sample.ibat_ma, 0);
                self.summary_data.max_tdie_deci_c = sample.tdie_deci_c;
                self.summary_data.max_pack_temp_milli_c = sample.pack_temp_milli_c;
            } else {
                if (sample.vbat_mv < self.summary_data.min_vbat_mv) self.summary_data.min_vbat_mv = sample.vbat_mv;
                if (sample.vbat_mv > self.summary_data.max_vbat_mv) self.summary_data.max_vbat_mv = sample.vbat_mv;
                if (sample.ibat_ma > self.summary_data.peak_charge_ma) self.summary_data.peak_charge_ma = sample.ibat_ma;
                if (sample.ibat_ma < self.summary_data.peak_discharge_ma) self.summary_data.peak_discharge_ma = sample.ibat_ma;
                if (sample.tdie_deci_c > self.summary_data.max_tdie_deci_c) self.summary_data.max_tdie_deci_c = sample.tdie_deci_c;
                if (sample.pack_temp_milli_c > self.summary_data.max_pack_temp_milli_c) {
                    self.summary_data.max_pack_temp_milli_c = sample.pack_temp_milli_c;
                }
            }

            if (self.last_charge_state != .taper_cv and sample.charge_state == .taper_cv) {
                self.summary_data.taper_transitions +|= 1;
            }
            if (self.last_charge_state != .terminated and sample.charge_state == .terminated) {
                self.summary_data.termination_transitions +|= 1;
            }
            self.last_charge_state = sample.charge_state;
            self.total_recorded +|= 1;
        }

        pub fn recordFromDrivers(
            self: *Self,
            timestamp_ms: u64,
            adc: bq25798.AdcReading,
            status: bq25798.Status,
            fg: max17261.Telemetry,
            jeita_zone: bq25798.JeitaZone,
            pd: tps25751s.Contract,
        ) void {
            self.record(.{
                .timestamp_ms = timestamp_ms,
                .vbus_mv = adc.vbus_mv,
                .vbat_mv = adc.vbat_mv,
                .vsys_mv = adc.vsys_mv,
                .ibat_ma = adc.ibat_ma,
                .ibus_ma = adc.ibus_ma,
                .tdie_deci_c = adc.tdie_deci_c,
                .pack_temp_milli_c = fg.temp_milli_c,
                .soc_permille = fg.soc_permille,
                .charge_state = status.charge_state,
                .jeita_zone = jeita_zone,
                .pd_profile = pd.profile,
            });
        }

        /// Fetch entry by chronological offset (`0` = oldest retained, `len()-1` = newest).
        pub fn get(self: Self, index_from_oldest: usize) ?ChargeSample {
            if (index_from_oldest >= self.count) return null;
            return self.entries[(self.head + index_from_oldest) % capacity];
        }

        pub fn latest(self: Self) ?ChargeSample {
            if (self.count == 0) return null;
            return self.get(self.count - 1);
        }

        pub fn summary(self: Self) ChargeCurveSummary {
            var s = self.summary_data;
            s.sample_count = self.count;
            s.total_recorded = self.total_recorded;
            s.dropped_count = self.droppedCount();
            return s;
        }
    };
}

pub const ChargeCurveRecorder = ChargeCurveRing(64);

pub const FaultSource = enum(u8) {
    charger_bq25798 = 0,
    fuel_gauge_max17261 = 1,
    pd_tps25751s = 2,
    thermal_tmp1075 = 3,
    power_key_ltc2954 = 4,
    power_tree = 5,
    j201_cap = 6,
};

pub const FaultSeverity = enum(u8) {
    info = 0,
    warning = 1,
    critical = 2,
    fatal = 3,
};

pub const FaultCode = enum(u16) {
    none = 0,
    vbus_ovp = 100,
    vbat_ovp = 101,
    ibus_ocp = 102,
    ibat_ocp = 103,
    conv_ocp = 104,
    vsys_short = 105,
    vsys_ovp = 106,
    charger_tshut = 107,
    watchdog_expired = 108,
    vindpm_collapse = 109,
    jeita_inhibit = 110,

    pd_overcurrent = 200,
    pd_vbus_ovp = 201,
    pd_wet_port = 202,
    pd_patch_mode = 203,
    pd_capability_mismatch = 204,
    pd_fallback_5v = 205,

    thermal_warm_throttle = 300,
    thermal_hot_disable_desktop = 301,
    thermal_critical_shutdown = 302,

    gauge_por = 400,
    gauge_corrupt_params = 401,
    battery_low_15pct = 402,
    battery_critical_8pct = 403,
    battery_removed = 404,

    shutdown_timeout_kill = 500,
    emergency_kill_latch = 501,
    j201_cap_warning = 600,
    j201_cap_exceeded = 601,
    rail_sequencing_error = 700,
};

pub const FaultEntry = struct {
    seq: u32 = 0,
    timestamp_ms: u64 = 0,
    source: FaultSource = .charger_bq25798,
    code: FaultCode = .none,
    severity: FaultSeverity = .info,
    detail_value: i32 = 0,
    repeat_count: u16 = 1,
};

/// Monotonic, storm-safe fixed-capacity fault history ring buffer.
pub fn FaultHistory(comptime capacity: usize) type {
    comptime std.debug.assert(capacity > 0);
    return struct {
        const Self = @This();
        pub const max_entries: usize = capacity;

        entries: [capacity]FaultEntry = @splat(.{}),
        head: usize = 0,
        count: usize = 0,
        next_seq: u32 = 1,
        total_events: u64 = 0,
        /// Coalesce identical consecutive `(source, code)` faults within this window.
        dedup_window_ms: u32 = 1000,

        pub fn clear(self: *Self) void {
            self.head = 0;
            self.count = 0;
            self.total_events = 0;
        }

        pub fn len(self: Self) usize {
            return self.count;
        }

        pub fn record(
            self: *Self,
            timestamp_ms: u64,
            source: FaultSource,
            code: FaultCode,
            severity: FaultSeverity,
            detail_value: i32,
        ) void {
            self.total_events +|= 1;

            if (self.count > 0 and self.dedup_window_ms > 0) {
                const last_idx = (self.head + self.count - 1) % capacity;
                const last = &self.entries[last_idx];
                if (last.source == source and last.code == code and
                    timestamp_ms >= last.timestamp_ms and
                    (timestamp_ms - last.timestamp_ms <= self.dedup_window_ms))
                {
                    last.timestamp_ms = timestamp_ms;
                    last.detail_value = detail_value;
                    if (@backingInt(severity) > @backingInt(last.severity)) {
                        last.severity = severity;
                    }
                    last.repeat_count +|= 1;
                    return;
                }
            }

            const entry: FaultEntry = .{
                .seq = self.next_seq,
                .timestamp_ms = timestamp_ms,
                .source = source,
                .code = code,
                .severity = severity,
                .detail_value = detail_value,
                .repeat_count = 1,
            };
            self.next_seq +|= 1;

            if (self.count == capacity) {
                self.entries[self.head] = entry;
                self.head = (self.head + 1) % capacity;
            } else {
                const idx = (self.head + self.count) % capacity;
                self.entries[idx] = entry;
                self.count += 1;
            }
        }

        pub fn get(self: Self, index_from_oldest: usize) ?FaultEntry {
            if (index_from_oldest >= self.count) return null;
            return self.entries[(self.head + index_from_oldest) % capacity];
        }

        pub fn latest(self: Self) ?FaultEntry {
            if (self.count == 0) return null;
            return self.get(self.count - 1);
        }

        pub fn countBySeverity(self: Self, severity: FaultSeverity) usize {
            var n: usize = 0;
            for (0..self.count) |i| {
                if (self.get(i)) |e| {
                    if (e.severity == severity) n += 1;
                }
            }
            return n;
        }

        pub fn countBySource(self: Self, source: FaultSource) usize {
            var n: usize = 0;
            for (0..self.count) |i| {
                if (self.get(i)) |e| {
                    if (e.source == source) n += 1;
                }
            }
            return n;
        }

        pub fn hasCriticalOrFatal(self: Self) bool {
            for (0..self.count) |i| {
                if (self.get(i)) |e| {
                    if (e.severity == .critical or e.severity == .fatal) return true;
                }
            }
            return false;
        }

        /// Ingest all active `BQ25798` fault bits into the history ring.
        pub fn ingestChargerFaults(self: *Self, timestamp_ms: u64, faults: bq25798.Faults) void {
            if (faults.vbus_ovp) self.record(timestamp_ms, .charger_bq25798, .vbus_ovp, .critical, 0);
            if (faults.vbat_ovp) self.record(timestamp_ms, .charger_bq25798, .vbat_ovp, .critical, 0);
            if (faults.ibus_ocp) self.record(timestamp_ms, .charger_bq25798, .ibus_ocp, .critical, 0);
            if (faults.ibat_ocp) self.record(timestamp_ms, .charger_bq25798, .ibat_ocp, .critical, 0);
            if (faults.conv_ocp) self.record(timestamp_ms, .charger_bq25798, .conv_ocp, .critical, 0);
            if (faults.vsys_short) self.record(timestamp_ms, .charger_bq25798, .vsys_short, .fatal, 0);
            if (faults.vsys_ovp) self.record(timestamp_ms, .charger_bq25798, .vsys_ovp, .critical, 0);
            if (faults.tshut) self.record(timestamp_ms, .charger_bq25798, .charger_tshut, .fatal, 0);
        }

        /// Ingest active `TPS25751S` PD contract faults into the history ring.
        pub fn ingestPdContract(self: *Self, timestamp_ms: u64, ct: tps25751s.Contract) void {
            const mv: i32 = ct.voltage_mv;
            if (ct.faults.overcurrent) self.record(timestamp_ms, .pd_tps25751s, .pd_overcurrent, .critical, mv);
            if (ct.faults.vbus_ovp) self.record(timestamp_ms, .pd_tps25751s, .pd_vbus_ovp, .critical, mv);
            if (ct.faults.wet_port) self.record(timestamp_ms, .pd_tps25751s, .pd_wet_port, .critical, mv);
            if (ct.faults.not_in_app_mode) self.record(timestamp_ms, .pd_tps25751s, .pd_patch_mode, .warning, mv);
            if (ct.faults.capability_mismatch) self.record(timestamp_ms, .pd_tps25751s, .pd_capability_mismatch, .warning, mv);
        }

        /// Ingest `TMP1075` thermal escalation tier into the history ring.
        pub fn ingestThermalTier(self: *Self, timestamp_ms: u64, tier: tmp1075.ThermalTier, temp_milli_c: i32) void {
            switch (tier) {
                .normal => {},
                .warm_throttle => self.record(timestamp_ms, .thermal_tmp1075, .thermal_warm_throttle, .warning, temp_milli_c),
                .hot_disable_desktop_amp => self.record(timestamp_ms, .thermal_tmp1075, .thermal_hot_disable_desktop, .critical, temp_milli_c),
                .critical_shutdown => self.record(timestamp_ms, .thermal_tmp1075, .thermal_critical_shutdown, .fatal, temp_milli_c),
            }
        }
    };
}

pub const FaultHistoryRing = FaultHistory(32);

test "diagnostics ChargeCurveRing records CC->CV->terminated curve, wraps cleanly, and summarizes extremes" {
    var ring = ChargeCurveRing(4){};
    try std.testing.expectEqual(@as(usize, 0), ring.len());
    try std.testing.expectEqual(@as(?ChargeSample, null), ring.latest());

    const samples = [_]ChargeSample{
        .{ .timestamp_ms = 1000, .vbat_mv = 7200, .ibat_ma = 2000, .tdie_deci_c = 380, .charge_state = .fast_cc },
        .{ .timestamp_ms = 2000, .vbat_mv = 7800, .ibat_ma = 1950, .tdie_deci_c = 425, .charge_state = .fast_cc },
        .{ .timestamp_ms = 3000, .vbat_mv = 8380, .ibat_ma = 800, .tdie_deci_c = 410, .charge_state = .taper_cv },
        .{ .timestamp_ms = 4000, .vbat_mv = 8400, .ibat_ma = 0, .tdie_deci_c = 340, .charge_state = .terminated },
        .{ .timestamp_ms = 5000, .vbat_mv = 8350, .ibat_ma = -450, .tdie_deci_c = 310, .charge_state = .not_charging },
    };

    for (samples) |s| ring.record(s);

    try std.testing.expectEqual(@as(usize, 4), ring.len());
    try std.testing.expectEqual(@as(u64, 1), ring.droppedCount());
    // Oldest retained sample should be timestamp 2000 (timestamp 1000 evicted).
    try std.testing.expectEqual(@as(u64, 2000), ring.get(0).?.timestamp_ms);
    try std.testing.expectEqual(@as(u64, 5000), ring.latest().?.timestamp_ms);

    const sum = ring.summary();
    try std.testing.expectEqual(@as(u64, 5), sum.total_recorded);
    try std.testing.expectEqual(@as(u16, 7200), sum.min_vbat_mv);
    try std.testing.expectEqual(@as(u16, 8400), sum.max_vbat_mv);
    try std.testing.expectEqual(@as(i16, 2000), sum.peak_charge_ma);
    try std.testing.expectEqual(@as(i16, -450), sum.peak_discharge_ma);
    try std.testing.expectEqual(@as(i16, 425), sum.max_tdie_deci_c);
    try std.testing.expectEqual(@as(u32, 1), sum.taper_transitions);
    try std.testing.expectEqual(@as(u32, 1), sum.termination_transitions);
}

test "diagnostics FaultHistory coalesces fault storms, preserves monotonic seq, and ingests driver faults" {
    var hist = FaultHistory(4){ .dedup_window_ms = 500 };
    try std.testing.expect(!hist.hasCriticalOrFatal());

    // Rapid duplicate PD wet-port polls within 500 ms coalesce into 1 entry with repeat_count = 3.
    const wet_ct: tps25751s.Contract = .{
        .attached = true,
        .voltage_mv = 5000,
        .faults = .{ .wet_port = true },
    };
    hist.ingestPdContract(100, wet_ct);
    hist.ingestPdContract(250, wet_ct);
    hist.ingestPdContract(400, wet_ct);
    try std.testing.expectEqual(@as(usize, 1), hist.len());
    try std.testing.expectEqual(@as(u16, 3), hist.latest().?.repeat_count);
    try std.testing.expectEqual(@as(u32, 1), hist.latest().?.seq);
    try std.testing.expect(hist.hasCriticalOrFatal());

    // Ingest charger + thermal faults beyond ring capacity (4) to test clean wraparound.
    hist.ingestChargerFaults(1200, .{ .vbat_ovp = true, .tshut = true });
    hist.ingestThermalTier(2000, .hot_disable_desktop_amp, 51_500);
    hist.ingestThermalTier(3000, .critical_shutdown, 61_000);

    try std.testing.expectEqual(@as(usize, 4), hist.len());
    try std.testing.expectEqual(@as(u32, 2), hist.get(0).?.seq);
    try std.testing.expectEqual(FaultCode.vbat_ovp, hist.get(0).?.code);
    try std.testing.expectEqual(FaultCode.thermal_critical_shutdown, hist.latest().?.code);
    try std.testing.expectEqual(FaultSeverity.fatal, hist.latest().?.severity);
    try std.testing.expectEqual(@as(usize, 2), hist.countBySeverity(.fatal));
    try std.testing.expectEqual(@as(usize, 2), hist.countBySource(.thermal_tmp1075));
}

test "FaultHistory does not falsely coalesce backward non-monotonic timestamps" {
    var hist = FaultHistory(8){ .dedup_window_ms = 1_000 };
    hist.record(5_000, .charger_bq25798, .vbus_ovp, .critical, 1);
    hist.record(1_000, .charger_bq25798, .vbus_ovp, .critical, 2);
    try std.testing.expectEqual(@as(usize, 2), hist.len());
    try std.testing.expectEqual(@as(u64, 5_000), hist.get(0).?.timestamp_ms);
    try std.testing.expectEqual(@as(u64, 1_000), hist.get(1).?.timestamp_ms);
}
