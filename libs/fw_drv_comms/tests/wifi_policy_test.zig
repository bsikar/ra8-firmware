//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const comms = @import("fw_drv_comms");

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
