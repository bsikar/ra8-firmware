//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap strict RFC 8259 KOReader progress sync API (`kosync`) JSON parser
//! and formatter. Uses pure integer fixed-point math (`0..1_000_000` ppm),
//! strict 32-hex MD5 document validation, percentage clamping, and CR/LF/control
//! character injection rejection.

const std = @import("std");

pub const Error = error{
    BufferTooSmall,
    InvalidJson,
    DuplicateKey,
    MissingField,
    InvalidDocumentMd5,
    FieldTooLong,
    ControlCharForbidden,
    PercentageOutOfRange,
    NestingTooDeep,
};

pub const md5_hex_len: usize = 32;
pub const max_progress_len: usize = 128;
pub const max_device_len: usize = 48;
pub const max_device_id_len: usize = 48;
pub const max_percentage_ppm: u32 = 1_000_000;
pub const max_skip_depth: usize = 8;

/// KOReader `/syncs/progress` payload with fixed inline buffers and float-free
/// percentage representation (`percentage_ppm` in `0..1_000_000`).
pub const KosyncProgress = struct {
    document: [md5_hex_len]u8 = @splat('0'),
    progress: [max_progress_len]u8 = @splat(0),
    progress_len: u8 = 0,
    percentage_ppm: u32 = 0,
    device: [max_device_len]u8 = @splat(0),
    device_len: u8 = 0,
    device_id: [max_device_id_len]u8 = @splat(0),
    device_id_len: u8 = 0,
    timestamp: i64 = 0,
    percentage_was_clamped: bool = false,

    pub fn init(
        document_md5: []const u8,
        progress: []const u8,
        percentage_ppm: u32,
        device: []const u8,
        device_id: []const u8,
        timestamp: i64,
    ) Error!KosyncProgress {
        if (!isValidMd5Hex(document_md5)) return error.InvalidDocumentMd5;
        if (progress.len == 0 or progress.len > max_progress_len) return error.FieldTooLong;
        if (device.len == 0 or device.len > max_device_len) return error.FieldTooLong;
        if (device_id.len == 0 or device_id.len > max_device_id_len) return error.FieldTooLong;
        try ensureNoControlChars(progress);
        try ensureNoControlChars(device);
        try ensureNoControlChars(device_id);

        var out = KosyncProgress{
            .progress_len = @intCast(progress.len),
            .percentage_ppm = @min(percentage_ppm, max_percentage_ppm),
            .device_len = @intCast(device.len),
            .device_id_len = @intCast(device_id.len),
            .timestamp = timestamp,
            .percentage_was_clamped = percentage_ppm > max_percentage_ppm,
        };
        for (document_md5, 0..) |c, i| {
            out.document[i] = asciiLower(c);
        }
        @memcpy(out.progress[0..progress.len], progress);
        @memcpy(out.device[0..device.len], device);
        @memcpy(out.device_id[0..device_id.len], device_id);
        return out;
    }

    pub fn documentSlice(self: *const KosyncProgress) []const u8 {
        return &self.document;
    }

    pub fn progressSlice(self: *const KosyncProgress) []const u8 {
        return self.progress[0..self.progress_len];
    }

    pub fn deviceSlice(self: *const KosyncProgress) []const u8 {
        return self.device[0..self.device_len];
    }

    pub fn deviceIdSlice(self: *const KosyncProgress) []const u8 {
        return self.device_id[0..self.device_id_len];
    }

    /// Converts `percentage_ppm` (`0..1_000_000`) to `0..1000` permille matching
    /// `conflict.ReadingPosition.progress_permille`.
    pub fn percentagePermille(self: *const KosyncProgress) u16 {
        return @intCast((self.percentage_ppm + 500) / 1000);
    }
};

pub const ParseOptions = struct {
    /// When true, values outside `[0.0, 1.0]` are clamped instead of returning
    /// `error.PercentageOutOfRange`.
    clamp_percentage: bool = true,
};

fn asciiLower(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

fn isHexDigit(c: u8) bool {
    return (c >= '0' and c <= '9') or
        (c >= 'a' and c <= 'f') or
        (c >= 'A' and c <= 'F');
}

pub fn isValidMd5Hex(s: []const u8) bool {
    if (s.len != md5_hex_len) return false;
    for (s) |c| {
        if (!isHexDigit(c)) return false;
    }
    return true;
}

fn ensureNoControlChars(s: []const u8) Error!void {
    for (s) |c| {
        if (c < 0x20 or c == 0x7F) return error.ControlCharForbidden;
    }
}

/// Formats a validated HTTP request path `"/syncs/progress/<32-lower-hex>"`.
pub fn formatDocumentPath(document_md5: []const u8, out: []u8) Error![]const u8 {
    if (!isValidMd5Hex(document_md5)) return error.InvalidDocumentMd5;
    const prefix = "/syncs/progress/";
    const total = prefix.len + md5_hex_len;
    if (out.len < total) return error.BufferTooSmall;
    @memcpy(out[0..prefix.len], prefix);
    for (document_md5, 0..) |c, i| {
        out[prefix.len + i] = asciiLower(c);
    }
    return out[0..total];
}

fn writeEscapedJsonString(out: []u8, pos: *usize, text: []const u8) Error!void {
    try ensureNoControlChars(text);
    if (pos.* >= out.len) return error.BufferTooSmall;
    out[pos.*] = '"';
    pos.* += 1;
    for (text) |c| {
        if (c == '"' or c == '\\') {
            if (pos.* + 2 > out.len) return error.BufferTooSmall;
            out[pos.*] = '\\';
            out[pos.* + 1] = c;
            pos.* += 2;
        } else {
            if (pos.* + 1 > out.len) return error.BufferTooSmall;
            out[pos.*] = c;
            pos.* += 1;
        }
    }
    if (pos.* >= out.len) return error.BufferTooSmall;
    out[pos.*] = '"';
    pos.* += 1;
}

fn writeRaw(out: []u8, pos: *usize, raw: []const u8) Error!void {
    if (raw.len > out.len - pos.*) return error.BufferTooSmall;
    @memcpy(out[pos.* .. pos.* + raw.len], raw);
    pos.* += raw.len;
}

fn writePpmDecimal(out: []u8, pos: *usize, ppm_in: u32) Error!void {
    const ppm = @min(ppm_in, max_percentage_ppm);
    const whole = ppm / 1_000_000;
    const frac = ppm % 1_000_000;
    var tmp: [8]u8 = undefined;
    tmp[0] = '0' + @as(u8, @intCast(whole));
    tmp[1] = '.';
    var rem = frac;
    var i: usize = 6;
    while (i > 0) : (i -= 1) {
        tmp[1 + i] = '0' + @as(u8, @intCast(rem % 10));
        rem /= 10;
    }
    try writeRaw(out, pos, &tmp);
}

fn writeI64Ascii(out: []u8, pos: *usize, val: i64) Error!void {
    var tmp: [24]u8 = undefined;
    const slice = std.fmt.bufPrint(&tmp, "{d}", .{val}) catch return error.BufferTooSmall;
    try writeRaw(out, pos, slice);
}

/// Formats `KosyncProgress` as a strict RFC 8259 JSON object.
pub fn formatProgressJson(p: *const KosyncProgress, out: []u8) Error![]const u8 {
    if (!isValidMd5Hex(p.documentSlice())) return error.InvalidDocumentMd5;
    if (p.progress_len == 0 or p.progress_len > max_progress_len) return error.FieldTooLong;
    if (p.device_len == 0 or p.device_len > max_device_len) return error.FieldTooLong;
    if (p.device_id_len == 0 or p.device_id_len > max_device_id_len) return error.FieldTooLong;

    var pos: usize = 0;
    try writeRaw(out, &pos, "{\"document\":");
    var lower_doc: [md5_hex_len]u8 = undefined;
    for (p.documentSlice(), 0..) |c, i| lower_doc[i] = asciiLower(c);
    try writeEscapedJsonString(out, &pos, &lower_doc);

    try writeRaw(out, &pos, ",\"progress\":");
    try writeEscapedJsonString(out, &pos, p.progressSlice());

    try writeRaw(out, &pos, ",\"percentage\":");
    try writePpmDecimal(out, &pos, p.percentage_ppm);

    try writeRaw(out, &pos, ",\"device\":");
    try writeEscapedJsonString(out, &pos, p.deviceSlice());

    try writeRaw(out, &pos, ",\"device_id\":");
    try writeEscapedJsonString(out, &pos, p.deviceIdSlice());

    if (p.timestamp > 0) {
        try writeRaw(out, &pos, ",\"timestamp\":");
        try writeI64Ascii(out, &pos, p.timestamp);
    }
    try writeRaw(out, &pos, "}");
    return out[0..pos];
}

const Scanner = struct {
    src: []const u8,
    pos: usize = 0,

    fn skipWs(self: *Scanner) void {
        while (self.pos < self.src.len) {
            switch (self.src[self.pos]) {
                ' ', '\t', '\r', '\n' => self.pos += 1,
                else => break,
            }
        }
    }

    fn peek(self: *const Scanner) ?u8 {
        if (self.pos >= self.src.len) return null;
        return self.src[self.pos];
    }

    fn consume(self: *Scanner, expected: u8) Error!void {
        if (self.pos >= self.src.len or self.src[self.pos] != expected) return error.InvalidJson;
        self.pos += 1;
    }

    fn parseHex4(self: *Scanner) Error!u16 {
        if (self.pos + 4 > self.src.len) return error.InvalidJson;
        var acc: u16 = 0;
        for (self.src[self.pos .. self.pos + 4]) |c| {
            const nib: u16 = switch (c) {
                '0'...'9' => c - '0',
                'a'...'f' => c - 'a' + 10,
                'A'...'F' => c - 'A' + 10,
                else => return error.InvalidJson,
            };
            acc = (acc << 4) | nib;
        }
        self.pos += 4;
        return acc;
    }

    /// Parses an RFC 8259 string into `dst`, rejecting unescaped control chars
    /// AND rejecting decoded control chars (`< 0x20` / `0x7F`) for header/log safety.
    fn parseString(self: *Scanner, dst: []u8) Error!usize {
        try self.consume('"');
        var out_len: usize = 0;
        while (self.pos < self.src.len) {
            const c = self.src[self.pos];
            self.pos += 1;
            if (c == '"') return out_len;
            if (c < 0x20) return error.InvalidJson;
            if (c == '\\') {
                if (self.pos >= self.src.len) return error.InvalidJson;
                const esc = self.src[self.pos];
                self.pos += 1;
                const decoded: u8 = switch (esc) {
                    '"' => '"',
                    '\\' => '\\',
                    '/' => '/',
                    'b', 'f', 'n', 'r', 't' => return error.ControlCharForbidden,
                    'u' => blk: {
                        const cp = try self.parseHex4();
                        if (cp < 0x20 or cp == 0x7F) return error.ControlCharForbidden;
                        if (cp > 0x7F) return error.InvalidJson;
                        break :blk @intCast(cp);
                    },
                    else => return error.InvalidJson,
                };
                if (out_len >= dst.len) return error.FieldTooLong;
                dst[out_len] = decoded;
                out_len += 1;
            } else {
                if (c == 0x7F) return error.ControlCharForbidden;
                if (out_len >= dst.len) return error.FieldTooLong;
                dst[out_len] = c;
                out_len += 1;
            }
        }
        return error.InvalidJson;
    }

    /// Parses a strict RFC 8259 JSON number into fixed-point ppm (`0..1_000_000`)
    /// without using floating-point instructions.
    fn parsePercentagePpm(self: *Scanner, clamp: bool) Error!struct { ppm: u32, clamped: bool } {
        const start = self.pos;
        var neg = false;
        if (self.peek() == '-') {
            neg = true;
            self.pos += 1;
        }

        // Integer part (RFC 8259 forbids leading zeros like `01`).
        const int_start = self.pos;
        if (self.pos >= self.src.len) return error.InvalidJson;
        var int_val: u64 = 0;
        if (self.src[self.pos] == '0') {
            self.pos += 1;
            if (self.peek()) |next| {
                if (next >= '0' and next <= '9') return error.InvalidJson;
            }
        } else if (self.src[self.pos] >= '1' and self.src[self.pos] <= '9') {
            while (self.pos < self.src.len and self.src[self.pos] >= '0' and self.src[self.pos] <= '9') {
                const d = self.src[self.pos] - '0';
                if (int_val < 1_000_000) int_val = int_val * 10 + d;
                self.pos += 1;
            }
        } else {
            return error.InvalidJson;
        }
        if (self.pos == int_start) return error.InvalidJson;

        // Optional fraction part.
        var frac_ppm: u64 = 0;
        var frac_digits: u32 = 0;
        if (self.peek() == '.') {
            self.pos += 1;
            const frac_start = self.pos;
            while (self.pos < self.src.len and self.src[self.pos] >= '0' and self.src[self.pos] <= '9') {
                const d = self.src[self.pos] - '0';
                if (frac_digits < 6) {
                    frac_ppm = frac_ppm * 10 + d;
                    frac_digits += 1;
                } else if (frac_digits == 6) {
                    if (d >= 5) frac_ppm += 1;
                    frac_digits += 1;
                }
                self.pos += 1;
            }
            if (self.pos == frac_start) return error.InvalidJson;
        }
        while (frac_digits < 6) : (frac_digits += 1) {
            frac_ppm *= 10;
        }

        var scaled: u64 = int_val *| 1_000_000 +| frac_ppm;

        // Optional exponent part (e.g. `5e-2`).
        if (self.peek() == 'e' or self.peek() == 'E') {
            self.pos += 1;
            var exp_neg = false;
            if (self.peek() == '+') {
                self.pos += 1;
            } else if (self.peek() == '-') {
                exp_neg = true;
                self.pos += 1;
            }
            const exp_start = self.pos;
            var exp_val: u32 = 0;
            while (self.pos < self.src.len and self.src[self.pos] >= '0' and self.src[self.pos] <= '9') {
                if (exp_val < 100) exp_val = exp_val * 10 + (self.src[self.pos] - '0');
                self.pos += 1;
            }
            if (self.pos == exp_start) return error.InvalidJson;
            if (exp_neg) {
                var e: u32 = 0;
                while (e < exp_val and scaled > 0) : (e += 1) scaled /= 10;
            } else {
                var e: u32 = 0;
                while (e < exp_val and scaled <= max_percentage_ppm) : (e += 1) scaled = scaled *| 10;
            }
        }

        _ = start;
        if (neg and scaled > 0) {
            if (!clamp) return error.PercentageOutOfRange;
            return .{ .ppm = 0, .clamped = true };
        }
        if (scaled > max_percentage_ppm) {
            if (!clamp) return error.PercentageOutOfRange;
            return .{ .ppm = max_percentage_ppm, .clamped = true };
        }
        return .{ .ppm = @intCast(scaled), .clamped = false };
    }

    fn parseInt64(self: *Scanner) Error!i64 {
        var neg = false;
        if (self.peek() == '-') {
            neg = true;
            self.pos += 1;
        }
        if (self.pos >= self.src.len) return error.InvalidJson;
        var acc: u64 = 0;
        if (self.src[self.pos] == '0') {
            self.pos += 1;
            if (self.peek()) |next| {
                if (next >= '0' and next <= '9') return error.InvalidJson;
            }
        } else if (self.src[self.pos] >= '1' and self.src[self.pos] <= '9') {
            while (self.pos < self.src.len and self.src[self.pos] >= '0' and self.src[self.pos] <= '9') {
                const d: u64 = self.src[self.pos] - '0';
                acc = std.math.mul(u64, acc, 10) catch return error.InvalidJson;
                acc = std.math.add(u64, acc, d) catch return error.InvalidJson;
                self.pos += 1;
            }
        } else {
            return error.InvalidJson;
        }
        if (neg) {
            if (acc > @as(u64, std.math.maxInt(i64)) + 1) return error.InvalidJson;
            if (acc == @as(u64, std.math.maxInt(i64)) + 1) return std.math.minInt(i64);
            return -@as(i64, @intCast(acc));
        }
        if (acc > @as(u64, std.math.maxInt(i64))) return error.InvalidJson;
        return @intCast(acc);
    }

    fn skipValue(self: *Scanner, depth: usize) Error!void {
        if (depth > max_skip_depth) return error.NestingTooDeep;
        self.skipWs();
        const c = self.peek() orelse return error.InvalidJson;
        switch (c) {
            '"' => {
                var scratch: [256]u8 = undefined;
                _ = try self.parseString(&scratch);
            },
            '{' => {
                self.pos += 1;
                self.skipWs();
                if (self.peek() == '}') {
                    self.pos += 1;
                    return;
                }
                while (true) {
                    self.skipWs();
                    var kbuf: [64]u8 = undefined;
                    _ = try self.parseString(&kbuf);
                    self.skipWs();
                    try self.consume(':');
                    try self.skipValue(depth + 1);
                    self.skipWs();
                    if (self.peek() == ',') {
                        self.pos += 1;
                    } else if (self.peek() == '}') {
                        self.pos += 1;
                        return;
                    } else {
                        return error.InvalidJson;
                    }
                }
            },
            '[' => {
                self.pos += 1;
                self.skipWs();
                if (self.peek() == ']') {
                    self.pos += 1;
                    return;
                }
                while (true) {
                    try self.skipValue(depth + 1);
                    self.skipWs();
                    if (self.peek() == ',') {
                        self.pos += 1;
                    } else if (self.peek() == ']') {
                        self.pos += 1;
                        return;
                    } else {
                        return error.InvalidJson;
                    }
                }
            },
            't' => {
                if (!std.mem.startsWith(u8, self.src[self.pos..], "true")) return error.InvalidJson;
                self.pos += 4;
            },
            'f' => {
                if (!std.mem.startsWith(u8, self.src[self.pos..], "false")) return error.InvalidJson;
                self.pos += 5;
            },
            'n' => {
                if (!std.mem.startsWith(u8, self.src[self.pos..], "null")) return error.InvalidJson;
                self.pos += 4;
            },
            '-', '0'...'9' => {
                _ = try self.parsePercentagePpm(true);
            },
            else => return error.InvalidJson,
        }
    }
};

/// Parses a strict RFC 8259 KOReader progress JSON payload into `KosyncProgress`.
pub fn parseProgressJson(json_bytes: []const u8, opts: ParseOptions) Error!KosyncProgress {
    var sc = Scanner{ .src = json_bytes };
    sc.skipWs();
    try sc.consume('{');
    sc.skipWs();
    if (sc.peek() == '}') return error.MissingField;

    var out = KosyncProgress{};
    var seen_doc = false;
    var seen_prog = false;
    var seen_pct = false;
    var seen_dev = false;
    var seen_dev_id = false;
    var seen_ts = false;

    while (true) {
        sc.skipWs();
        var key_buf: [32]u8 = undefined;
        const key_len = try sc.parseString(&key_buf);
        const key = key_buf[0..key_len];

        sc.skipWs();
        try sc.consume(':');
        sc.skipWs();

        if (std.mem.eql(u8, key, "document")) {
            if (seen_doc) return error.DuplicateKey;
            var doc_buf: [64]u8 = undefined;
            const n = try sc.parseString(&doc_buf);
            if (!isValidMd5Hex(doc_buf[0..n])) return error.InvalidDocumentMd5;
            for (doc_buf[0..md5_hex_len], 0..) |c, i| out.document[i] = asciiLower(c);
            seen_doc = true;
        } else if (std.mem.eql(u8, key, "progress")) {
            if (seen_prog) return error.DuplicateKey;
            const n = try sc.parseString(&out.progress);
            if (n == 0) return error.FieldTooLong;
            out.progress_len = @intCast(n);
            seen_prog = true;
        } else if (std.mem.eql(u8, key, "percentage")) {
            if (seen_pct) return error.DuplicateKey;
            const res = try sc.parsePercentagePpm(opts.clamp_percentage);
            out.percentage_ppm = res.ppm;
            out.percentage_was_clamped = res.clamped;
            seen_pct = true;
        } else if (std.mem.eql(u8, key, "device")) {
            if (seen_dev) return error.DuplicateKey;
            const n = try sc.parseString(&out.device);
            if (n == 0) return error.FieldTooLong;
            out.device_len = @intCast(n);
            seen_dev = true;
        } else if (std.mem.eql(u8, key, "device_id")) {
            if (seen_dev_id) return error.DuplicateKey;
            const n = try sc.parseString(&out.device_id);
            if (n == 0) return error.FieldTooLong;
            out.device_id_len = @intCast(n);
            seen_dev_id = true;
        } else if (std.mem.eql(u8, key, "timestamp")) {
            if (seen_ts) return error.DuplicateKey;
            out.timestamp = try sc.parseInt64();
            seen_ts = true;
        } else {
            try sc.skipValue(0);
        }

        sc.skipWs();
        if (sc.peek() == ',') {
            sc.pos += 1;
            continue;
        }
        if (sc.peek() == '}') {
            sc.pos += 1;
            break;
        }
        return error.InvalidJson;
    }

    sc.skipWs();
    if (sc.pos != sc.src.len) return error.InvalidJson;
    if (!seen_doc or !seen_prog or !seen_pct or !seen_dev or !seen_dev_id) {
        return error.MissingField;
    }
    return out;
}

test "kosync_codec round-trips RFC 8259 JSON, normalizes MD5, and clamps percentage" {
    const md5 = "D41D8CD98F00B204E9800998ECF8427E";
    const orig = try KosyncProgress.init(
        md5,
        "/body/DocFragment[4]/p[12].0",
        423_500,
        "RA8-Ereader \"Pro\"",
        "ra8p1-001",
        1_798_070_400,
    );

    var json_buf: [512]u8 = undefined;
    const encoded = try formatProgressJson(&orig, &json_buf);
    const decoded = try parseProgressJson(encoded, .{});

    try std.testing.expectEqualStrings("d41d8cd98f00b204e9800998ecf8427e", decoded.documentSlice());
    try std.testing.expectEqualStrings("/body/DocFragment[4]/p[12].0", decoded.progressSlice());
    try std.testing.expectEqual(@as(u32, 423_500), decoded.percentage_ppm);
    try std.testing.expectEqual(@as(u16, 424), decoded.percentagePermille());
    try std.testing.expectEqualStrings("RA8-Ereader \"Pro\"", decoded.deviceSlice());
    try std.testing.expectEqual(@as(i64, 1_798_070_400), decoded.timestamp);

    var path_buf: [64]u8 = undefined;
    try std.testing.expectEqualStrings(
        "/syncs/progress/d41d8cd98f00b204e9800998ecf8427e",
        try formatDocumentPath(md5, &path_buf),
    );

    // Out-of-bounds percentage clamps cleanly when clamp_percentage=true, errors when false.
    const over_json =
        \\{"document":"d41d8cd98f00b204e9800998ecf8427e","progress":"p1","percentage":1.42,"device":"ra8","device_id":"id1"}
    ;
    const clamped = try parseProgressJson(over_json, .{ .clamp_percentage = true });
    try std.testing.expectEqual(max_percentage_ppm, clamped.percentage_ppm);
    try std.testing.expect(clamped.percentage_was_clamped);
    try std.testing.expectError(error.PercentageOutOfRange, parseProgressJson(over_json, .{ .clamp_percentage = false }));
}

test "kosync_codec rejects invalid MD5, CRLF injection, duplicate keys, and bad JSON" {
    // Bad MD5 length / path traversal.
    var path_buf: [64]u8 = undefined;
    try std.testing.expectError(error.InvalidDocumentMd5, formatDocumentPath("../etc/passwd", &path_buf));
    try std.testing.expectError(
        error.InvalidDocumentMd5,
        parseProgressJson(
            \\{"document":"not-a-valid-md5","progress":"1","percentage":0.5,"device":"a","device_id":"b"}
        , .{}),
    );

    // Escaped CRLF injection inside device field rejected.
    try std.testing.expectError(
        error.ControlCharForbidden,
        parseProgressJson(
            \\{"document":"d41d8cd98f00b204e9800998ecf8427e","progress":"1","percentage":0.5,"device":"ra8\r\nX-Hdr:1","device_id":"b"}
        , .{}),
    );

    // Duplicate key rejected.
    try std.testing.expectError(
        error.DuplicateKey,
        parseProgressJson(
            \\{"document":"d41d8cd98f00b204e9800998ecf8427e","progress":"1","progress":"2","percentage":0.5,"device":"a","device_id":"b"}
        , .{}),
    );

    // Trailing garbage and leading-zero number rejected per RFC 8259.
    try std.testing.expectError(
        error.InvalidJson,
        parseProgressJson(
            \\{"document":"d41d8cd98f00b204e9800998ecf8427e","progress":"1","percentage":01,"device":"a","device_id":"b"}
        , .{}),
    );
    try std.testing.expectError(
        error.InvalidJson,
        parseProgressJson(
            \\{"document":"d41d8cd98f00b204e9800998ecf8427e","progress":"1","percentage":0.5,"device":"a","device_id":"b"} trailing
        , .{}),
    );
}

test "kosync_codec rounds strictly on the 7th fractional digit and enforces nesting depth" {
    const j_round = "{\"document\":\"0123456789abcdef0123456789abcdef\",\"progress\":\"/p[1]\",\"percentage\":0.12345649,\"device\":\"R\",\"device_id\":\"d1\"}";
    const p_round = try parseProgressJson(j_round, .{});
    try std.testing.expectEqual(@as(u32, 123_456), p_round.percentage_ppm);
    const j_half = "{\"document\":\"0123456789abcdef0123456789abcdef\",\"progress\":\"/p[1]\",\"percentage\":0.12345650,\"device\":\"R\",\"device_id\":\"d1\"}";
    const p_half = try parseProgressJson(j_half, .{});
    try std.testing.expectEqual(@as(u32, 123_457), p_half.percentage_ppm);
    const j_deep = "{\"document\":\"0123456789abcdef0123456789abcdef\",\"progress\":\"/p[1]\",\"percentage\":0.5,\"device\":\"R\",\"device_id\":\"d1\",\"extra\":[[[[[[[[[[1]]]]]]]]]]}";
    try std.testing.expectError(error.NestingTooDeep, parseProgressJson(j_deep, .{}));
}
