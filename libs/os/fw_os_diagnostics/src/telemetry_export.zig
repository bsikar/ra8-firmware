//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap manufacturing telemetry exporters and CRC-32 `'MFG1'` certificate:
//! - RFC 8259 JSON formatter (`formatSuiteJson`) with strict string escaping.
//! - Fixed-width monospace E-Ink bringup screen formatter (`formatEinkReport`).
//! - Compact single-line UART/RTT summary formatter (`formatOneLineSummary`).
//! - 64-byte little-endian IEEE CRC-32 `'MFG1'` NVM manufacturing certificate
//!   codec (`MfgCertificate`) capturing bringup masks, burn-in telemetry, EPD
//!   VCOM calibration, peak thermal, min battery voltage, and factory seal bit.

const std = @import("std");
const suite = @import("suite.zig");

pub const cert_magic: [4]u8 = .{ 'M', 'F', 'G', '1' };
pub const cert_version: u16 = 1;
pub const cert_bytes: usize = 64;
pub const station_id_len: usize = 12;

pub const flag_all_required_passed: u16 = 1 << 0;
pub const flag_hv_safety_verified: u16 = 1 << 1;
pub const flag_burnin_passed: u16 = 1 << 2;
pub const flag_sealed: u16 = 1 << 3;

pub const ExportError = error{
    BufferTooSmall,
    InvalidMagic,
    UnsupportedVersion,
    BadChecksum,
};

pub const EinkLayout = struct {
    cols: u16 = 44,
    max_lines: u16 = 32,
};

const Writer = struct {
    buf: []u8,
    pos: usize = 0,

    fn slice(self: *const Writer) []const u8 {
        return self.buf[0..self.pos];
    }

    fn writeAll(self: *Writer, bytes: []const u8) ExportError!void {
        if (bytes.len > self.buf.len - self.pos) return error.BufferTooSmall;
        @memcpy(self.buf[self.pos .. self.pos + bytes.len], bytes);
        self.pos += bytes.len;
    }

    fn writeByte(self: *Writer, b: u8) ExportError!void {
        if (self.pos >= self.buf.len) return error.BufferTooSmall;
        self.buf[self.pos] = b;
        self.pos += 1;
    }

    fn print(self: *Writer, comptime fmt: []const u8, args: anytype) ExportError!void {
        const written = std.fmt.bufPrint(self.buf[self.pos..], fmt, args) catch return error.BufferTooSmall;
        self.pos += written.len;
    }

    fn writeJsonString(self: *Writer, s: []const u8) ExportError!void {
        try self.writeByte('"');
        for (s) |ch| {
            switch (ch) {
                '"' => try self.writeAll("\\\""),
                '\\' => try self.writeAll("\\\\"),
                '\n' => try self.writeAll("\\n"),
                '\r' => try self.writeAll("\\r"),
                '\t' => try self.writeAll("\\t"),
                else => {
                    if (ch < 0x20 or ch >= 0x7F) {
                        try self.print("\\u{x:0>4}", .{@as(u16, ch)});
                    } else {
                        try self.writeByte(ch);
                    }
                },
            }
        }
        try self.writeByte('"');
    }
};

/// Formats a compact single-line UART/RTT summary for bringup logs.
pub fn formatOneLineSummary(report: *const suite.SuiteReport, out: []u8) ExportError![]const u8 {
    const verdict: []const u8 = if (report.allPassed()) "PASS" else "FAIL";
    return std.fmt.bufPrint(
        out,
        "DIAG {s} rev=0x{X:0>4} sn=0x{X:0>16} pass={d}/{d} warn={d} fail={d} skip={d} hv_ok={d} abort={d} dt={d}ms",
        .{
            verdict,
            report.board_rev,
            report.serial_hash,
            report.passCount(),
            @popCount(report.attempted_mask),
            report.warnCount(),
            report.failCount(),
            report.skipCount(),
            @as(u8, if (report.safety_invariant_ok) 1 else 0),
            @as(u8, if (report.aborted_early) 1 else 0),
            report.total_duration_ms,
        },
    ) catch return error.BufferTooSmall;
}

/// Formats the full `SuiteReport` as RFC 8259 JSON without heap allocations.
pub fn formatSuiteJson(report: *const suite.SuiteReport, out: []u8) ExportError![]const u8 {
    var w = Writer{ .buf = out };
    const verdict: []const u8 = if (report.allPassed()) "PASS" else "FAIL";
    try w.print(
        "{{\"verdict\":\"{s}\",\"board_rev\":{d},\"serial_hash\":\"0x{X:0>16}\"," ++
            "\"attempted_mask\":{d},\"passed_mask\":{d},\"warn_mask\":{d}," ++
            "\"failed_mask\":{d},\"skipped_mask\":{d},\"safety_ok\":{s}," ++
            "\"aborted_early\":{s},\"duration_ms\":{d},\"stages\":[",
        .{
            verdict,
            report.board_rev,
            report.serial_hash,
            report.attempted_mask,
            report.passed_mask,
            report.warn_mask,
            report.failed_mask,
            report.skipped_mask,
            if (report.safety_invariant_ok) "true" else "false",
            if (report.aborted_early) "true" else "false",
            report.total_duration_ms,
        },
    );

    for (report.stages, 0..) |st, idx| {
        if (idx != 0) try w.writeByte(',');
        try w.print(
            "{{\"id\":{d},\"name\":\"{s}\",\"status\":\"{s}\",\"measured\":{d}," ++
                "\"fault_code\":{d},\"duration_ms\":{d},\"hv_off\":{s},\"note\":",
            .{
                @backingInt(st.id),
                st.id.name(),
                st.outcome.tag(),
                st.detail.measured_i32,
                st.detail.fault_code,
                st.duration_ms,
                if (st.detail.hv_remained_off) "true" else "false",
            },
        );
        try w.writeJsonString(st.detail.note());
        try w.writeByte('}');
    }
    try w.writeAll("]}");
    return w.slice();
}

/// Formats a fixed-width monospace diagnostic screen suitable for E-Ink display
/// rendering (truncating individual lines cleanly to `layout.cols` and honoring
/// `layout.max_lines`).
pub fn formatEinkReport(
    report: *const suite.SuiteReport,
    layout: EinkLayout,
    out: []u8,
) ExportError![]const u8 {
    var w = Writer{ .buf = out };
    var line_buf: [96]u8 = undefined;
    const cols: usize = @min(@as(usize, layout.cols), line_buf.len);
    var lines_emitted: u16 = 0;

    const appendLine = struct {
        fn emit(wr: *Writer, lbuf: []const u8, max_cols: usize, emitted: *u16, max_l: u16) ExportError!void {
            if (emitted.* >= max_l) return;
            if (emitted.* > 0) try wr.writeByte('\n');
            const n = @min(lbuf.len, max_cols);
            try wr.writeAll(lbuf[0..n]);
            emitted.* += 1;
        }
    }.emit;

    const verdict: []const u8 = if (report.allPassed()) "PASS" else "FAIL";
    const hdr = std.fmt.bufPrint(&line_buf, "RA8 BRINGUP DIAGNOSTICS [{s}]", .{verdict}) catch return error.BufferTooSmall;
    try appendLine(&w, hdr, cols, &lines_emitted, layout.max_lines);

    const meta = std.fmt.bufPrint(
        &line_buf,
        "REV:0x{X:0>4} SN:{X:0>8} HV_OFF:{s}",
        .{
            report.board_rev,
            @as(u32, @truncate(report.serial_hash)),
            if (report.safety_invariant_ok) "OK" else "TRIP",
        },
    ) catch return error.BufferTooSmall;
    try appendLine(&w, meta, cols, &lines_emitted, layout.max_lines);

    const sep_len = @min(cols, 44);
    @memset(line_buf[0..sep_len], '-');
    try appendLine(&w, line_buf[0..sep_len], cols, &lines_emitted, layout.max_lines);

    for (report.stages) |st| {
        const row = std.fmt.bufPrint(
            &line_buf,
            "[{s}] {s:<12} val={d} f=0x{X:0>4}",
            .{ st.outcome.tag(), st.id.displayLabel(), st.detail.measured_i32, st.detail.fault_code },
        ) catch return error.BufferTooSmall;
        try appendLine(&w, row, cols, &lines_emitted, layout.max_lines);
    }

    @memset(line_buf[0..sep_len], '-');
    try appendLine(&w, line_buf[0..sep_len], cols, &lines_emitted, layout.max_lines);

    const ftr = std.fmt.bufPrint(
        &line_buf,
        "PASS:{d} WARN:{d} FAIL:{d} SKIP:{d} {d}ms",
        .{
            report.passCount(),
            report.warnCount(),
            report.failCount(),
            report.skipCount(),
            report.total_duration_ms,
        },
    ) catch return error.BufferTooSmall;
    try appendLine(&w, ftr, cols, &lines_emitted, layout.max_lines);

    return w.slice();
}

pub const BurninCertSummary = struct {
    cycles_completed: u32 = 0,
    fault_count: u32 = 0,
    peak_temp_mc: i32 = 25_000,
    min_batt_mv: u16 = 3_800,
    passed: bool = false,
};

/// 64-byte IEEE CRC-32 `'MFG1'` manufacturing certificate for NVM persistence.
pub const MfgCertificate = struct {
    board_rev: u16 = 0x0101,
    unit_serial_hash: u64 = 0,
    timestamp_unix_s: u64 = 0,
    attempted_mask: u16 = 0,
    passed_mask: u16 = 0,
    warn_mask: u16 = 0,
    failed_mask: u16 = 0,
    burnin_cycles_completed: u32 = 0,
    burnin_faults: u32 = 0,
    epd_vcom_mv: i16 = -1_850,
    peak_temp_dc: i16 = 250,
    min_batt_mv: u16 = 3_800,
    flags: u16 = 0,
    station_id: [station_id_len]u8 = @splat(0),

    pub fn setStationId(self: *MfgCertificate, text: []const u8) void {
        self.station_id = @splat(0);
        const n = @min(text.len, station_id_len);
        @memcpy(self.station_id[0..n], text[0..n]);
    }

    pub fn stationSlice(self: *const MfgCertificate) []const u8 {
        var len: usize = 0;
        while (len < station_id_len and self.station_id[len] != 0) : (len += 1) {}
        return self.station_id[0..len];
    }

    /// Builds a `'MFG1'` manufacturing certificate from a completed `SuiteReport`
    /// and optional burn-in summary. Automatically refuses to set `flag_sealed`
    /// unless all required stages passed, HV safety held, and burn-in (if
    /// supplied) passed.
    pub fn fromSuiteAndBurnin(
        report: *const suite.SuiteReport,
        required_mask: u16,
        timestamp_unix_s: u64,
        station: []const u8,
        burnin_opt: ?BurninCertSummary,
    ) MfgCertificate {
        var cert = MfgCertificate{
            .board_rev = report.board_rev,
            .unit_serial_hash = report.serial_hash,
            .timestamp_unix_s = timestamp_unix_s,
            .attempted_mask = report.attempted_mask,
            .passed_mask = report.passed_mask,
            .warn_mask = report.warn_mask,
            .failed_mask = report.failed_mask,
        };
        cert.setStationId(station);

        const epd_val = report.stage(.epd_vcom).detail.measured_i32;
        cert.epd_vcom_mv = @intCast(std.math.clamp(epd_val, std.math.minInt(i16), std.math.maxInt(i16)));

        const therm_dc = @divTrunc(report.stage(.thermal).detail.measured_i32, 100);
        cert.peak_temp_dc = @intCast(std.math.clamp(therm_dc, std.math.minInt(i16), std.math.maxInt(i16)));

        const fg_mv = report.stage(.charger_fuel_gauge).detail.measured_i32;
        cert.min_batt_mv = if (fg_mv > 0) @intCast(@min(fg_mv, std.math.maxInt(u16))) else 0;

        var burnin_ok = true;
        if (burnin_opt) |bi| {
            cert.burnin_cycles_completed = bi.cycles_completed;
            cert.burnin_faults = bi.fault_count;
            const bi_dc = @divTrunc(bi.peak_temp_mc, 100);
            const bi_dc16: i16 = @intCast(std.math.clamp(bi_dc, std.math.minInt(i16), std.math.maxInt(i16)));
            if (bi_dc16 > cert.peak_temp_dc) cert.peak_temp_dc = bi_dc16;
            if (bi.min_batt_mv > 0 and (cert.min_batt_mv == 0 or bi.min_batt_mv < cert.min_batt_mv)) {
                cert.min_batt_mv = bi.min_batt_mv;
            }
            burnin_ok = bi.passed;
        }

        const req_ok = report.failed_mask == 0 and
            !report.aborted_early and
            ((report.passed_mask | report.warn_mask) & required_mask) == required_mask;

        var flags: u16 = 0;
        if (req_ok) flags |= flag_all_required_passed;
        if (report.safety_invariant_ok) flags |= flag_hv_safety_verified;
        if (burnin_ok) flags |= flag_burnin_passed;
        if (req_ok and report.safety_invariant_ok and burnin_ok) flags |= flag_sealed;
        cert.flags = flags;
        return cert;
    }

    pub fn isFactoryPass(self: *const MfgCertificate) bool {
        const needed = flag_all_required_passed | flag_hv_safety_verified | flag_burnin_passed | flag_sealed;
        return (self.flags & needed) == needed and self.failed_mask == 0;
    }

    /// Encodes the certificate into a fixed 64-byte little-endian NVM buffer
    /// terminated by an IEEE 802.3 CRC-32 checksum.
    pub fn encode(self: *const MfgCertificate, out: []u8) ExportError!void {
        if (out.len < cert_bytes) return error.BufferTooSmall;
        @memcpy(out[0..4], &cert_magic);
        std.mem.writeInt(u16, out[4..6], cert_version, .little);
        std.mem.writeInt(u16, out[6..8], self.board_rev, .little);
        std.mem.writeInt(u64, out[8..16], self.unit_serial_hash, .little);
        std.mem.writeInt(u64, out[16..24], self.timestamp_unix_s, .little);
        std.mem.writeInt(u16, out[24..26], self.attempted_mask, .little);
        std.mem.writeInt(u16, out[26..28], self.passed_mask, .little);
        std.mem.writeInt(u16, out[28..30], self.warn_mask, .little);
        std.mem.writeInt(u16, out[30..32], self.failed_mask, .little);
        std.mem.writeInt(u32, out[32..36], self.burnin_cycles_completed, .little);
        std.mem.writeInt(u32, out[36..40], self.burnin_faults, .little);
        std.mem.writeInt(i16, out[40..42], self.epd_vcom_mv, .little);
        std.mem.writeInt(i16, out[42..44], self.peak_temp_dc, .little);
        std.mem.writeInt(u16, out[44..46], self.min_batt_mv, .little);
        std.mem.writeInt(u16, out[46..48], self.flags, .little);
        @memcpy(out[48..60], &self.station_id);
        const crc = std.hash.Crc32.hash(out[0..60]);
        std.mem.writeInt(u32, out[60..64], crc, .little);
    }

    /// Decodes and validates a 64-byte `'MFG1'` certificate, verifying magic,
    /// version, and IEEE CRC-32 integrity.
    pub fn decode(in: []const u8) ExportError!MfgCertificate {
        if (in.len < cert_bytes) return error.BufferTooSmall;
        if (!std.mem.eql(u8, in[0..4], &cert_magic)) return error.InvalidMagic;
        const ver = std.mem.readInt(u16, in[4..6], .little);
        if (ver != cert_version) return error.UnsupportedVersion;
        const expected_crc = std.mem.readInt(u32, in[60..64], .little);
        const actual_crc = std.hash.Crc32.hash(in[0..60]);
        if (expected_crc != actual_crc) return error.BadChecksum;

        var cert = MfgCertificate{
            .board_rev = std.mem.readInt(u16, in[6..8], .little),
            .unit_serial_hash = std.mem.readInt(u64, in[8..16], .little),
            .timestamp_unix_s = std.mem.readInt(u64, in[16..24], .little),
            .attempted_mask = std.mem.readInt(u16, in[24..26], .little),
            .passed_mask = std.mem.readInt(u16, in[26..28], .little),
            .warn_mask = std.mem.readInt(u16, in[28..30], .little),
            .failed_mask = std.mem.readInt(u16, in[30..32], .little),
            .burnin_cycles_completed = std.mem.readInt(u32, in[32..36], .little),
            .burnin_faults = std.mem.readInt(u32, in[36..40], .little),
            .epd_vcom_mv = std.mem.readInt(i16, in[40..42], .little),
            .peak_temp_dc = std.mem.readInt(i16, in[42..44], .little),
            .min_batt_mv = std.mem.readInt(u16, in[44..46], .little),
            .flags = std.mem.readInt(u16, in[46..48], .little),
        };
        @memcpy(&cert.station_id, in[48..60]);
        return cert;
    }

    pub fn formatJson(self: *const MfgCertificate, out: []u8) ExportError![]const u8 {
        var w = Writer{ .buf = out };
        try w.print(
            "{{\"magic\":\"MFG1\",\"version\":{d},\"board_rev\":{d}," ++
                "\"serial_hash\":\"0x{X:0>16}\",\"timestamp_unix_s\":{d}," ++
                "\"passed_mask\":{d},\"failed_mask\":{d},\"burnin_cycles\":{d}," ++
                "\"burnin_faults\":{d},\"epd_vcom_mv\":{d},\"peak_temp_dc\":{d}," ++
                "\"min_batt_mv\":{d},\"factory_pass\":{s},\"station\":",
            .{
                cert_version,
                self.board_rev,
                self.unit_serial_hash,
                self.timestamp_unix_s,
                self.passed_mask,
                self.failed_mask,
                self.burnin_cycles_completed,
                self.burnin_faults,
                self.epd_vcom_mv,
                self.peak_temp_dc,
                self.min_batt_mv,
                if (self.isFactoryPass()) "true" else "false",
            },
        );
        try w.writeJsonString(self.stationSlice());
        try w.writeByte('}');
        return w.slice();
    }
};

fn samplePassingReport() suite.SuiteReport {
    var r = suite.SuiteReport{
        .board_rev = 0x0101,
        .serial_hash = 0x1122_3344_5566_7788,
        .attempted_mask = suite.all_stages_mask,
        .passed_mask = suite.all_stages_mask,
        .total_duration_ms = 85,
    };
    for (0..suite.stage_count) |i| {
        r.stages[i].outcome = .pass;
        r.stages[i].duration_ms = 8;
        r.stages[i].detail.setNote("ok");
    }
    r.stages[suite.StageId.charger_fuel_gauge.index()].detail.measured_i32 = 3_950;
    r.stages[suite.StageId.thermal.index()].detail.measured_i32 = 34_200;
    r.stages[suite.StageId.epd_vcom.index()].detail.measured_i32 = -1_820;
    r.stages[suite.StageId.comms.index()].detail.setNote("id=\"C6\"\\ok");
    return r;
}

test "JSON exporter escapes special characters and parses cleanly with std.json" {
    const r = samplePassingReport();
    var buf: [2048]u8 = undefined;
    const json = try formatSuiteJson(&r, &buf);

    try std.testing.expect(std.mem.indexOf(u8, json, "\"verdict\":\"PASS\"") != null);
    try std.testing.expect(std.mem.indexOf(u8, json, "id=\\\"C6\\\"\\\\ok") != null);

    // Validate strict RFC 8259 JSON syntax on host using std.json.
    var parsed = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, json, .{});
    defer parsed.deinit();
    const obj = parsed.value.object;
    try std.testing.expectEqualStrings("PASS", obj.get("verdict").?.string);
    try std.testing.expectEqual(@as(usize, 10), obj.get("stages").?.array.items.len);

    var tiny: [32]u8 = undefined;
    try std.testing.expectError(error.BufferTooSmall, formatSuiteJson(&r, &tiny));
}

test "E-Ink report formatter enforces column width and renders all 10 stages" {
    const r = samplePassingReport();
    var buf: [1024]u8 = undefined;
    const screen = try formatEinkReport(&r, .{ .cols = 40, .max_lines = 20 }, &buf);

    try std.testing.expect(std.mem.indexOf(u8, screen, "RA8 BRINGUP DIAGNOSTICS [PASS]") != null);
    try std.testing.expect(std.mem.indexOf(u8, screen, "[PASS] EPD VCOM") != null);

    var line_count: usize = 0;
    var it = std.mem.splitScalar(u8, screen, '\n');
    while (it.next()) |line| {
        try std.testing.expect(line.len <= 40);
        line_count += 1;
    }
    try std.testing.expect(line_count <= 20);
    try std.testing.expect(line_count >= 14);
}

test "MFG1 certificate encodes 64-byte CRC-32 NVM blob and rejects bit-flips or failed suites" {
    const r = samplePassingReport();
    const cert = MfgCertificate.fromSuiteAndBurnin(
        &r,
        suite.all_stages_mask,
        1_766_600_000,
        "FAB-LINE-01",
        .{ .cycles_completed = 20, .fault_count = 0, .peak_temp_mc = 43_500, .min_batt_mv = 3_810, .passed = true },
    );
    try std.testing.expect(cert.isFactoryPass());
    try std.testing.expectEqual(@as(i16, -1_820), cert.epd_vcom_mv);
    try std.testing.expectEqual(@as(i16, 435), cert.peak_temp_dc);
    try std.testing.expectEqual(@as(u16, 3_810), cert.min_batt_mv);
    try std.testing.expectEqualStrings("FAB-LINE-01", cert.stationSlice());

    var raw: [cert_bytes]u8 = undefined;
    try cert.encode(&raw);
    const decoded = try MfgCertificate.decode(&raw);
    try std.testing.expectEqual(cert.unit_serial_hash, decoded.unit_serial_hash);
    try std.testing.expectEqual(cert.epd_vcom_mv, decoded.epd_vcom_mv);
    try std.testing.expect(decoded.isFactoryPass());

    var jbuf: [512]u8 = undefined;
    const cjson = try decoded.formatJson(&jbuf);
    try std.testing.expect(std.mem.indexOf(u8, cjson, "\"factory_pass\":true") != null);

    // Flip 1 bit in payload -> CRC-32 must fail.
    raw[20] ^= 0x01;
    try std.testing.expectError(error.BadChecksum, MfgCertificate.decode(&raw));
    raw[20] ^= 0x01;
    raw[0] = 'X';
    try std.testing.expectError(error.InvalidMagic, MfgCertificate.decode(&raw));

    // Unsealed when any stage failed.
    var bad_r = r;
    bad_r.failed_mask = suite.StageId.camera.bit();
    const unsealed = MfgCertificate.fromSuiteAndBurnin(&bad_r, suite.all_stages_mask, 1_766_600_000, "FAB-01", null);
    try std.testing.expect(!unsealed.isFactoryPass());
    try std.testing.expectEqual(@as(u16, 0), unsealed.flags & flag_sealed);
}

test "formatEinkReport handles tiny buffer and extreme numeric report fields cleanly" {
    var rep = suite.SuiteReport{
        .board_rev = 0xFFFF,
        .serial_hash = std.math.maxInt(u64),
        .total_duration_ms = std.math.maxInt(u32),
    };
    rep.stages[0].detail.measured_i32 = std.math.minInt(i32);
    rep.stages[0].detail.fault_code = 0xFFFF;
    var tiny: [4]u8 = undefined;
    try std.testing.expectError(ExportError.BufferTooSmall, formatEinkReport(&rep, .{}, &tiny));
    var big: [2048]u8 = undefined;
    const text = try formatEinkReport(&rep, .{}, &big);
    try std.testing.expect(text.len > 0);
}
