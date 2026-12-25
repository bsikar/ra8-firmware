//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap support-bundle JSON exporter with strict PII and secret scrubbing:
//! - Combines `'MFG1'` manufacturing certificate, crash register summary,
//!   optional bringup POST summary, and bounded `FlightRecorder` event tail
//!   into a single RFC 8259 JSON support bundle.
//! - Scrubs passwords, Wi-Fi PSKs/SSIDs, Bearer/Basic tokens, JWTs, API keys,
//!   email addresses, IPv4 addresses, MAC addresses, and user home-directory
//!   paths from every free-text field before JSON escaping.

const std = @import("std");
const flight_recorder = @import("flight_recorder.zig");
const suite = @import("suite.zig");
const telemetry_export = @import("telemetry_export.zig");

pub const redacted_marker: []const u8 = "[REDACTED]";
pub const max_scrub_tmp_bytes: usize = 256;

pub const BundleError = error{
    BufferTooSmall,
};

pub const ScrubResult = struct {
    slice: []const u8,
    redactions: u32,
};

pub const CrashSummary = struct {
    valid: bool = false,
    core_id: u8 = 0,
    boot_count: u32 = 0,
    cfsr: u32 = 0,
    hfsr: u32 = 0,
    mmfar: u32 = 0,
    bfar: u32 = 0,
    pc: u32 = 0,
    lr: u32 = 0,
    sp: u32 = 0,
    panic_msg: []const u8 = "",
};

pub const SupportBundleInput = struct {
    firmware_version: []const u8 = "0.1.0",
    uptime_ms: u64 = 0,
    device_note: []const u8 = "",
    cert: ?*const telemetry_export.MfgCertificate = null,
    crash: ?CrashSummary = null,
    suite_report: ?*const suite.SuiteReport = null,
    flight_events: []const flight_recorder.FlightEvent = &.{},
    flight_deduped_total: u32 = 0,
    flight_storm_dropped: u32 = 0,
    max_flight_events: usize = 16,
};

pub const BundleExportStats = struct {
    json: []const u8,
    events_exported: usize,
    redactions_applied: u32,
};

fn toLowerAscii(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

fn isAlphaNum(c: u8) bool {
    return (c >= 'a' and c <= 'z') or (c >= 'A' and c <= 'Z') or (c >= '0' and c <= '9');
}

fn isHex(c: u8) bool {
    return (c >= '0' and c <= '9') or (c >= 'a' and c <= 'f') or (c >= 'A' and c <= 'F');
}

fn isEmailLocalChar(c: u8) bool {
    return isAlphaNum(c) or c == '.' or c == '_' or c == '%' or c == '+' or c == '-';
}

fn isEmailDomainChar(c: u8) bool {
    return isAlphaNum(c) or c == '.' or c == '-';
}

fn isValueDelim(c: u8) bool {
    return c == ' ' or c == '\t' or c == '\r' or c == '\n' or
        c == ',' or c == ';' or c == '&' or c == '"' or c == '\'' or
        c == '}' or c == ']' or c == ')' or c == '>';
}

fn isTokenChar(c: u8) bool {
    return isAlphaNum(c) or c == '_' or c == '-' or c == '.' or c == ':' or c == '+' or c == '/' or c == '=';
}

fn startsWithIgnoreCase(hay: []const u8, needle: []const u8) bool {
    if (hay.len < needle.len) return false;
    for (needle, 0..) |nc, idx| {
        if (toLowerAscii(hay[idx]) != toLowerAscii(nc)) return false;
    }
    return true;
}

fn matchSecretKeyPrefix(s: []const u8) ?usize {
    const keys = [_][]const u8{
        "passphrase",
        "password",
        "passwd",
        "access_token",
        "refresh_token",
        "authorization",
        "set-cookie",
        "x-api-key",
        "api_key",
        "apikey",
        "secret",
        "cookie",
        "token",
        "ssid",
        "psk",
        "pin",
    };
    for (keys) |key| {
        if (!startsWithIgnoreCase(s, key)) continue;
        var idx: usize = key.len;
        // Skip optional closing quote in JSON-like fragments: "token":"val"
        if (idx < s.len and (s[idx] == '"' or s[idx] == '\'')) idx += 1;
        while (idx < s.len and s[idx] == ' ') : (idx += 1) {}
        if (idx >= s.len) continue;
        if (s[idx] != '=' and s[idx] != ':') continue;
        idx += 1;
        while (idx < s.len and s[idx] == ' ') : (idx += 1) {}
        return idx;
    }
    return null;
}

fn matchAuthSchemePrefix(s: []const u8) ?usize {
    const schemes = [_][]const u8{ "bearer ", "basic " };
    for (schemes) |sc| {
        if (startsWithIgnoreCase(s, sc)) {
            var idx: usize = sc.len;
            while (idx < s.len and s[idx] == ' ') : (idx += 1) {}
            if (idx < s.len and !isValueDelim(s[idx])) return idx;
        }
    }
    return null;
}

fn matchKnownTokenPrefix(s: []const u8) ?usize {
    const prefixes = [_][]const u8{ "github_pat_", "ghp_", "gho_", "ghu_", "ghs_", "perm:", "sk-", "AIza", "AKIA", "eyJ" };
    for (prefixes) |pf| {
        if (std.mem.startsWith(u8, s, pf)) {
            var end: usize = pf.len;
            while (end < s.len and isTokenChar(s[end])) : (end += 1) {}
            if (end >= pf.len + 4) return end;
        }
    }
    return null;
}

fn matchUserHomePath(s: []const u8) ?struct { keep_len: usize, total_len: usize } {
    const prefixes = [_][]const u8{ "/home/", "/Users/", "C:\\Users\\", "c:\\users\\" };
    for (prefixes) |pf| {
        if (startsWithIgnoreCase(s, pf)) {
            var end: usize = pf.len;
            while (end < s.len and s[end] != '/' and s[end] != '\\' and !isValueDelim(s[end])) : (end += 1) {}
            if (end > pf.len) return .{ .keep_len = pf.len, .total_len = end };
        }
    }
    return null;
}

fn matchEmail(s: []const u8) ?usize {
    var i: usize = 0;
    while (i < s.len and isEmailLocalChar(s[i])) : (i += 1) {}
    if (i == 0 or i >= s.len or s[i] != '@') return null;
    i += 1;
    const dom_start = i;
    var saw_dot = false;
    while (i < s.len and isEmailDomainChar(s[i])) : (i += 1) {
        if (s[i] == '.') saw_dot = true;
    }
    if (!saw_dot or i <= dom_start + 2 or s[i - 1] == '.') return null;
    return i;
}

fn matchIpv4(s: []const u8) ?usize {
    var i: usize = 0;
    for (0..4) |oct| {
        if (oct > 0) {
            if (i >= s.len or s[i] != '.') return null;
            i += 1;
        }
        var digits: usize = 0;
        var val: u16 = 0;
        while (i < s.len and s[i] >= '0' and s[i] <= '9') : (i += 1) {
            val = val * 10 + (s[i] - '0');
            digits += 1;
            if (digits > 3) return null;
        }
        if (digits == 0 or val > 255) return null;
    }
    if (i < s.len and (isAlphaNum(s[i]) or s[i] == '.')) return null;
    return i;
}

fn matchMacAddress(s: []const u8) ?usize {
    if (s.len < 17) return null;
    const sep = s[2];
    if (sep != ':' and sep != '-') return null;
    for (0..6) |grp| {
        const base = grp * 3;
        if (!isHex(s[base]) or !isHex(s[base + 1])) return null;
        if (grp < 5 and s[base + 2] != sep) return null;
    }
    if (s.len > 17 and (isHex(s[17]) or s[17] == sep)) return null;
    return 17;
}

fn scanSecretValueEnd(s: []const u8, start: usize) usize {
    var end = start;
    if (end < s.len and (s[end] == '"' or s[end] == '\'')) {
        const q = s[end];
        end += 1;
        while (end < s.len and s[end] != q and s[end] != '\n' and s[end] != '\r') : (end += 1) {}
        if (end < s.len and s[end] == q) end += 1;
        return end;
    }
    // Handle `Authorization: Bearer <token>` / `Authorization: Basic <b64>`.
    if (startsWithIgnoreCase(s[end..], "bearer ")) {
        end += 7;
        while (end < s.len and s[end] == ' ') : (end += 1) {}
    } else if (startsWithIgnoreCase(s[end..], "basic ")) {
        end += 6;
        while (end < s.len and s[end] == ' ') : (end += 1) {}
    }
    while (end < s.len and !isValueDelim(s[end])) : (end += 1) {}
    return end;
}

/// Zero-heap single-pass PII & secret scrubber. Replaces matched credentials,
/// tokens, emails, IPs, MACs, and home-directory usernames with `[REDACTED]`.
pub fn scrubText(input: []const u8, out: []u8) BundleError!ScrubResult {
    var pos: usize = 0;
    var i: usize = 0;
    var redactions: u32 = 0;

    const emit = struct {
        fn write(dst: []u8, p: *usize, bytes: []const u8) BundleError!void {
            if (bytes.len > dst.len - p.*) return error.BufferTooSmall;
            @memcpy(dst[p.* .. p.* + bytes.len], bytes);
            p.* += bytes.len;
        }
    }.write;

    while (i < input.len) {
        const rem = input[i..];
        const prev_boundary = (i == 0) or !isAlphaNum(input[i - 1]);

        // 1. Key=value / Key: value secret patterns.
        if (prev_boundary) {
            if (matchSecretKeyPrefix(rem)) |val_rel| {
                const val_abs = i + val_rel;
                const val_end = scanSecretValueEnd(input, val_abs);
                if (val_end > val_abs) {
                    try emit(out, &pos, input[i..val_abs]);
                    try emit(out, &pos, redacted_marker);
                    redactions += 1;
                    i = val_end;
                    continue;
                }
            }
            if (matchAuthSchemePrefix(rem)) |val_rel| {
                const val_abs = i + val_rel;
                const val_end = scanSecretValueEnd(input, val_abs);
                if (val_end > val_abs) {
                    try emit(out, &pos, input[i..val_abs]);
                    try emit(out, &pos, redacted_marker);
                    redactions += 1;
                    i = val_end;
                    continue;
                }
            }
            if (matchKnownTokenPrefix(rem)) |tok_len| {
                try emit(out, &pos, redacted_marker);
                redactions += 1;
                i += tok_len;
                continue;
            }
            if (matchUserHomePath(rem)) |hp| {
                try emit(out, &pos, rem[0..hp.keep_len]);
                try emit(out, &pos, redacted_marker);
                redactions += 1;
                i += hp.total_len;
                continue;
            }
            if (matchMacAddress(rem)) |mac_len| {
                try emit(out, &pos, redacted_marker);
                redactions += 1;
                i += mac_len;
                continue;
            }
            if (matchIpv4(rem)) |ip_len| {
                try emit(out, &pos, redacted_marker);
                redactions += 1;
                i += ip_len;
                continue;
            }
            if (matchEmail(rem)) |em_len| {
                try emit(out, &pos, redacted_marker);
                redactions += 1;
                i += em_len;
                continue;
            }
        }

        if (pos >= out.len) return error.BufferTooSmall;
        out[pos] = input[i];
        pos += 1;
        i += 1;
    }

    return .{ .slice = out[0..pos], .redactions = redactions };
}

const JsonWriter = struct {
    buf: []u8,
    pos: usize = 0,
    redactions: u32 = 0,

    fn writeAll(self: *JsonWriter, bytes: []const u8) BundleError!void {
        if (bytes.len > self.buf.len - self.pos) return error.BufferTooSmall;
        @memcpy(self.buf[self.pos .. self.pos + bytes.len], bytes);
        self.pos += bytes.len;
    }

    fn writeByte(self: *JsonWriter, b: u8) BundleError!void {
        if (self.pos >= self.buf.len) return error.BufferTooSmall;
        self.buf[self.pos] = b;
        self.pos += 1;
    }

    fn print(self: *JsonWriter, comptime fmt: []const u8, args: anytype) BundleError!void {
        const w = std.fmt.bufPrint(self.buf[self.pos..], fmt, args) catch return error.BufferTooSmall;
        self.pos += w.len;
    }

    fn writeScrubbedJsonString(self: *JsonWriter, raw: []const u8) BundleError!void {
        var tmp: [max_scrub_tmp_bytes * 2]u8 = undefined;
        const clamped = raw[0..@min(raw.len, max_scrub_tmp_bytes / 2)];
        const sc = try scrubText(clamped, &tmp);
        self.redactions +|= sc.redactions;

        try self.writeByte('"');
        for (sc.slice) |ch| {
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

/// Convenience helper pulling the tail directly from a `FlightRecorder(N)`.
pub fn exportFromRecorder(
    comptime cap: usize,
    rec: *const flight_recorder.FlightRecorder(cap),
    base_input: SupportBundleInput,
    out: []u8,
) BundleError!BundleExportStats {
    var tail_buf: [cap]flight_recorder.FlightEvent = undefined;
    const n = rec.copyTail(&tail_buf);
    var in = base_input;
    in.flight_events = tail_buf[0..n];
    in.flight_deduped_total = rec.deduped_total;
    in.flight_storm_dropped = rec.storm_dropped_total;
    return exportSupportBundle(in, out);
}

/// Exports a complete, strictly PII/secret-scrubbed RFC 8259 JSON support
/// bundle combining `'MFG1'` cert, crash summary, optional bringup POST, and
/// flight-recorder tail without any heap allocations.
pub fn exportSupportBundle(in: SupportBundleInput, out: []u8) BundleError!BundleExportStats {
    var w = JsonWriter{ .buf = out };
    try w.writeAll("{\"schema\":\"ra8-support-bundle-v1\",\"firmware_version\":");
    try w.writeScrubbedJsonString(in.firmware_version);
    try w.print(",\"uptime_ms\":{d},\"device_note\":", .{in.uptime_ms});
    try w.writeScrubbedJsonString(in.device_note);

    // 1. MFG1 Certificate section.
    try w.writeAll(",\"mfg_cert\":");
    if (in.cert) |c| {
        try w.print(
            "{{\"board_rev\":{d},\"serial_hash\":\"0x{X:0>16}\",\"timestamp_unix_s\":{d}," ++
                "\"passed_mask\":{d},\"failed_mask\":{d},\"burnin_cycles\":{d}," ++
                "\"epd_vcom_mv\":{d},\"peak_temp_dc\":{d},\"min_batt_mv\":{d}," ++
                "\"factory_pass\":{s},\"station\":",
            .{
                c.board_rev,
                c.unit_serial_hash,
                c.timestamp_unix_s,
                c.passed_mask,
                c.failed_mask,
                c.burnin_cycles_completed,
                c.epd_vcom_mv,
                c.peak_temp_dc,
                c.min_batt_mv,
                if (c.isFactoryPass()) "true" else "false",
            },
        );
        try w.writeScrubbedJsonString(c.stationSlice());
        try w.writeByte('}');
    } else {
        try w.writeAll("null");
    }

    // 2. Crash summary section.
    try w.writeAll(",\"crash\":");
    if (in.crash) |cr| {
        try w.print(
            "{{\"valid\":{s},\"core_id\":{d},\"boot_count\":{d}," ++
                "\"cfsr\":\"0x{X:0>8}\",\"hfsr\":\"0x{X:0>8}\"," ++
                "\"mmfar\":\"0x{X:0>8}\",\"bfar\":\"0x{X:0>8}\"," ++
                "\"pc\":\"0x{X:0>8}\",\"lr\":\"0x{X:0>8}\",\"sp\":\"0x{X:0>8}\",\"panic_msg\":",
            .{
                if (cr.valid) "true" else "false",
                cr.core_id,
                cr.boot_count,
                cr.cfsr,
                cr.hfsr,
                cr.mmfar,
                cr.bfar,
                cr.pc,
                cr.lr,
                cr.sp,
            },
        );
        try w.writeScrubbedJsonString(cr.panic_msg);
        try w.writeByte('}');
    } else {
        try w.writeAll("null");
    }

    // 3. Optional bringup POST summary.
    try w.writeAll(",\"post\":");
    if (in.suite_report) |sr| {
        try w.print(
            "{{\"verdict\":\"{s}\",\"passed\":{d},\"warn\":{d},\"failed\":{d},\"safety_ok\":{s}}}",
            .{
                if (sr.allPassed()) "PASS" else "FAIL",
                sr.passCount(),
                sr.warnCount(),
                sr.failCount(),
                if (sr.safety_invariant_ok) "true" else "false",
            },
        );
    } else {
        try w.writeAll("null");
    }

    // 4. Flight-recorder tail.
    const emit_count = @min(in.flight_events.len, in.max_flight_events);
    const start_idx = in.flight_events.len - emit_count;
    try w.print(
        ",\"flight_recorder\":{{\"deduped\":{d},\"storm_dropped\":{d},\"events\":[",
        .{ in.flight_deduped_total, in.flight_storm_dropped },
    );
    for (0..emit_count) |i| {
        const ev = &in.flight_events[start_idx + i];
        if (i != 0) try w.writeByte(',');
        try w.print(
            "{{\"seq\":{d},\"ts_ms\":{d},\"last_ms\":{d},\"domain\":\"{s}\"," ++
                "\"sev\":\"{s}\",\"code\":{d},\"val\":{d},\"reps\":{d},\"tag\":",
            .{
                ev.seq,
                ev.timestamp_ms,
                ev.last_seen_ms,
                ev.domain.name(),
                ev.severity.name(),
                ev.code,
                ev.value_i32,
                ev.repeat_count,
            },
        );
        try w.writeScrubbedJsonString(ev.tag());
        try w.writeByte('}');
    }
    try w.print("]}},\"redactions_applied\":{d}}}", .{w.redactions});

    return .{
        .json = w.buf[0..w.pos],
        .events_exported = emit_count,
        .redactions_applied = w.redactions,
    };
}

test "scrubText redacts adversarial tokens, Wi-Fi PSKs, emails, MACs, IPv4, and home paths" {
    var out: [512]u8 = undefined;

    const sample =
        "wifi ssid=CafeGuest psk=Hunter2Secret! auth=Bearer eyJhbGciOiJIUzI1NiJ9.payload.sig " ++
        "gh=ghp_0123456789abcdef user=alice.test@example.org ip=203.0.113.42 mac=AA:BB:CC:DD:EE:FF " ++
        "path=/home/jdoe/key.pem token=\"yt_secret_99\"";
    const res = try scrubText(sample, &out);

    try std.testing.expect(res.redactions >= 8);
    const forbidden = [_][]const u8{
        "CafeGuest",
        "Hunter2Secret!",
        "eyJhbGciOi",
        "ghp_0123456789abcdef",
        "alice.test@example.org",
        "203.0.113.42",
        "AA:BB:CC:DD:EE:FF",
        "jdoe",
        "yt_secret_99",
    };
    for (forbidden) |secret| {
        try std.testing.expect(std.mem.indexOf(u8, res.slice, secret) == null);
    }
    try std.testing.expect(std.mem.indexOf(u8, res.slice, "[REDACTED]") != null);
}

test "exportSupportBundle produces valid scrubbed RFC 8259 JSON with MFG1, crash, and flight tail" {
    var rec = flight_recorder.FlightRecorder(8).init(.{ .dedup_window_ms = 500 });
    _ = rec.record(100, .power, .info, 1, 3_300, "rail_ok");
    _ = rec.record(200, .wifi, .warn, 2, -80, "psk=MyWifi99");
    _ = rec.record(300, .audio_fault, .critical, 7, 120, "dc_trip");

    var cert = telemetry_export.MfgCertificate{
        .board_rev = 0x0101,
        .unit_serial_hash = 0xAABB_CCDD_1122_3344,
        .timestamp_unix_s = 1_766_620_000,
        .attempted_mask = suite.all_stages_mask,
        .passed_mask = suite.all_stages_mask,
        .epd_vcom_mv = -1_840,
        .peak_temp_dc = 385,
        .min_batt_mv = 3_880,
        .flags = telemetry_export.flag_all_required_passed |
            telemetry_export.flag_hv_safety_verified |
            telemetry_export.flag_burnin_passed |
            telemetry_export.flag_sealed,
    };
    cert.setStationId("FAB-01");

    var out: [4096]u8 = undefined;
    const stats = try exportFromRecorder(8, &rec, .{
        .firmware_version = "0.1.0-rc1",
        .uptime_ms = 42_000,
        .device_note = "owner=bob@example.com api_key=sk-live-99887766",
        .cert = &cert,
        .crash = .{
            .valid = true,
            .core_id = 0,
            .boot_count = 3,
            .cfsr = 0x0000_8200,
            .pc = 0x0201_1234,
            .panic_msg = "Authorization: Bearer secretTok12345 at /Users/devuser/main.zig",
        },
        .max_flight_events = 2,
    }, &out);

    try std.testing.expectEqual(@as(usize, 2), stats.events_exported);
    try std.testing.expect(stats.redactions_applied >= 5);

    const leaked = [_][]const u8{
        "MyWifi99",
        "bob@example.com",
        "sk-live-99887766",
        "secretTok12345",
        "devuser",
    };
    for (leaked) |s| {
        try std.testing.expect(std.mem.indexOf(u8, stats.json, s) == null);
    }

    // Parse with std.json to guarantee strict RFC 8259 validity.
    var parsed = try std.json.parseFromSlice(std.json.Value, std.testing.allocator, stats.json, .{});
    defer parsed.deinit();
    const root_obj = parsed.value.object;
    try std.testing.expectEqualStrings("ra8-support-bundle-v1", root_obj.get("schema").?.string);
    const fr = root_obj.get("flight_recorder").?.object;
    try std.testing.expectEqual(@as(usize, 2), fr.get("events").?.array.items.len);

    var tiny: [64]u8 = undefined;
    try std.testing.expectError(error.BufferTooSmall, exportFromRecorder(8, &rec, .{}, &tiny));
}

test "scrubText redacts Windows paths, Basic auth, perm tokens, PINs, and preserves benign telemetry" {
    var out: [512]u8 = undefined;
    const adv = "Basic dXNlcjpwYXNz perm:abc123456789 pin=482910 C:\\Users\\testacct\\doc.epub {\"password\":\"topsecret\"}";
    const r1 = try scrubText(adv, &out);
    try std.testing.expect(r1.redactions >= 5);
    const forbidden = [_][]const u8{ "dXNlcjpwYXNz", "abc123456789", "482910", "testacct", "topsecret" };
    for (forbidden) |s| {
        try std.testing.expect(std.mem.indexOf(u8, r1.slice, s) == null);
    }

    const benign = "rev=0x0101 fw=0.1.0 vbat=3920mV temp=34.2C vcom=-1850mV audio=0x3F";
    const r2 = try scrubText(benign, &out);
    try std.testing.expectEqual(@as(u32, 0), r2.redactions);
    try std.testing.expectEqualStrings(benign, r2.slice);
}

test "support_bundle scrubs dense repeated secrets without internal scratch overflow" {
    const dense = "pin=1 pin=2 pin=3 pin=4 pin=5 pin=6 pin=7 pin=8 pin=9 pin=0 pin=a pin=b pin=c pin=d pin=e pin=f pin=g pin=h pin=i pin=j";
    var out: [4096]u8 = undefined;
    const stats = try exportSupportBundle(.{ .device_note = dense }, &out);
    try std.testing.expect(stats.redactions_applied >= 15);
    try std.testing.expect(std.mem.indexOf(u8, stats.json, "pin=1") == null);
    try std.testing.expect(std.mem.indexOf(u8, stats.json, "[REDACTED]") != null);
}
