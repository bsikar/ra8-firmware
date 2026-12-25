//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap black-box flight recorder event ring:
//! - Records power, thermal, audio fault, EPD refresh, sensor, Wi-Fi, and
//!   system events with strictly monotonic timestamps.
//! - Dedup storm protection coalesces identical bursts within a configurable
//!   window and rate-limits non-critical event storms while never dropping
//!   `.critical` faults.
//! - Binary `'FLR1'` IEEE CRC-32 snapshot codec for NVM crash/support capture.

const std = @import("std");

pub const snapshot_magic: [4]u8 = .{ 'F', 'L', 'R', '1' };
pub const snapshot_version: u16 = 1;
pub const snapshot_header_bytes: usize = 28;
pub const snapshot_entry_bytes: usize = 56;
pub const snapshot_trailer_bytes: usize = 4;
pub const max_tag_bytes: usize = 24;
pub const domain_count: usize = 7;

pub const CodecError = error{
    BufferTooSmall,
    InvalidMagic,
    UnsupportedVersion,
    BadChecksum,
    CorruptPayload,
    CapacityExceeded,
};

pub const EventDomain = enum(u8) {
    power = 0,
    thermal = 1,
    audio_fault = 2,
    epd_refresh = 3,
    sensor = 4,
    wifi = 5,
    system = 6,

    pub fn index(self: EventDomain) usize {
        return @backingInt(self);
    }

    pub fn name(self: EventDomain) []const u8 {
        return switch (self) {
            .power => "power",
            .thermal => "thermal",
            .audio_fault => "audio_fault",
            .epd_refresh => "epd_refresh",
            .sensor => "sensor",
            .wifi => "wifi",
            .system => "system",
        };
    }

    pub fn fromByte(raw: u8) CodecError!EventDomain {
        if (raw >= domain_count) return error.CorruptPayload;
        return @fromBackingInt(@intCast(raw));
    }
};

pub const Severity = enum(u8) {
    info = 0,
    warn = 1,
    fault = 2,
    critical = 3,

    pub fn name(self: Severity) []const u8 {
        return switch (self) {
            .info => "info",
            .warn => "warn",
            .fault => "fault",
            .critical => "critical",
        };
    }

    pub fn fromByte(raw: u8) CodecError!Severity {
        if (raw > 3) return error.CorruptPayload;
        return @fromBackingInt(@intCast(raw));
    }
};

pub const RecordOutcome = enum(u8) {
    recorded = 0,
    coalesced = 1,
    storm_dropped = 2,
};

pub const FlightEvent = struct {
    seq: u32 = 0,
    timestamp_ms: u64 = 0,
    last_seen_ms: u64 = 0,
    domain: EventDomain = .system,
    severity: Severity = .info,
    code: u16 = 0,
    value_i32: i32 = 0,
    repeat_count: u16 = 1,
    tag_buf: [max_tag_bytes]u8 = @splat(0),
    tag_len: u8 = 0,

    pub fn setTag(self: *FlightEvent, text: []const u8) void {
        self.tag_buf = @splat(0);
        const n: usize = @min(text.len, max_tag_bytes);
        @memcpy(self.tag_buf[0..n], text[0..n]);
        self.tag_len = @intCast(n);
    }

    pub fn tag(self: *const FlightEvent) []const u8 {
        return self.tag_buf[0..self.tag_len];
    }

    pub fn matchesDedupKey(
        self: *const FlightEvent,
        domain: EventDomain,
        severity: Severity,
        code: u16,
        value_i32: i32,
        tag_slice: []const u8,
    ) bool {
        const clamped = tag_slice[0..@min(tag_slice.len, max_tag_bytes)];
        return self.domain == domain and
            self.severity == severity and
            self.code == code and
            self.value_i32 == value_i32 and
            std.mem.eql(u8, self.tag(), clamped);
    }
};

pub const RecorderConfig = struct {
    /// Identical back-to-back events within this window are coalesced.
    dedup_window_ms: u32 = 2_000,
    /// Sliding window length for per-domain storm rate limiting.
    rate_window_ms: u32 = 1_000,
    /// Maximum non-critical distinct records per domain per `rate_window_ms`.
    max_events_per_window: u16 = 16,
};

const DomainRateState = struct {
    window_start_ms: u64 = 0,
    window_count: u16 = 0,
    initialized: bool = false,
};

pub fn FlightRecorder(comptime capacity: usize) type {
    comptime {
        if (capacity == 0 or capacity > 1024) {
            @compileError("FlightRecorder capacity must be in 1..1024");
        }
    }

    return struct {
        const Self = @This();

        pub const cap: usize = capacity;
        pub const max_snapshot_bytes: usize =
            snapshot_header_bytes + capacity * snapshot_entry_bytes + snapshot_trailer_bytes;

        cfg: RecorderConfig = .{},
        entries: [capacity]FlightEvent = @splat(FlightEvent{}),
        head: usize = 0,
        count: usize = 0,
        next_seq: u32 = 1,
        last_timestamp_ms: u64 = 0,
        deduped_total: u32 = 0,
        storm_dropped_total: u32 = 0,
        rate_state: [domain_count]DomainRateState = @splat(DomainRateState{}),

        pub fn init(cfg: RecorderConfig) Self {
            return .{ .cfg = cfg };
        }

        pub fn clear(self: *Self) void {
            self.head = 0;
            self.count = 0;
            self.next_seq = 1;
            self.last_timestamp_ms = 0;
            self.deduped_total = 0;
            self.storm_dropped_total = 0;
            self.rate_state = @splat(DomainRateState{});
        }

        pub fn len(self: *const Self) usize {
            return self.count;
        }

        pub fn latest(self: *const Self) ?*const FlightEvent {
            if (self.count == 0) return null;
            const idx = (self.head + capacity - 1) % capacity;
            return &self.entries[idx];
        }

        fn latestMut(self: *Self) ?*FlightEvent {
            if (self.count == 0) return null;
            const idx = (self.head + capacity - 1) % capacity;
            return &self.entries[idx];
        }

        /// Returns the `i`-th event in chronological oldest-to-newest order.
        pub fn getOldestFirst(self: *const Self, idx: usize) ?*const FlightEvent {
            if (idx >= self.count) return null;
            const oldest = (self.head + capacity - self.count) % capacity;
            return &self.entries[(oldest + idx) % capacity];
        }

        /// Copies up to `out.len` most recent events in oldest-to-newest order.
        pub fn copyTail(self: *const Self, out: []FlightEvent) usize {
            const n = @min(self.count, out.len);
            const start = self.count - n;
            for (0..n) |i| {
                out[i] = self.getOldestFirst(start + i).?.*;
            }
            return n;
        }

        pub fn countByDomain(self: *const Self, domain: EventDomain) usize {
            var n: usize = 0;
            for (0..self.count) |i| {
                if (self.getOldestFirst(i).?.domain == domain) n += 1;
            }
            return n;
        }

        pub fn countFaults(self: *const Self) usize {
            var n: usize = 0;
            for (0..self.count) |i| {
                const sev = self.getOldestFirst(i).?.severity;
                if (sev == .fault or sev == .critical) n += 1;
            }
            return n;
        }

        /// Records an event with monotonic timestamp clamping, back-to-back
        /// dedup coalescing, and per-domain storm protection.
        pub fn record(
            self: *Self,
            raw_ts_ms: u64,
            domain: EventDomain,
            severity: Severity,
            code: u16,
            value_i32: i32,
            tag_text: []const u8,
        ) RecordOutcome {
            // Enforce strict monotonicity even if an upstream clock glitches backwards.
            const ts_ms = @max(raw_ts_ms, self.last_timestamp_ms);
            self.last_timestamp_ms = ts_ms;

            // 1. Back-to-back dedup coalescing within dedup_window_ms.
            if (self.cfg.dedup_window_ms > 0) {
                if (self.latestMut()) |tail| {
                    if (ts_ms -| tail.last_seen_ms <= self.cfg.dedup_window_ms and
                        tail.matchesDedupKey(domain, severity, code, value_i32, tag_text))
                    {
                        tail.repeat_count +|= 1;
                        tail.last_seen_ms = ts_ms;
                        self.deduped_total +|= 1;
                        return .coalesced;
                    }
                }
            }

            // 2. Per-domain storm rate limiter (never drops `.critical` events).
            if (severity != .critical and self.cfg.rate_window_ms > 0 and self.cfg.max_events_per_window > 0) {
                var rs = &self.rate_state[domain.index()];
                if (!rs.initialized or (ts_ms -| rs.window_start_ms) >= self.cfg.rate_window_ms) {
                    rs.initialized = true;
                    rs.window_start_ms = ts_ms;
                    rs.window_count = 0;
                }
                if (rs.window_count >= self.cfg.max_events_per_window) {
                    self.storm_dropped_total +|= 1;
                    return .storm_dropped;
                }
                rs.window_count += 1;
            }

            // 3. Append to ring buffer, overwriting oldest on wrap.
            var ev = FlightEvent{
                .seq = self.next_seq,
                .timestamp_ms = ts_ms,
                .last_seen_ms = ts_ms,
                .domain = domain,
                .severity = severity,
                .code = code,
                .value_i32 = value_i32,
                .repeat_count = 1,
            };
            ev.setTag(tag_text);
            self.next_seq +%= 1;
            if (self.next_seq == 0) self.next_seq = 1;

            self.entries[self.head] = ev;
            self.head = (self.head + 1) % capacity;
            if (self.count < capacity) self.count += 1;
            return .recorded;
        }

        pub fn encodedSize(self: *const Self) usize {
            return snapshot_header_bytes + self.count * snapshot_entry_bytes + snapshot_trailer_bytes;
        }

        /// Serializes the ring buffer into a compact little-endian `'FLR1'`
        /// snapshot terminated by an IEEE 802.3 CRC-32 checksum.
        pub fn encodeSnapshot(self: *const Self, out: []u8) CodecError!usize {
            const total = self.encodedSize();
            if (out.len < total) return error.BufferTooSmall;

            @memcpy(out[0..4], &snapshot_magic);
            std.mem.writeInt(u16, out[4..6], snapshot_version, .little);
            std.mem.writeInt(u16, out[6..8], @intCast(self.count), .little);
            std.mem.writeInt(u32, out[8..12], self.next_seq, .little);
            std.mem.writeInt(u32, out[12..16], self.deduped_total, .little);
            std.mem.writeInt(u32, out[16..20], self.storm_dropped_total, .little);
            std.mem.writeInt(u64, out[20..28], self.last_timestamp_ms, .little);

            var pos: usize = snapshot_header_bytes;
            for (0..self.count) |i| {
                const ev = self.getOldestFirst(i).?;
                std.mem.writeInt(u32, out[pos..][0..4], ev.seq, .little);
                std.mem.writeInt(u64, out[pos + 4 ..][0..8], ev.timestamp_ms, .little);
                std.mem.writeInt(u64, out[pos + 12 ..][0..8], ev.last_seen_ms, .little);
                out[pos + 20] = @backingInt(ev.domain);
                out[pos + 21] = @backingInt(ev.severity);
                std.mem.writeInt(u16, out[pos + 22 ..][0..2], ev.code, .little);
                std.mem.writeInt(i32, out[pos + 24 ..][0..4], ev.value_i32, .little);
                std.mem.writeInt(u16, out[pos + 28 ..][0..2], ev.repeat_count, .little);
                out[pos + 30] = ev.tag_len;
                out[pos + 31] = 0;
                @memcpy(out[pos + 32 ..][0..24], &ev.tag_buf);
                pos += snapshot_entry_bytes;
            }

            const crc = std.hash.Crc32.hash(out[0..pos]);
            std.mem.writeInt(u32, out[pos..][0..4], crc, .little);
            return total;
        }

        /// Decodes and CRC-validates a `'FLR1'` snapshot back into a recorder.
        pub fn decodeSnapshot(in: []const u8, cfg: RecorderConfig) CodecError!Self {
            if (in.len < snapshot_header_bytes + snapshot_trailer_bytes) return error.BufferTooSmall;
            if (!std.mem.eql(u8, in[0..4], &snapshot_magic)) return error.InvalidMagic;
            const ver = std.mem.readInt(u16, in[4..6], .little);
            if (ver != snapshot_version) return error.UnsupportedVersion;

            const n: usize = std.mem.readInt(u16, in[6..8], .little);
            if (n > capacity) return error.CapacityExceeded;
            const expected_len = snapshot_header_bytes + n * snapshot_entry_bytes + snapshot_trailer_bytes;
            if (in.len < expected_len) return error.BufferTooSmall;

            const payload_end = expected_len - snapshot_trailer_bytes;
            const expected_crc = std.mem.readInt(u32, in[payload_end..][0..4], .little);
            const actual_crc = std.hash.Crc32.hash(in[0..payload_end]);
            if (expected_crc != actual_crc) return error.BadChecksum;

            var rec = Self.init(cfg);
            const raw_next_seq = std.mem.readInt(u32, in[8..12], .little);
            rec.next_seq = if (raw_next_seq == 0) 1 else raw_next_seq;
            rec.deduped_total = std.mem.readInt(u32, in[12..16], .little);
            rec.storm_dropped_total = std.mem.readInt(u32, in[16..20], .little);
            rec.last_timestamp_ms = std.mem.readInt(u64, in[20..28], .little);

            var pos: usize = snapshot_header_bytes;
            for (0..n) |i| {
                const domain = try EventDomain.fromByte(in[pos + 20]);
                const severity = try Severity.fromByte(in[pos + 21]);
                const tag_len = in[pos + 30];
                if (tag_len > max_tag_bytes) return error.CorruptPayload;
                const ev_ts = std.mem.readInt(u64, in[pos + 4 ..][0..8], .little);
                const ev_last = std.mem.readInt(u64, in[pos + 12 ..][0..8], .little);
                const ev_rep = std.mem.readInt(u16, in[pos + 28 ..][0..2], .little);
                if (ev_last < ev_ts or ev_rep == 0) return error.CorruptPayload;

                var ev = FlightEvent{
                    .seq = std.mem.readInt(u32, in[pos..][0..4], .little),
                    .timestamp_ms = ev_ts,
                    .last_seen_ms = ev_last,
                    .domain = domain,
                    .severity = severity,
                    .code = std.mem.readInt(u16, in[pos + 22 ..][0..2], .little),
                    .value_i32 = std.mem.readInt(i32, in[pos + 24 ..][0..4], .little),
                    .repeat_count = ev_rep,
                    .tag_len = tag_len,
                };
                @memcpy(&ev.tag_buf, in[pos + 32 ..][0..24]);
                rec.entries[i] = ev;
                pos += snapshot_entry_bytes;
            }
            rec.count = n;
            rec.head = n % capacity;
            return rec;
        }
    };
}

pub const DefaultFlightRecorder = FlightRecorder(64);

test "FlightRecorder maintains monotonic timestamps, ring wrap, dedup coalescing, and storm protection" {
    var rec = FlightRecorder(4).init(.{
        .dedup_window_ms = 500,
        .rate_window_ms = 1_000,
        .max_events_per_window = 3,
    });

    try std.testing.expectEqual(RecordOutcome.recorded, rec.record(1_000, .power, .info, 1, 3_300, "rail_up"));
    // Backwards timestamp (900 < 1000) is clamped monotonically to 1000.
    try std.testing.expectEqual(RecordOutcome.recorded, rec.record(900, .thermal, .warn, 2, 61_000, "warm"));
    try std.testing.expectEqual(@as(u64, 1_000), rec.latest().?.timestamp_ms);

    // Identical event within dedup window coalesces instead of burning a slot.
    try std.testing.expectEqual(RecordOutcome.coalesced, rec.record(1_200, .thermal, .warn, 2, 61_000, "warm"));
    try std.testing.expectEqual(RecordOutcome.coalesced, rec.record(1_400, .thermal, .warn, 2, 61_000, "warm"));
    try std.testing.expectEqual(@as(usize, 2), rec.len());
    try std.testing.expectEqual(@as(u16, 3), rec.latest().?.repeat_count);
    try std.testing.expectEqual(@as(u64, 1_400), rec.latest().?.last_seen_ms);
    try std.testing.expectEqual(@as(u32, 2), rec.deduped_total);

    // Sensor storm of distinct codes exceeds max_events_per_window (3) -> 4th dropped.
    try std.testing.expectEqual(RecordOutcome.recorded, rec.record(2_000, .sensor, .info, 10, 1, "s1"));
    try std.testing.expectEqual(RecordOutcome.recorded, rec.record(2_010, .sensor, .info, 11, 2, "s2"));
    try std.testing.expectEqual(RecordOutcome.recorded, rec.record(2_020, .sensor, .info, 12, 3, "s3"));
    try std.testing.expectEqual(RecordOutcome.storm_dropped, rec.record(2_030, .sensor, .info, 13, 4, "s4"));
    try std.testing.expectEqual(@as(u32, 1), rec.storm_dropped_total);

    // Critical fault in same stormy domain is NEVER dropped!
    try std.testing.expectEqual(RecordOutcome.recorded, rec.record(2_040, .sensor, .critical, 99, -1, "drop_fault"));
    try std.testing.expectEqual(@as(usize, 4), rec.len());
    try std.testing.expectEqual(@as(u16, 99), rec.latest().?.code);
    try std.testing.expectEqual(@as(usize, 1), rec.countFaults());
}

test "FlightRecorder FLR1 CRC-32 snapshot codec round-trips wrapped ring and rejects corruption" {
    var rec = FlightRecorder(4).init(.{ .dedup_window_ms = 0, .max_events_per_window = 16 });
    _ = rec.record(10, .power, .info, 1, 3_300, "boot");
    _ = rec.record(20, .epd_refresh, .info, 2, 16, "gc16");
    _ = rec.record(30, .audio_fault, .fault, 3, 500, "dc_offset");
    _ = rec.record(40, .wifi, .warn, 4, -85, "rssi_low");
    _ = rec.record(50, .thermal, .critical, 5, 72_000, "overtemp"); // wraps out "boot"

    var buf: [FlightRecorder(4).max_snapshot_bytes]u8 = undefined;
    const written = try rec.encodeSnapshot(&buf);
    const decoded = try FlightRecorder(4).decodeSnapshot(buf[0..written], .{});

    try std.testing.expectEqual(@as(usize, 4), decoded.len());
    try std.testing.expectEqualStrings("gc16", decoded.getOldestFirst(0).?.tag());
    try std.testing.expectEqualStrings("overtemp", decoded.getOldestFirst(3).?.tag());
    try std.testing.expectEqual(@as(u64, 50), decoded.last_timestamp_ms);

    // Corrupt a byte -> BadChecksum; corrupt magic -> InvalidMagic; smaller capacity -> CapacityExceeded.
    buf[written - 10] ^= 0x80;
    try std.testing.expectError(error.BadChecksum, FlightRecorder(4).decodeSnapshot(buf[0..written], .{}));
    buf[written - 10] ^= 0x80;
    try std.testing.expectError(error.CapacityExceeded, FlightRecorder(2).decodeSnapshot(buf[0..written], .{}));
    buf[0] = 'Z';
    try std.testing.expectError(error.InvalidMagic, FlightRecorder(4).decodeSnapshot(buf[0..written], .{}));
}

test "FlightRecorder decodeSnapshot repairs zero next_seq and rejects inverted timestamps" {
    const Rec = FlightRecorder(8);
    var rec = Rec.init(.{});
    _ = rec.record(100, .power, .info, 1, 0, "ok");
    var buf: [Rec.max_snapshot_bytes]u8 = undefined;
    const n = try rec.encodeSnapshot(&buf);
    var zseq: [Rec.max_snapshot_bytes]u8 = undefined;
    @memcpy(zseq[0..n], buf[0..n]);
    std.mem.writeInt(u32, zseq[8..12], 0, .little);
    std.mem.writeInt(u32, zseq[n - 4 ..][0..4], std.hash.Crc32.hash(zseq[0 .. n - 4]), .little);
    const dec = try Rec.decodeSnapshot(zseq[0..n], .{});
    try std.testing.expectEqual(@as(u32, 1), dec.next_seq);
    var bad_ts: [Rec.max_snapshot_bytes]u8 = undefined;
    @memcpy(bad_ts[0..n], buf[0..n]);
    std.mem.writeInt(u64, bad_ts[snapshot_header_bytes + 12 ..][0..8], 50, .little);
    std.mem.writeInt(u32, bad_ts[n - 4 ..][0..4], std.hash.Crc32.hash(bad_ts[0 .. n - 4]), .little);
    try std.testing.expectError(error.CorruptPayload, Rec.decodeSnapshot(bad_ts[0..n], .{}));
}
