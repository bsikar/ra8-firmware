//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig freestanding RFC 4330 / RFC 5905 SNTPv4 client:
//! 48-byte NTP wire codec, 1900<->1970 epoch & fractional timestamp math
//! (zero floating-point), exact clock offset & round-trip delay computation,
//! Kiss-o'-Death (stratum 0) handling, and anti-spoofing originate checks.

const std = @import("std");
const types = @import("types.zig");

pub const sntp_port: u16 = 123;
pub const packet_len: usize = 48;
pub const ntp_version: u3 = 4;
pub const mode_client: u3 = 3;
pub const mode_server: u3 = 4;
pub const mode_broadcast: u3 = 5;

/// Seconds between NTP epoch (1900-01-01) and Unix epoch (1970-01-01).
pub const ntp_unix_offset_s: i64 = 2_208_988_800;

pub const NtpTimestamp = struct {
    secs: u32 = 0,
    frac: u32 = 0,

    pub fn eql(self: NtpTimestamp, other: NtpTimestamp) bool {
        return self.secs == other.secs and self.frac == other.frac;
    }

    pub fn isZero(self: NtpTimestamp) bool {
        return self.secs == 0 and self.frac == 0;
    }

    /// Convert signed Unix epoch milliseconds to 64-bit NTP timestamp.
    pub fn fromUnixMs(unix_ms: i64) NtpTimestamp {
        const unix_s = @divFloor(unix_ms, 1_000);
        const rem_ms: u64 = @intCast(@mod(unix_ms, 1_000));
        const ntp_s: i64 = unix_s + ntp_unix_offset_s;
        const secs: u32 = @truncate(@as(u64, @bitCast(ntp_s)));
        // frac = floor(rem_ms * 2^32 / 1000)
        const frac: u32 = @intCast((rem_ms << 32) / 1_000);
        return .{ .secs = secs, .frac = frac };
    }

    /// Convert 64-bit NTP timestamp (era 0: 1968..2036) to Unix epoch milliseconds.
    pub fn toUnixMs(self: NtpTimestamp) i64 {
        const unix_s: i64 = @as(i64, self.secs) - ntp_unix_offset_s;
        // Round to nearest millisecond: (frac * 1000 + 2^31) >> 32
        const ms: i64 = @intCast(((@as(u64, self.frac) * 1_000) + (@as(u64, 1) << 31)) >> 32);
        return unix_s * 1_000 + ms;
    }
};

pub const Packet = struct {
    leap: u2 = 0,
    version: u3 = ntp_version,
    mode: u3 = mode_client,
    stratum: u8 = 0,
    poll: i8 = 6,
    precision: i8 = -20,
    root_delay: u32 = 0,
    root_dispersion: u32 = 0,
    ref_id: [4]u8 = @splat(0),
    ref_ts: NtpTimestamp = .{},
    orig_ts: NtpTimestamp = .{},
    rx_ts: NtpTimestamp = .{},
    tx_ts: NtpTimestamp = .{},

    pub fn encode(self: Packet, out: []u8) types.Error!usize {
        if (out.len < packet_len) return error.BufferTooSmall;
        out[0] = (@as(u8, self.leap) << 6) | (@as(u8, self.version) << 3) | @as(u8, self.mode);
        out[1] = self.stratum;
        out[2] = @bitCast(self.poll);
        out[3] = @bitCast(self.precision);
        std.mem.writeInt(u32, out[4..8], self.root_delay, .big);
        std.mem.writeInt(u32, out[8..12], self.root_dispersion, .big);
        @memcpy(out[12..16], &self.ref_id);
        writeTs(out[16..24], self.ref_ts);
        writeTs(out[24..32], self.orig_ts);
        writeTs(out[32..40], self.rx_ts);
        writeTs(out[40..48], self.tx_ts);
        return packet_len;
    }

    pub fn parse(buf: []const u8) types.Error!Packet {
        if (buf.len < packet_len) return error.MalformedPacket;
        return .{
            .leap = @truncate(buf[0] >> 6),
            .version = @truncate((buf[0] >> 3) & 0x07),
            .mode = @truncate(buf[0] & 0x07),
            .stratum = buf[1],
            .poll = @bitCast(buf[2]),
            .precision = @bitCast(buf[3]),
            .root_delay = std.mem.readInt(u32, buf[4..8], .big),
            .root_dispersion = std.mem.readInt(u32, buf[8..12], .big),
            .ref_id = buf[12..16].*,
            .ref_ts = readTs(buf[16..24]),
            .orig_ts = readTs(buf[24..32]),
            .rx_ts = readTs(buf[32..40]),
            .tx_ts = readTs(buf[40..48]),
        };
    }
};

fn writeTs(out: *[8]u8, ts: NtpTimestamp) void {
    std.mem.writeInt(u32, out[0..4], ts.secs, .big);
    std.mem.writeInt(u32, out[4..8], ts.frac, .big);
}

fn readTs(buf: *const [8]u8) NtpTimestamp {
    return .{
        .secs = std.mem.readInt(u32, buf[0..4], .big),
        .frac = std.mem.readInt(u32, buf[4..8], .big),
    };
}

pub const SyncSample = struct {
    offset_ms: i64,
    delay_ms: i64,
    stratum: u8,
    server_unix_ms: i64,
};

/// Compute RFC 4330 Section 5 clock offset `theta = ((T2 - T1) + (T3 - T4)) / 2`
/// and round-trip delay `delta = (T4 - T1) - (T3 - T2)` in signed milliseconds.
fn clampI64(v: i128) i64 {
    const lo: i128 = std.math.minInt(i64);
    const hi: i128 = std.math.maxInt(i64);
    return @intCast(std.math.clamp(v, lo, hi));
}

pub fn computeOffsetAndDelay(t1_ms: i64, t2_ms: i64, t3_ms: i64, t4_ms: i64) struct { offset_ms: i64, delay_ms: i64 } {
    const d1: i128 = @as(i128, t2_ms) - @as(i128, t1_ms);
    const d2: i128 = @as(i128, t3_ms) - @as(i128, t4_ms);
    const offset: i64 = clampI64(@divTrunc(d1 + d2, 2));
    const delay: i64 = clampI64((@as(i128, t4_ms) - @as(i128, t1_ms)) - (@as(i128, t3_ms) - @as(i128, t2_ms)));
    return .{ .offset_ms = offset, .delay_ms = delay };
}

/// Stateful freestanding SNTPv4 client.
pub const SntpClient = struct {
    pending_tx_ts: ?NtpTimestamp = null,
    pending_t1_ms: i64 = 0,
    synced: bool = false,
    clock_offset_ms: i64 = 0,
    last_delay_ms: i64 = 0,
    last_stratum: u8 = 0,
    last_kod: ?[4]u8 = null,

    /// Build a 48-byte SNTPv4 client request and remember `T1` for originate validation.
    pub fn buildRequest(self: *SntpClient, out: []u8, local_unix_ms: i64) types.Error!usize {
        const ts = NtpTimestamp.fromUnixMs(local_unix_ms);
        self.pending_tx_ts = ts;
        self.pending_t1_ms = local_unix_ms;
        const pkt: Packet = .{
            .leap = 0,
            .version = ntp_version,
            .mode = mode_client,
            .tx_ts = ts,
        };
        return pkt.encode(out);
    }

    /// Validate an SNTP server reply and update synchronized clock offset.
    pub fn handleResponse(self: *SntpClient, buf: []const u8, rx_local_unix_ms: i64) types.Error!SyncSample {
        const pkt = try Packet.parse(buf);
        if (pkt.version < 3 or pkt.version > 4) return error.UnsupportedProtocol;
        if (pkt.mode != mode_server and pkt.mode != mode_broadcast) return error.MalformedPacket;

        // RFC 4330 Section 8: Stratum 0 is a Kiss-o'-Death packet (e.g. DENY/RSTR/RATE).
        if (pkt.stratum == 0) {
            self.last_kod = pkt.ref_id;
            return error.ConnectionRefused;
        }
        if (pkt.leap == 3 or pkt.tx_ts.isZero()) return error.InvalidState;

        if (pkt.mode == mode_server) {
            const expected_orig = self.pending_tx_ts orelse return error.InvalidState;
            if (!pkt.orig_ts.eql(expected_orig)) return error.MalformedPacket;
            self.pending_tx_ts = null;
        }

        const t2_ms = pkt.rx_ts.toUnixMs();
        const t3_ms = pkt.tx_ts.toUnixMs();
        var offset_ms: i64 = 0;
        var delay_ms: i64 = 0;
        if (pkt.mode == mode_broadcast) {
            offset_ms = clampI64(@as(i128, t3_ms) - @as(i128, rx_local_unix_ms));
            delay_ms = 0;
        } else {
            const math = computeOffsetAndDelay(self.pending_t1_ms, t2_ms, t3_ms, rx_local_unix_ms);
            offset_ms = math.offset_ms;
            delay_ms = math.delay_ms;
        }

        self.synced = true;
        self.clock_offset_ms = offset_ms;
        self.last_delay_ms = delay_ms;
        self.last_stratum = pkt.stratum;
        return .{
            .offset_ms = offset_ms,
            .delay_ms = delay_ms,
            .stratum = pkt.stratum,
            .server_unix_ms = t3_ms,
        };
    }

    /// Return wall-clock Unix milliseconds corrected by the latest SNTP offset.
    pub fn correctedUnixMs(self: *const SntpClient, local_unix_ms: i64) i64 {
        return local_unix_ms +| self.clock_offset_ms;
    }
};

const testing = std.testing;

test "NtpTimestamp Unix ms round-trip and RFC 4330 offset/delay math" {
    const sample_ms: i64 = 1_776_000_123_456; // 2026 epoch ms
    const ts = NtpTimestamp.fromUnixMs(sample_ms);
    const back = ts.toUnixMs();
    try testing.expect(@abs(back - sample_ms) <= 1);

    // Client clock is 500ms behind server; one-way network delay is 20ms, server processing 10ms.
    // T1=1000, T2=1520, T3=1530, T4=1050 -> offset = ((520) + (480))/2 = +500, delay = 50 - 10 = 40.
    const r = computeOffsetAndDelay(1000, 1520, 1530, 1050);
    try testing.expectEqual(@as(i64, 500), r.offset_ms);
    try testing.expectEqual(@as(i64, 40), r.delay_ms);
}

test "SntpClient end-to-end sync, Kiss-o'-Death rejection, and spoofed originate rejection" {
    var client: SntpClient = .{};
    var req_buf: [packet_len]u8 = undefined;
    const t1: i64 = 1_776_000_000_000;
    try testing.expectEqual(packet_len, try client.buildRequest(&req_buf, t1));
    const req_pkt = try Packet.parse(&req_buf);

    // Build valid Stratum 2 server reply (client is 250ms ahead of server -> offset = -250ms).
    const resp_pkt: Packet = .{
        .leap = 0,
        .version = 4,
        .mode = mode_server,
        .stratum = 2,
        .ref_id = .{ 'G', 'P', 'S', 0 },
        .orig_ts = req_pkt.tx_ts,
        .rx_ts = NtpTimestamp.fromUnixMs(t1 - 250 + 15),
        .tx_ts = NtpTimestamp.fromUnixMs(t1 - 250 + 25),
    };
    var resp_buf: [packet_len]u8 = undefined;
    _ = try resp_pkt.encode(&resp_buf);

    const sample = try client.handleResponse(&resp_buf, t1 + 40);
    try testing.expect(client.synced);
    try testing.expect(@abs(sample.offset_ms - (-250)) <= 1);
    try testing.expect(@abs(sample.delay_ms - 30) <= 2);

    // Kiss-o'-Death (stratum 0, RATE) must be rejected and recorded.
    var kod_pkt = resp_pkt;
    kod_pkt.stratum = 0;
    kod_pkt.ref_id = .{ 'R', 'A', 'T', 'E' };
    _ = try kod_pkt.encode(&resp_buf);
    try testing.expectError(error.ConnectionRefused, client.handleResponse(&resp_buf, t1 + 50));
    try testing.expectEqualStrings("RATE", &client.last_kod.?);

    // Spoofed originate timestamp must be rejected.
    _ = try client.buildRequest(&req_buf, t1 + 100);
    var spoof = resp_pkt;
    spoof.orig_ts.secs +%= 99;
    _ = try spoof.encode(&resp_buf);
    try testing.expectError(error.MalformedPacket, client.handleResponse(&resp_buf, t1 + 140));
}
