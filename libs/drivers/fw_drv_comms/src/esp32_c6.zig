//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig zero-heap ESP32-C6 Wi-Fi bridge driver:
//! - Power/reset pin sequencing (`WIFI_PWR_EN`, `RADIO_RESET_REQ_N`)
//! - AT/SPI command framing with strict injection & WPA2/WPA3 credential checks
//! - Network scan (RSSI-sorted), connect/disconnect, RSSI telemetry
//! - TLS socket FSM (`closed` -> `connecting` -> `tls_open` -> `closing`)
//!   with direct adapter into `http_client.Transport`
//! - DTIM / modem-sleep power modes and timeout hardware-reset recovery.

const std = @import("std");
const bus_mod = @import("bus.zig");
const http_mod = @import("http_client.zig");
const tls_pin = @import("tls_pin.zig");
const wifi_policy = @import("wifi_policy.zig");

const BusError = bus_mod.BusError;
const LinkTransport = bus_mod.LinkTransport;
const GpioPin = bus_mod.GpioPin;
const Clock = bus_mod.Clock;

pub const MAX_SCAN_RESULTS: usize = 16;
pub const MAX_SSID_LEN: usize = 32;
pub const MIN_WPA_PASS_LEN: usize = 8;
pub const MAX_WPA_PASS_LEN: usize = 63;

pub const WifiError = error{
    NotPowered,
    InvalidSsid,
    InvalidPassphrase,
    InvalidHost,
    CommandFailed,
    Timeout,
    IoError,
    SocketNotOpen,
    SocketBusy,
    BufferTooSmall,
    NotConnected,
    TlsPinMismatch,
    BackoffActive,
    BackoffExhausted,
};

pub const SecurityMode = enum(u8) {
    open = 0,
    wpa2_psk = 3,
    wpa2_wpa3_psk = 4,
    wpa3_sae = 6,
};

pub const PowerSaveMode = enum(u8) {
    active = 0,
    modem_dtim1 = 1,
    modem_dtim3 = 2,
    light_sleep = 3,
};

pub const WifiState = enum(u8) {
    off = 0,
    ready = 1,
    connected = 2,
    faulted = 3,
};

pub const SocketState = enum(u8) {
    closed = 0,
    connecting = 1,
    tls_open = 2,
    closing = 3,
    faulted = 4,
};

pub const ScanEntry = struct {
    security: SecurityMode = .open,
    ssid_buf: [MAX_SSID_LEN]u8 = @splat(0),
    ssid_len: u8 = 0,
    rssi_dbm: i8 = -100,
    channel: u8 = 1,

    pub fn ssid(self: *const ScanEntry) []const u8 {
        return self.ssid_buf[0..self.ssid_len];
    }
};

pub const Esp32C6Config = struct {
    link: LinkTransport,
    pwr_en: GpioPin,
    reset_n: GpioPin,
    clock: Clock,
    reset_pulse_ms: u32 = 15,
    boot_settle_ms: u32 = 60,
    cmd_timeout_ms: u32 = 2000,
};

pub const Esp32C6 = struct {
    cfg: Esp32C6Config,
    state: WifiState = .off,
    socket_state: SocketState = .closed,
    power_save: PowerSaveMode = .active,
    connected_ssid: [MAX_SSID_LEN]u8 = @splat(0),
    connected_ssid_len: u8 = 0,
    rssi_dbm: i8 = -100,
    ipv4: [4]u8 = .{ 0, 0, 0, 0 },
    reset_recoveries: u32 = 0,
    timeout_count: u32 = 0,
    tls_pin_verifier: ?tls_pin.TlsPinVerifier = null,

    /// Initialize an `Esp32C6` driver in place without returning the struct by value.
    pub fn initInPlace(self: *Esp32C6, cfg: Esp32C6Config) void {
        self.* = .{ .cfg = cfg };
    }

    pub fn init(cfg: Esp32C6Config) Esp32C6 {
        return .{ .cfg = cfg };
    }

    pub fn connectedSsid(self: *const Esp32C6) []const u8 {
        return self.connected_ssid[0..self.connected_ssid_len];
    }

    /// Attach an optional OPDS TLS-pinning verifier checked by `openPinnedTlsSocket`.
    pub fn setTlsPinVerifier(self: *Esp32C6, verifier: ?tls_pin.TlsPinVerifier) void {
        self.tls_pin_verifier = verifier;
    }

    /// Power up ESP32-C6 rail, pulse `RADIO_RESET_REQ_N`, wait settle, and verify `AT` OK.
    pub fn powerUp(self: *Esp32C6) WifiError!void {
        self.cfg.reset_n.setHigh(self.cfg.reset_n.ptr, false);
        self.cfg.pwr_en.setHigh(self.cfg.pwr_en.ptr, true);
        self.cfg.clock.sleepMs(self.cfg.clock.ptr, self.cfg.reset_pulse_ms);
        self.cfg.reset_n.setHigh(self.cfg.reset_n.ptr, true);
        self.cfg.clock.sleepMs(self.cfg.clock.ptr, self.cfg.boot_settle_ms);

        try self.sendCommandExpectOk("AT\r\n");
        try self.sendCommandExpectOk("ATE0\r\n");
        try self.sendCommandExpectOk("AT+CWMODE=1\r\n");
        self.state = .ready;
        self.socket_state = .closed;
        self.power_save = .active;
    }

    /// Cleanly shut down socket and power down ESP32-C6 rail.
    pub fn powerDown(self: *Esp32C6) void {
        self.socket_state = .closed;
        self.state = .off;
        self.connected_ssid_len = 0;
        self.ipv4 = .{ 0, 0, 0, 0 };
        self.cfg.reset_n.setHigh(self.cfg.reset_n.ptr, false);
        self.cfg.pwr_en.setHigh(self.cfg.pwr_en.ptr, false);
    }

    /// Validate SSID and WPA2/WPA3 passphrase against length & AT-command injection rules.
    pub fn validateCredentials(ssid: []const u8, passphrase: []const u8, security: SecurityMode) WifiError!void {
        if (ssid.len == 0 or ssid.len > MAX_SSID_LEN) return WifiError.InvalidSsid;
        if (!isSafeAtString(ssid)) return WifiError.InvalidSsid;

        switch (security) {
            .open => {
                if (passphrase.len != 0) return WifiError.InvalidPassphrase;
            },
            .wpa2_psk, .wpa2_wpa3_psk, .wpa3_sae => {
                if (passphrase.len < MIN_WPA_PASS_LEN or passphrase.len > MAX_WPA_PASS_LEN) {
                    return WifiError.InvalidPassphrase;
                }
                if (!isSafeAtString(passphrase)) return WifiError.InvalidPassphrase;
            },
        }
    }

    /// Scan visible Wi-Fi networks (`+CWLAP:`) and sort strongest RSSI first.
    /// Parses `+CWLAP:` responses incrementally line-by-line in a 128-byte buffer
    /// instead of staging a 1.5 KiB full-scan buffer on the RTOS thread stack.
    pub fn scanNetworks(self: *Esp32C6, out: []ScanEntry) WifiError![]ScanEntry {
        if (self.state == .off) return WifiError.NotPowered;
        self.cfg.link.writeAll("AT+CWLAP\r\n") catch |err| return self.mapBusError(err);

        const start_ms = self.cfg.clock.nowMs(self.cfg.clock.ptr);
        var line_buf: [128]u8 = undefined;
        var len: usize = 0;
        var idle_polls: u32 = 0;
        var count: usize = 0;

        scan_loop: while (true) {
            if (len >= line_buf.len) return WifiError.BufferTooSmall;
            const n = self.cfg.link.read(self.cfg.link.ptr, line_buf[len..]) catch |err|
                return self.mapBusError(err);
            if (n > 0) {
                len += n;
                idle_polls = 0;
                while (std.mem.indexOfScalar(u8, line_buf[0..len], '\n')) |nl| {
                    const line = std.mem.trim(u8, line_buf[0..nl], " \r\t");
                    const consumed = nl + 1;
                    if (std.mem.eql(u8, line, "OK") or std.mem.eql(u8, line, "SEND OK")) {
                        break :scan_loop;
                    }
                    if (std.mem.eql(u8, line, "ERROR") or std.mem.eql(u8, line, "FAIL")) {
                        return WifiError.CommandFailed;
                    }
                    if (std.mem.startsWith(u8, line, "+CWLAP:(") and count < out.len) {
                        if (parseCwlapLine(line)) |entry| {
                            out[count] = entry;
                            count += 1;
                        }
                    }
                    const rem = len - consumed;
                    if (rem > 0) {
                        std.mem.copyForwards(u8, line_buf[0..rem], line_buf[consumed..len]);
                    }
                    len = rem;
                }
            } else {
                idle_polls += 1;
                self.cfg.clock.sleepMs(self.cfg.clock.ptr, 5);
                if (self.cfg.clock.nowMs(self.cfg.clock.ptr) - start_ms >= self.cfg.cmd_timeout_ms or idle_polls > 400) {
                    self.timeout_count += 1;
                    return WifiError.Timeout;
                }
            }
        }

        // Insertion sort descending by RSSI (N <= 16).
        var i: usize = 1;
        while (i < count) : (i += 1) {
            const key = out[i];
            var j = i;
            while (j > 0 and out[j - 1].rssi_dbm < key.rssi_dbm) : (j -= 1) {
                out[j] = out[j - 1];
            }
            out[j] = key;
        }
        return out[0..count];
    }

    /// Connect to an AP after strict WPA2/WPA3 validation.
    pub fn connect(self: *Esp32C6, ssid: []const u8, passphrase: []const u8, security: SecurityMode) WifiError!void {
        if (self.state == .off) return WifiError.NotPowered;
        try validateCredentials(ssid, passphrase, security);

        var cmd_buf: [160]u8 = undefined;
        const cmd = std.fmt.bufPrint(&cmd_buf, "AT+CWJAP=\"{s}\",\"{s}\"\r\n", .{ ssid, passphrase }) catch
            return WifiError.BufferTooSmall;
        try self.sendCommandExpectOk(cmd);

        self.connected_ssid = @splat(0);
        @memcpy(self.connected_ssid[0..ssid.len], ssid);
        self.connected_ssid_len = @intCast(ssid.len);
        self.state = .connected;
        self.rssi_dbm = -55;
    }

    /// Attempt Wi-Fi reconnect governed by exponential backoff + jitter state.
    pub fn reconnectWithBackoff(
        self: *Esp32C6,
        ssid: []const u8,
        passphrase: []const u8,
        security: SecurityMode,
        backoff: *wifi_policy.ReconnectBackoff,
    ) WifiError!void {
        const now_ms = self.cfg.clock.nowMs(self.cfg.clock.ptr);
        if (backoff.isExhausted()) return WifiError.BackoffExhausted;
        if (!backoff.canAttempt(now_ms)) return WifiError.BackoffActive;

        self.connect(ssid, passphrase, security) catch |err| {
            _ = backoff.recordFailure(now_ms);
            return err;
        };
        backoff.recordConnected(now_ms);
    }

    pub fn disconnect(self: *Esp32C6) WifiError!void {
        if (self.state == .off) return WifiError.NotPowered;
        if (self.socket_state != .closed) {
            self.closeTlsSocket() catch {};
        }
        try self.sendCommandExpectOk("AT+CWQAP\r\n");
        self.connected_ssid_len = 0;
        self.ipv4 = .{ 0, 0, 0, 0 };
        self.rssi_dbm = -100;
        self.state = .ready;
    }

    /// Query active AP RSSI via `AT+CWJAP?` (`+CWJAP:"ssid","bssid",ch,rssi`).
    pub fn pollRssi(self: *Esp32C6) WifiError!i8 {
        if (self.state != .connected) return WifiError.NotConnected;
        var resp: [256]u8 = undefined;
        const body = try self.execCommand("AT+CWJAP?\r\n", &resp);
        var lines = std.mem.splitScalar(u8, body, '\n');
        while (lines.next()) |raw_line| {
            const line = std.mem.trim(u8, raw_line, " \r\t");
            if (!std.mem.startsWith(u8, line, "+CWJAP:")) continue;
            // Last comma-separated integer is RSSI dBm.
            if (std.mem.lastIndexOfScalar(u8, line, ',')) |comma| {
                const val_str = std.mem.trim(u8, line[comma + 1 ..], " \r\t");
                if (std.fmt.parseInt(i8, val_str, 10)) |rssi| {
                    self.rssi_dbm = rssi;
                    return rssi;
                } else |_| {}
            }
        }
        return WifiError.CommandFailed;
    }

    /// Configure ESP32-C6 DTIM / modem-sleep power-saving profile.
    pub fn setPowerSave(self: *Esp32C6, mode: PowerSaveMode) WifiError!void {
        if (self.state == .off) return WifiError.NotPowered;
        const cmd: []const u8 = switch (mode) {
            .active => "AT+SLEEP=0\r\n",
            .modem_dtim1 => "AT+SLEEP=2,1\r\n",
            .modem_dtim3 => "AT+SLEEP=2,3\r\n",
            .light_sleep => "AT+SLEEP=1\r\n",
        };
        try self.sendCommandExpectOk(cmd);
        self.power_save = mode;
    }

    // --- TLS Socket State Machine ---

    pub fn openTlsSocket(self: *Esp32C6, host: []const u8, port: u16, verify_ca: bool) WifiError!void {
        if (self.state != .connected) return WifiError.NotConnected;
        if (self.socket_state != .closed) return WifiError.SocketBusy;
        if (host.len == 0 or host.len > 96 or !isSafeAtString(host) or port == 0) {
            return WifiError.InvalidHost;
        }

        self.socket_state = .connecting;
        const ca_cmd = if (verify_ca) "AT+CIPSSLCCONF=2\r\n" else "AT+CIPSSLCCONF=0\r\n";
        self.sendCommandExpectOk(ca_cmd) catch |err| {
            self.socket_state = .faulted;
            return err;
        };

        var cmd_buf: [160]u8 = undefined;
        const cmd = std.fmt.bufPrint(&cmd_buf, "AT+CIPSTART=\"SSL\",\"{s}\",{d}\r\n", .{ host, port }) catch {
            self.socket_state = .closed;
            return WifiError.BufferTooSmall;
        };
        self.sendCommandExpectOk(cmd) catch |err| {
            self.socket_state = .faulted;
            return err;
        };
        self.socket_state = .tls_open;
    }

    /// Open a TLS socket and enforce the attached OPDS TLS pin before allowing traffic.
    /// Immediately closes and faults the socket on any pin mismatch or unpinned strict host.
    pub fn openPinnedTlsSocket(
        self: *Esp32C6,
        host: []const u8,
        port: u16,
        verify_ca: bool,
        kind: tls_pin.PinKind,
        presented_sha256: *const [tls_pin.SHA256_LEN]u8,
    ) WifiError!void {
        try self.openTlsSocket(host, port, verify_ca);
        if (self.tls_pin_verifier) |v| {
            v.verify(host, port, kind, presented_sha256) catch {
                self.closeTlsSocket() catch {};
                self.socket_state = .faulted;
                return WifiError.TlsPinMismatch;
            };
        }
    }

    pub fn sendSocket(self: *Esp32C6, payload: []const u8) WifiError!void {
        if (self.socket_state != .tls_open) return WifiError.SocketNotOpen;
        if (payload.len == 0) return;

        var hdr_buf: [40]u8 = undefined;
        const hdr = std.fmt.bufPrint(&hdr_buf, "AT+CIPSEND={d}\r\n", .{payload.len}) catch
            return WifiError.BufferTooSmall;
        self.cfg.link.writeAll(hdr) catch |err| return self.mapBusError(err);
        self.cfg.link.writeAll(payload) catch |err| return self.mapBusError(err);

        var resp: [128]u8 = undefined;
        _ = try self.readUntilTerminal(&resp);
    }

    pub fn recvSocket(self: *Esp32C6, out: []u8) WifiError!usize {
        if (self.socket_state != .tls_open) return WifiError.SocketNotOpen;
        const n = self.cfg.link.read(self.cfg.link.ptr, out) catch |err| return self.mapBusError(err);
        return n;
    }

    pub fn closeTlsSocket(self: *Esp32C6) WifiError!void {
        if (self.socket_state == .closed) return;
        self.socket_state = .closing;
        self.sendCommandExpectOk("AT+CIPCLOSE\r\n") catch {};
        self.socket_state = .closed;
    }

    /// Expose the open TLS socket directly as an `http_client.Transport`.
    pub fn asHttpTransport(self: *Esp32C6) http_mod.Transport {
        return .{
            .ptr = @ptrCast(self),
            .writeAll = httpWriteAll,
            .readSome = httpReadSome,
        };
    }

    /// Recover from link timeout or wedged firmware by pulsing `RADIO_RESET_REQ_N`
    /// and re-handshaking `AT` cleanly.
    pub fn recoverFromTimeout(self: *Esp32C6) WifiError!void {
        self.socket_state = .closed;
        self.connected_ssid_len = 0;
        self.state = .faulted;
        if (self.cfg.link.flush) |f| f(self.cfg.link.ptr);

        self.cfg.reset_n.setHigh(self.cfg.reset_n.ptr, false);
        self.cfg.clock.sleepMs(self.cfg.clock.ptr, self.cfg.reset_pulse_ms);
        self.cfg.reset_n.setHigh(self.cfg.reset_n.ptr, true);
        self.cfg.clock.sleepMs(self.cfg.clock.ptr, self.cfg.boot_settle_ms);

        try self.sendCommandExpectOk("AT\r\n");
        try self.sendCommandExpectOk("ATE0\r\n");
        self.state = .ready;
        self.reset_recoveries += 1;
    }

    fn httpWriteAll(raw: *anyopaque, bytes: []const u8) http_mod.HttpError!void {
        const self: *Esp32C6 = @ptrCast(@alignCast(raw));
        self.sendSocket(bytes) catch return http_mod.HttpError.TransportFailed;
    }

    fn httpReadSome(raw: *anyopaque, out: []u8) http_mod.HttpError!usize {
        const self: *Esp32C6 = @ptrCast(@alignCast(raw));
        return self.recvSocket(out) catch return http_mod.HttpError.TransportFailed;
    }

    fn sendCommandExpectOk(self: *Esp32C6, cmd: []const u8) WifiError!void {
        var resp: [256]u8 = undefined;
        _ = try self.execCommand(cmd, &resp);
    }

    fn execCommand(self: *Esp32C6, cmd: []const u8, resp_buf: []u8) WifiError![]const u8 {
        self.cfg.link.writeAll(cmd) catch |err| return self.mapBusError(err);
        return self.readUntilTerminal(resp_buf);
    }

    fn readUntilTerminal(self: *Esp32C6, out: []u8) WifiError![]const u8 {
        const start_ms = self.cfg.clock.nowMs(self.cfg.clock.ptr);
        var len: usize = 0;
        var idle_polls: u32 = 0;

        while (true) {
            if (len >= out.len) return WifiError.BufferTooSmall;
            const n = self.cfg.link.read(self.cfg.link.ptr, out[len..]) catch |err| return self.mapBusError(err);
            if (n > 0) {
                len += n;
                idle_polls = 0;
                const slice = out[0..len];
                if (std.mem.indexOf(u8, slice, "\r\nOK\r\n") != null or
                    std.mem.eql(u8, slice, "OK\r\n") or
                    std.mem.indexOf(u8, slice, "SEND OK\r\n") != null)
                {
                    return slice;
                }
                if (std.mem.indexOf(u8, slice, "\r\nERROR\r\n") != null or
                    std.mem.eql(u8, slice, "ERROR\r\n") or
                    std.mem.indexOf(u8, slice, "FAIL\r\n") != null)
                {
                    return WifiError.CommandFailed;
                }
            } else {
                idle_polls += 1;
                self.cfg.clock.sleepMs(self.cfg.clock.ptr, 5);
                if (self.cfg.clock.nowMs(self.cfg.clock.ptr) - start_ms >= self.cfg.cmd_timeout_ms or idle_polls > 400) {
                    self.timeout_count += 1;
                    return WifiError.Timeout;
                }
            }
        }
    }

    fn mapBusError(self: *Esp32C6, err: BusError) WifiError {
        if (err == BusError.Timeout) {
            self.timeout_count += 1;
            return WifiError.Timeout;
        }
        return WifiError.IoError;
    }
};

fn isSafeAtString(s: []const u8) bool {
    for (s) |ch| {
        if (ch < 0x20 or ch == 0x7F or ch == '"' or ch == '\\') return false;
    }
    return true;
}

/// Parse `+CWLAP:(sec,"ssid",rssi,"mac",ch)` into a `ScanEntry`.
fn parseCwlapLine(line: []const u8) ?ScanEntry {
    const start = std.mem.indexOfScalar(u8, line, '(') orelse return null;
    const end = std.mem.lastIndexOfScalar(u8, line, ')') orelse return null;
    if (end <= start + 1) return null;
    const inner = line[start + 1 .. end];

    var entry = ScanEntry{};
    const c1 = std.mem.indexOfScalar(u8, inner, ',') orelse return null;
    const sec_num = std.fmt.parseInt(u8, inner[0..c1], 10) catch 0;
    entry.security = switch (sec_num) {
        0 => .open,
        3 => .wpa2_psk,
        4 => .wpa2_wpa3_psk,
        6 => .wpa3_sae,
        else => .wpa2_psk,
    };

    const rest1 = inner[c1 + 1 ..];
    const q1 = std.mem.indexOfScalar(u8, rest1, '"') orelse return null;
    const rest_ssid = rest1[q1 + 1 ..];
    const q2 = std.mem.indexOfScalar(u8, rest_ssid, '"') orelse return null;
    const ssid_str = rest_ssid[0..q2];
    const sn = @min(ssid_str.len, entry.ssid_buf.len);
    @memcpy(entry.ssid_buf[0..sn], ssid_str[0..sn]);
    entry.ssid_len = @intCast(sn);

    const after_ssid = rest_ssid[q2 + 1 ..];
    const c2 = std.mem.indexOfScalar(u8, after_ssid, ',') orelse return null;
    const after_c2 = after_ssid[c2 + 1 ..];
    const c3 = std.mem.indexOfScalar(u8, after_c2, ',') orelse after_c2.len;
    entry.rssi_dbm = std.fmt.parseInt(i8, std.mem.trim(u8, after_c2[0..c3], " "), 10) catch -100;

    if (std.mem.lastIndexOfScalar(u8, inner, ',')) |last_c| {
        entry.channel = std.fmt.parseInt(u8, std.mem.trim(u8, inner[last_c + 1 ..], " "), 10) catch 1;
    }
    return entry;
}

test "Esp32C6 power-up reset sequencing, scan RSSI sorting, connect, RSSI poll, and DTIM sleep" {
    var link = comms.bus.MockLinkTransport{};
    var pwr = comms.bus.MockGpioPin{};
    var rst = comms.bus.MockGpioPin{};
    var clk = comms.bus.MockClock{};

    var wifi = comms.Esp32C6.init(.{
        .link = link.transport(),
        .pwr_en = pwr.pin(),
        .reset_n = rst.pin(),
        .clock = clk.clock(),
    });

    // Queue responses for powerUp (AT, ATE0, AT+CWMODE=1).
    link.queueRx("OK\r\n");
    // Step-by-step: MockLinkTransport reads sequentially, so test each command cleanly.
    link.clearRx();
    link.max_read_chunk = 4; // small chunks force incremental parser assembly
    link.queueRx("OK\r\nOK\r\nOK\r\n");
    try wifi.powerUp();
    try testing.expectEqual(comms.WifiState.ready, wifi.state);
    try testing.expect(pwr.high and rst.high);
    try testing.expect(clk.slept_ms >= 75);

    // Scan returns unsorted +CWLAP lines -> driver sorts strongest RSSI first!
    link.clearRx();
    link.max_read_chunk = 64;
    link.queueRx(
        "+CWLAP:(3,\"WeakNet\",-82,\"00:11:22:33:44:55\",6)\r\n" ++
            "+CWLAP:(6,\"StudioWPA3\",-44,\"00:11:22:33:44:66\",1)\r\n" ++
            "+CWLAP:(0,\"CoffeeOpen\",-68,\"00:11:22:33:44:77\",11)\r\n" ++
            "\r\nOK\r\n",
    );
    var scan_buf: [8]comms.ScanEntry = undefined;
    const nets = try wifi.scanNetworks(&scan_buf);
    try testing.expectEqual(@as(usize, 3), nets.len);
    try testing.expectEqualStrings("StudioWPA3", nets[0].ssid());
    try testing.expectEqual(@as(i8, -44), nets[0].rssi_dbm);
    try testing.expectEqual(comms.SecurityMode.wpa3_sae, nets[0].security);
    try testing.expectEqualStrings("CoffeeOpen", nets[1].ssid());
    try testing.expectEqualStrings("WeakNet", nets[2].ssid());

    // Connect, poll RSSI, switch to modem DTIM3 sleep, disconnect.
    link.clearRx();
    link.queueRx("WIFI CONNECTED\r\nOK\r\n");
    try wifi.connect("StudioWPA3", "correcthorse123", .wpa3_sae);
    try testing.expectEqual(comms.WifiState.connected, wifi.state);
    try testing.expectEqualStrings("StudioWPA3", wifi.connectedSsid());

    link.clearRx();
    link.queueRx("+CWJAP:\"StudioWPA3\",\"00:11:22:33:44:66\",1,-47\r\n\r\nOK\r\n");
    try testing.expectEqual(@as(i8, -47), try wifi.pollRssi());

    link.clearRx();
    link.queueRx("OK\r\n");
    try wifi.setPowerSave(.modem_dtim3);
    try testing.expectEqual(comms.PowerSaveMode.modem_dtim3, wifi.power_save);

    link.clearRx();
    link.queueRx("OK\r\n");
    try wifi.disconnect();
    try testing.expectEqual(comms.WifiState.ready, wifi.state);

    wifi.powerDown();
    try testing.expectEqual(comms.WifiState.off, wifi.state);
    try testing.expect(!pwr.high and !rst.high);
}

test "Esp32C6 enforces strict WPA2/WPA3 credential validation and blocks AT injection" {
    try comms.Esp32C6.validateCredentials("ValidNet", "12345678", .wpa2_psk);
    try comms.Esp32C6.validateCredentials("OpenCafe", "", .open);

    // WPA2 passphrase < 8 chars or > 63 chars rejected.
    try testing.expectError(comms.WifiError.InvalidPassphrase, comms.Esp32C6.validateCredentials("Net", "short", .wpa2_psk));
    const long_pw: [64]u8 = @splat('a');
    try testing.expectError(comms.WifiError.InvalidPassphrase, comms.Esp32C6.validateCredentials("Net", &long_pw, .wpa3_sae));

    // Open network with non-empty passphrase rejected.
    try testing.expectError(comms.WifiError.InvalidPassphrase, comms.Esp32C6.validateCredentials("Open", "secret123", .open));

    // AT injection attempts (`"`, `\r`, `\n`, `\`) in SSID or passphrase rejected!
    try testing.expectError(comms.WifiError.InvalidSsid, comms.Esp32C6.validateCredentials("Net\"\r\nAT+RST", "12345678", .wpa2_psk));
    try testing.expectError(comms.WifiError.InvalidPassphrase, comms.Esp32C6.validateCredentials("Net", "pass\"word12", .wpa2_psk));
    try testing.expectError(comms.WifiError.InvalidSsid, comms.Esp32C6.validateCredentials("", "12345678", .wpa2_psk));
}

test "Esp32C6 TLS socket FSM and HTTP transport adapter" {
    var link = comms.bus.MockLinkTransport{};
    var pwr = comms.bus.MockGpioPin{};
    var rst = comms.bus.MockGpioPin{};
    var clk = comms.bus.MockClock{};

    var wifi = comms.Esp32C6.init(.{
        .link = link.transport(),
        .pwr_en = pwr.pin(),
        .reset_n = rst.pin(),
        .clock = clk.clock(),
    });
    link.max_read_chunk = 4;
    link.queueRx("OK\r\nOK\r\nOK\r\n");
    try wifi.powerUp();

    link.clearRx();
    link.max_read_chunk = 64;
    link.queueRx("OK\r\n");
    try wifi.connect("BooksAP", "supersecret1", .wpa2_psk);

    // Invalid host with AT quote injection rejected.
    try testing.expectError(comms.WifiError.InvalidHost, wifi.openTlsSocket("bad\"host", 443, true));

    link.clearRx();
    link.max_read_chunk = 4;
    link.queueRx("OK\r\nOK\r\n");
    try wifi.openTlsSocket("opds.example.org", 443, true);
    try testing.expectEqual(comms.SocketState.tls_open, wifi.socket_state);

    // Second open rejected while socket busy.
    try testing.expectError(comms.WifiError.SocketBusy, wifi.openTlsSocket("other.example.org", 443, true));

    // Send & receive through `asHttpTransport()` adapter.
    link.clearRx();
    link.max_read_chunk = 64;
    link.queueRx("SEND OK\r\n");
    const tr = wifi.asHttpTransport();
    try tr.writeAll(tr.ptr, "GET / HTTP/1.1\r\n\r\n");

    link.clearRx();
    link.queueRx("HTTP/1.1 200 OK\r\n");
    var rx: [32]u8 = undefined;
    const n = try tr.readSome(tr.ptr, &rx);
    try testing.expectEqualStrings("HTTP/1.1 200 OK\r\n", rx[0..n]);

    link.clearRx();
    link.queueRx("OK\r\n");
    try wifi.closeTlsSocket();
    try testing.expectEqual(comms.SocketState.closed, wifi.socket_state);
}

test "Esp32C6 timeout detection and hardware-reset recovery" {
    var link = comms.bus.MockLinkTransport{};
    var pwr = comms.bus.MockGpioPin{};
    var rst = comms.bus.MockGpioPin{};
    var clk = comms.bus.MockClock{};

    var wifi = comms.Esp32C6.init(.{
        .link = link.transport(),
        .pwr_en = pwr.pin(),
        .reset_n = rst.pin(),
        .clock = clk.clock(),
        .cmd_timeout_ms = 50,
    });
    link.max_read_chunk = 4;
    link.queueRx("OK\r\nOK\r\nOK\r\n");
    try wifi.powerUp();

    // Empty RX causes command timeout.
    link.clearRx();
    var scan_buf: [4]comms.ScanEntry = undefined;
    try testing.expectError(comms.WifiError.Timeout, wifi.scanNetworks(&scan_buf));
    try testing.expectEqual(@as(u32, 1), wifi.timeout_count);

    // Hardware reset recovery flushes stale RX, pulses reset_n, and restores `.ready`.
    const rst_before = rst.transitions;
    link.clearRx();
    link.queueRx("GARBAGE_STALE_FRAME");
    link.auto_ok_after_flush = true;
    try wifi.recoverFromTimeout();
    try testing.expect(link.flushed);
    try testing.expectEqual(comms.WifiState.ready, wifi.state);
    try testing.expectEqual(@as(u32, 1), wifi.reset_recoveries);
    try testing.expect(rst.transitions >= rst_before + 2);
}

test "Esp32C6.initInPlace and streaming scanNetworks handle fragmented multi-AP output" {
    var link = comms.bus.MockLinkTransport{};
    var pwr = comms.bus.MockGpioPin{};
    var rst = comms.bus.MockGpioPin{};
    var clk = comms.bus.MockClock{};

    var wifi: comms.Esp32C6 = undefined;
    wifi.initInPlace(.{
        .link = link.transport(),
        .pwr_en = pwr.pin(),
        .reset_n = rst.pin(),
        .clock = clk.clock(),
    });
    link.max_read_chunk = 4;
    link.queueRx("OK\r\nOK\r\nOK\r\n");
    try wifi.powerUp();

    link.clearRx();
    link.max_read_chunk = 7;
    link.queueRx(
        "+CWLAP:(3,\"AP_One\",-70,\"00:11:22:33:44:01\",1)\r\n" ++
            "+CWLAP:(6,\"AP_Strong\",-39,\"00:11:22:33:44:02\",6)\r\n" ++
            "+CWLAP:(0,\"AP_Weak\",-91,\"00:11:22:33:44:03\",11)\r\n" ++
            "OK\r\n",
    );
    var scan_buf: [2]comms.ScanEntry = undefined;
    const nets = try wifi.scanNetworks(&scan_buf);
    try testing.expectEqual(@as(usize, 2), nets.len);
    try testing.expectEqualStrings("AP_Strong", nets[0].ssid());
    try testing.expectEqualStrings("AP_One", nets[1].ssid());
}

const comms = @import("root.zig");
const testing = std.testing;
