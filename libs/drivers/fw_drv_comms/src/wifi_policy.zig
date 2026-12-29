//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap Wi-Fi reconnect exponential backoff (with deterministic jitter and
//! flap protection) and HTTP captive-portal detection FSM for RA8 handhelds.

const std = @import("std");
const http_mod = @import("http_client.zig");

pub const MAX_PORTAL_URL_LEN: usize = 160;
pub const MAX_PROBE_TOKEN_LEN: usize = 32;

pub const BackoffConfig = struct {
    base_ms: u32 = 1000,
    max_ms: u32 = 60_000,
    /// `0` means unlimited retries; otherwise `attempt >= max_attempts` halts retries.
    max_attempts: u8 = 10,
    /// Symmetric jitter percentage in `[0, 50]` applied around exponential delay.
    jitter_pct: u8 = 20,
    /// Link must stay connected at least this long before failure backoff resets to 0.
    stable_reset_ms: u32 = 30_000,
    /// Deterministic non-zero PRNG seed for reproducible host tests and EIL runs.
    jitter_seed: u32 = 0x5A17_C0DE,
};

pub const DisconnectReason = enum(u8) {
    user_requested = 0,
    link_lost = 1,
    auth_failed = 2,
    timeout = 3,
};

/// Overflow-safe exponential reconnect backoff with deterministic jitter and
/// flapping-AP protection (only resets attempt counter after `stable_reset_ms`).
pub const ReconnectBackoff = struct {
    cfg: BackoffConfig,
    attempt: u8 = 0,
    next_retry_at_ms: u64 = 0,
    last_delay_ms: u32 = 0,
    connected_since_ms: ?u64 = null,
    prng_state: u32,
    total_failures: u32 = 0,
    total_resets: u32 = 0,

    pub fn init(cfg: BackoffConfig) ReconnectBackoff {
        const seed = if (cfg.jitter_seed == 0) 0x9E37_79B9 else cfg.jitter_seed;
        return .{
            .cfg = cfg,
            .prng_state = seed,
        };
    }

    pub fn reset(self: *ReconnectBackoff) void {
        self.attempt = 0;
        self.next_retry_at_ms = 0;
        self.last_delay_ms = 0;
        self.connected_since_ms = null;
        self.total_resets += 1;
    }

    pub fn isExhausted(self: *const ReconnectBackoff) bool {
        return self.cfg.max_attempts > 0 and self.attempt >= self.cfg.max_attempts;
    }

    pub fn canAttempt(self: *const ReconnectBackoff, now_ms: u64) bool {
        if (self.isExhausted()) return false;
        return now_ms >= self.next_retry_at_ms;
    }

    pub fn remainingWaitMs(self: *const ReconnectBackoff, now_ms: u64) u64 {
        if (now_ms >= self.next_retry_at_ms) return 0;
        return self.next_retry_at_ms - now_ms;
    }

    /// Record a failed connect attempt, advancing exponential delay + jitter.
    pub fn recordFailure(self: *ReconnectBackoff, now_ms: u64) u32 {
        self.connected_since_ms = null;
        const shift: u5 = @intCast(@min(@as(u32, self.attempt), 20));
        const base: u64 = @max(@as(u64, self.cfg.base_ms), 1);
        const cap: u64 = @max(@as(u64, self.cfg.max_ms), base);
        const raw = @min(base << shift, cap);

        const jitter_pct: u64 = @min(@as(u64, self.cfg.jitter_pct), 50);
        const delay_u64 = if (jitter_pct == 0) raw else blk: {
            const span = (raw * jitter_pct) / 100;
            if (span == 0) break :blk raw;
            const r = self.nextRand();
            // Map r into [0, 2*span], then shift to [-span, +span].
            const offset: u64 = @as(u64, r) % (span * 2 + 1);
            const candidate = if (offset >= span)
                raw + (offset - span)
            else
                raw - (span - offset);
            const min_floor = @max(base / 2, 1);
            break :blk @min(@max(candidate, min_floor), cap);
        };

        const delay: u32 = @intCast(delay_u64);
        self.last_delay_ms = delay;
        self.next_retry_at_ms = now_ms +| delay;
        self.attempt = @min(self.attempt +| 1, 255);
        self.total_failures +|= 1;
        return delay;
    }

    pub fn recordConnected(self: *ReconnectBackoff, now_ms: u64) void {
        self.connected_since_ms = now_ms;
        self.next_retry_at_ms = now_ms;
    }

    /// Call periodically while connected; resets backoff once link stays up >= `stable_reset_ms`.
    pub fn tickStable(self: *ReconnectBackoff, now_ms: u64) bool {
        const since = self.connected_since_ms orelse return false;
        if (now_ms >= since and (now_ms - since) >= self.cfg.stable_reset_ms and self.attempt > 0) {
            self.attempt = 0;
            self.last_delay_ms = 0;
            self.total_resets +|= 1;
            return true;
        }
        return false;
    }

    /// Handle disconnect: user-requested disconnect resets cleanly; involuntary flap
    /// before `stable_reset_ms` preserves escalated backoff and schedules next retry.
    pub fn recordDisconnect(self: *ReconnectBackoff, now_ms: u64, reason: DisconnectReason) u32 {
        if (reason == .user_requested) {
            self.reset();
            return 0;
        }
        if (self.connected_since_ms) |since| {
            if (now_ms >= since and (now_ms - since) >= self.cfg.stable_reset_ms) {
                self.attempt = 0;
            }
        }
        self.connected_since_ms = null;
        return self.recordFailure(now_ms);
    }

    fn nextRand(self: *ReconnectBackoff) u32 {
        var x = self.prng_state;
        x ^= x << 13;
        x ^= x >> 17;
        x ^= x << 5;
        self.prng_state = x;
        return x;
    }
};

pub const PortalState = enum(u8) {
    idle = 0,
    probing = 1,
    online = 2,
    portal_detected = 3,
    portal_authenticated = 4,
    offline = 5,
};

pub const PortalConfig = struct {
    probe_host: []const u8 = "connectivity.example.org",
    probe_path: []const u8 = "/generate_204",
    /// Expected HTTP status for an unobstructed internet probe (default `204`).
    expected_status: u16 = 204,
    /// Optional exact body token expected when `expected_status == 200`.
    expected_body_token: []const u8 = "",
    /// Consecutive transport failures before transitioning to `.offline`.
    offline_failure_threshold: u8 = 2,
    /// Minimum interval between automatic re-probes while in `.portal_detected` or `.offline`.
    reprobe_interval_ms: u32 = 15_000,
};

/// Zero-heap captive-portal detection FSM preventing background OPDS/KOSync
/// jobs from hammering hotel/airport login walls.
pub const CaptivePortalFsm = struct {
    cfg: PortalConfig,
    state: PortalState = .idle,
    portal_url_buf: [MAX_PORTAL_URL_LEN]u8 = @splat(0),
    portal_url_len: u16 = 0,
    consecutive_failures: u8 = 0,
    last_probe_ms: u64 = 0,
    has_probed: bool = false,
    probes_run: u32 = 0,
    portals_seen: u32 = 0,

    pub fn init(cfg: PortalConfig) CaptivePortalFsm {
        return .{ .cfg = cfg };
    }

    pub fn portalUrl(self: *const CaptivePortalFsm) []const u8 {
        return self.portal_url_buf[0..self.portal_url_len];
    }

    /// Background OPDS/KOSync/OTA network traffic is only permitted when unobstructed.
    pub fn isSyncAllowed(self: *const CaptivePortalFsm) bool {
        return self.state == .online or self.state == .portal_authenticated;
    }

    pub fn shouldProbe(self: *const CaptivePortalFsm, now_ms: u64) bool {
        if (self.state == .idle or !self.has_probed) return true;
        if (self.state == .portal_detected or self.state == .offline) {
            return now_ms >= self.last_probe_ms and (now_ms - self.last_probe_ms) >= self.cfg.reprobe_interval_ms;
        }
        return false;
    }

    pub fn resetOnLinkDown(self: *CaptivePortalFsm) void {
        self.state = .idle;
        self.portal_url_len = 0;
        self.consecutive_failures = 0;
        self.has_probed = false;
    }

    pub fn beginProbe(self: *CaptivePortalFsm, now_ms: u64) void {
        self.state = .probing;
        self.last_probe_ms = now_ms;
        self.has_probed = true;
        self.probes_run += 1;
    }

    /// Classify an HTTP probe response into `.online`, `.portal_authenticated`, or `.portal_detected`.
    pub fn evaluateResponse(
        self: *CaptivePortalFsm,
        head: http_mod.ResponseHead,
        body_snippet: []const u8,
        was_portal: bool,
    ) PortalState {
        self.consecutive_failures = 0;

        // 1. Standard 204 No Content probe succeeded (must have empty body).
        if (self.cfg.expected_status == 204 and head.status_code == 204 and body_snippet.len == 0) {
            self.portal_url_len = 0;
            self.state = if (was_portal) .portal_authenticated else .online;
            return self.state;
        }

        // 2. Custom 200 OK token probe (e.g. "Success") succeeded.
        if (self.cfg.expected_status == 200 and head.status_code == 200 and self.cfg.expected_body_token.len > 0) {
            const trimmed = std.mem.trim(u8, body_snippet, " \r\n\t");
            if (std.mem.eql(u8, trimmed, self.cfg.expected_body_token)) {
                self.portal_url_len = 0;
                self.state = if (was_portal) .portal_authenticated else .online;
                return self.state;
            }
        }

        // 3. Explicit RFC 6585 511 Network Authentication Required or 3xx redirect to login wall.
        if (head.status_code == 511 or head.isRedirect()) {
            self.capturePortalUrl(head.location());
            self.state = .portal_detected;
            self.portals_seen += 1;
            return self.state;
        }

        // 4. Unexpected 200 HTML splash page or unexpected status indicates interception.
        self.portal_url_len = 0;
        self.state = .portal_detected;
        self.portals_seen += 1;
        return self.state;
    }

    pub fn recordProbeTransportFailure(self: *CaptivePortalFsm, now_ms: u64) PortalState {
        self.last_probe_ms = now_ms;
        self.has_probed = true;
        self.consecutive_failures = @min(self.consecutive_failures +| 1, 255);
        if (self.consecutive_failures >= @max(self.cfg.offline_failure_threshold, 1)) {
            self.state = .offline;
        } else {
            self.state = .idle;
        }
        return self.state;
    }

    /// Execute an end-to-end captive-portal probe over `HttpClient`.
    pub fn runProbe(self: *CaptivePortalFsm, client: *http_mod.HttpClient, now_ms: u64) PortalState {
        const was_portal = (self.state == .portal_detected);
        self.beginProbe(now_ms);

        const head = client.send(.{
            .method = .get,
            .host = self.cfg.probe_host,
            .path = self.cfg.probe_path,
            .close_connection = true,
        }) catch {
            return self.recordProbeTransportFailure(now_ms);
        };

        var snippet: [128]u8 = undefined;
        var snippet_len: usize = 0;
        while (!client.body_done and snippet_len < snippet.len) {
            const n = client.readBody(snippet[snippet_len..]) catch {
                return self.recordProbeTransportFailure(now_ms);
            };
            if (n == 0) break;
            snippet_len += n;
        }
        // Drain any remaining bytes cleanly if short.
        var discard: [64]u8 = undefined;
        var drain_loops: usize = 0;
        while (!client.body_done and drain_loops < 8) : (drain_loops += 1) {
            const n = client.readBody(&discard) catch break;
            if (n == 0) break;
        }

        return self.evaluateResponse(head, snippet[0..snippet_len], was_portal);
    }

    fn capturePortalUrl(self: *CaptivePortalFsm, url: []const u8) void {
        self.portal_url_len = 0;
        var dst: usize = 0;
        for (url) |ch| {
            if (dst >= self.portal_url_buf.len) break;
            if (ch < 0x20 or ch >= 0x7F) continue;
            self.portal_url_buf[dst] = ch;
            dst += 1;
        }
        self.portal_url_len = @intCast(dst);
    }
};

test "ReconnectBackoff enforces exponential cap, bounded jitter, exhaustion, and stable-uptime flap guard" {
    var bo = comms.ReconnectBackoff.init(.{
        .base_ms = 1000,
        .max_ms = 8000,
        .max_attempts = 5,
        .jitter_pct = 20,
        .stable_reset_ms = 30_000,
        .jitter_seed = 0x1234_5678,
    });

    try testing.expect(bo.canAttempt(0));
    const d0 = bo.recordFailure(100);
    try testing.expect(d0 >= 800 and d0 <= 1200);
    try testing.expect(!bo.canAttempt(100 + d0 - 1));
    try testing.expect(bo.canAttempt(100 + d0));

    const d1 = bo.recordFailure(2000);
    try testing.expect(d1 >= 1600 and d1 <= 2400);

    const d2 = bo.recordFailure(5000);
    try testing.expect(d2 >= 3200 and d2 <= 4800);

    // Flapping AP: connected briefly (5s < stable_reset_ms) then drops -> keeps escalated attempt count!
    bo.recordConnected(10_000);
    try testing.expect(!bo.tickStable(15_000));
    const d3 = bo.recordDisconnect(15_000, .link_lost);
    try testing.expect(d3 >= 6400 and d3 <= 8000);
    try testing.expectEqual(@as(u8, 4), bo.attempt);

    // One more failure hits max_attempts = 5 -> exhausted.
    const d4 = bo.recordFailure(25_000);
    try testing.expect(d4 >= 6400 and d4 <= 8000);
    try testing.expect(bo.isExhausted());
    try testing.expect(!bo.canAttempt(999_999));

    // Explicit user reset clears exhaustion; stable connection for >= 30s resets attempt counter.
    bo.reset();
    _ = bo.recordFailure(1000);
    try testing.expectEqual(@as(u8, 1), bo.attempt);
    bo.recordConnected(5000);
    try testing.expect(bo.tickStable(35_000));
    try testing.expectEqual(@as(u8, 0), bo.attempt);
}

test "Esp32C6 reconnectWithBackoff gates retry timing and resets after link recovery" {
    var link = comms.bus.MockLinkTransport{ .max_read_chunk = 4 };
    var pwr = comms.bus.MockGpioPin{};
    var rst = comms.bus.MockGpioPin{};
    var clk = comms.bus.MockClock{};

    link.queueRx("OK\r\nOK\r\nOK\r\n"); // powerUp (3 cmds)

    var wifi = comms.Esp32C6.init(.{
        .link = link.transport(),
        .pwr_en = pwr.pin(),
        .reset_n = rst.pin(),
        .clock = clk.clock(),
    });
    try wifi.powerUp();

    var bo = comms.ReconnectBackoff.init(.{
        .base_ms = 1000,
        .max_ms = 10_000,
        .max_attempts = 3,
        .jitter_pct = 0,
    });

    // Attempt 1 fails -> backoff active for 1000ms.
    link.clearRx();
    link.max_read_chunk = 7;
    link.queueRx("ERROR\r\n");
    try testing.expectError(
        comms.WifiError.CommandFailed,
        wifi.reconnectWithBackoff("HomeAP", "CorrectHorse2026", .wpa2_psk, &bo),
    );
    try testing.expectEqual(@as(u8, 1), bo.attempt);

    // Calling before backoff expires fails fast with BackoffActive (no AT command sent).
    try testing.expectError(
        comms.WifiError.BackoffActive,
        wifi.reconnectWithBackoff("HomeAP", "CorrectHorse2026", .wpa2_psk, &bo),
    );

    // Advance clock past delay -> Attempt 2 succeeds!
    clk.now_ms += 1000;
    link.clearRx();
    link.max_read_chunk = 4;
    link.queueRx("OK\r\n");
    try wifi.reconnectWithBackoff("HomeAP", "CorrectHorse2026", .wpa2_psk, &bo);
    try testing.expectEqual(comms.WifiState.connected, wifi.state);
    try testing.expect(bo.connected_since_ms != null);
}

test "CaptivePortalFsm detects 302 login wall, 511, HTML splash, authenticates on 204, and gates sync" {
    var tr = MockHttpTransport{};
    var http = comms.HttpClient.init(tr.transport());
    var fsm = comms.CaptivePortalFsm.init(.{
        .probe_host = "connectivity.example.org",
        .probe_path = "/generate_204",
        .expected_status = 204,
        .offline_failure_threshold = 2,
        .reprobe_interval_ms = 10_000,
    });

    try testing.expect(!fsm.isSyncAllowed());
    try testing.expect(fsm.shouldProbe(0));

    // 1. Hotel Wi-Fi redirects probe to captive login page.
    tr.setRx("HTTP/1.1 302 Found\r\nLocation: http://portal.hotel.example/login\r\nContent-Length: 0\r\n\r\n");
    try testing.expectEqual(comms.PortalState.portal_detected, fsm.runProbe(&http, 1000));
    try testing.expect(!fsm.isSyncAllowed());
    try testing.expectEqualStrings("http://portal.hotel.example/login", fsm.portalUrl());
    try testing.expect(!fsm.shouldProbe(5000));
    try testing.expect(fsm.shouldProbe(11_000));

    // 2. User completes login -> next probe returns 204 No Content -> portal_authenticated!
    http.resetConnection();
    tr.setRx("HTTP/1.1 204 No Content\r\n\r\n");
    try testing.expectEqual(comms.PortalState.portal_authenticated, fsm.runProbe(&http, 12_000));
    try testing.expect(fsm.isSyncAllowed());
    try testing.expectEqualStrings("", fsm.portalUrl());

    // 3. Link drops -> resetOnLinkDown returns to idle; 2 transport failures -> offline.
    fsm.resetOnLinkDown();
    try testing.expectEqual(comms.PortalState.idle, fsm.state);
    tr.fail_io = true;
    http.resetConnection();
    try testing.expectEqual(comms.PortalState.idle, fsm.runProbe(&http, 20_000));
    http.resetConnection();
    try testing.expectEqual(comms.PortalState.offline, fsm.runProbe(&http, 21_000));
    try testing.expect(!fsm.isSyncAllowed());

    // 4. Unexpected 200 HTML splash page or 511 also classifies as portal_detected.
    tr.fail_io = false;
    http.resetConnection();
    tr.setRx("HTTP/1.1 200 OK\r\nContent-Length: 21\r\n\r\n<html>Sign In!</html>");
    try testing.expectEqual(comms.PortalState.portal_detected, fsm.runProbe(&http, 40_000));
    try testing.expect(!fsm.isSyncAllowed());

    http.resetConnection();
    tr.setRx("HTTP/1.1 511 Network Authentication Required\r\nLocation: http://auth.cafe.example/\r\nContent-Length: 0\r\n\r\n");
    try testing.expectEqual(comms.PortalState.portal_detected, fsm.runProbe(&http, 60_000));
    try testing.expectEqualStrings("http://auth.cafe.example/", fsm.portalUrl());
}

test "ReconnectBackoff saturates timestamps and counters at integer maximums" {
    var bo = comms.ReconnectBackoff.init(.{ .base_ms = 1_000, .max_ms = 60_000, .jitter_pct = 0 });
    bo.total_failures = std.math.maxInt(u32);
    const delay = bo.recordFailure(std.math.maxInt(u64) - 10);
    try testing.expectEqual(@as(u32, 1_000), delay);
    try testing.expectEqual(std.math.maxInt(u64), bo.next_retry_at_ms);
    try testing.expectEqual(std.math.maxInt(u32), bo.total_failures);
}

const comms = @import("root.zig");
const testing = std.testing;

const MockHttpTransport = struct {
    rx_buf: [2048]u8 = @splat(0),
    rx_pos: usize = 0,
    rx_len: usize = 0,
    fail_io: bool = false,

    fn transport(self: *MockHttpTransport) comms.Transport {
        return .{
            .ptr = @ptrCast(self),
            .writeAll = writeAllFn,
            .readSome = readSomeFn,
        };
    }

    fn setRx(self: *MockHttpTransport, s: []const u8) void {
        self.rx_pos = 0;
        self.rx_len = @min(s.len, self.rx_buf.len);
        @memcpy(self.rx_buf[0..self.rx_len], s[0..self.rx_len]);
    }

    fn writeAllFn(raw: *anyopaque, _: []const u8) comms.HttpError!void {
        const self: *MockHttpTransport = @ptrCast(@alignCast(raw));
        if (self.fail_io) return comms.HttpError.TransportFailed;
    }

    fn readSomeFn(raw: *anyopaque, out: []u8) comms.HttpError!usize {
        const self: *MockHttpTransport = @ptrCast(@alignCast(raw));
        if (self.fail_io) return comms.HttpError.TransportFailed;
        if (self.rx_pos >= self.rx_len) return 0;
        const n = @min(self.rx_len - self.rx_pos, out.len);
        @memcpy(out[0..n], self.rx_buf[self.rx_pos .. self.rx_pos + n]);
        self.rx_pos += n;
        return n;
    }
};
