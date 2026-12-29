//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap OPDS / HTTPS TLS public-key (SPKI) and certificate SHA-256 pinning
//! hook for freestanding RA8 targets. Supports primary + backup rotation pins,
//! exact and single-label wildcard host patterns, and constant-time digest checks.

const std = @import("std");

pub const SHA256_LEN: usize = 32;
pub const MAX_PINS: usize = 16;
pub const MAX_HOST_PATTERN_LEN: usize = 96;

pub const PinKind = enum(u8) {
    spki_sha256 = 0,
    cert_der_sha256 = 1,
};

pub const PinError = error{
    PinStoreFull,
    InvalidHostPattern,
    HostNotPinned,
    PinMismatch,
};

pub const PinEntry = struct {
    host_pattern_buf: [MAX_HOST_PATTERN_LEN]u8 = @splat(0),
    host_pattern_len: u8 = 0,
    kind: PinKind = .spki_sha256,
    sha256: [SHA256_LEN]u8 = @splat(0),
    backup: bool = false,
    active: bool = false,

    pub fn hostPattern(self: *const PinEntry) []const u8 {
        return self.host_pattern_buf[0..self.host_pattern_len];
    }
};

/// Vtable hook injected into `Esp32C6` or `HttpClient` to verify peer TLS pins.
pub const TlsPinVerifier = struct {
    ptr: *anyopaque,
    verifyFn: *const fn (
        ptr: *anyopaque,
        host: []const u8,
        port: u16,
        kind: PinKind,
        presented_sha256: *const [SHA256_LEN]u8,
    ) PinError!void,

    pub fn verify(
        self: TlsPinVerifier,
        host: []const u8,
        port: u16,
        kind: PinKind,
        presented_sha256: *const [SHA256_LEN]u8,
    ) PinError!void {
        return self.verifyFn(self.ptr, host, port, kind, presented_sha256);
    }

    /// Hash raw DER bytes (SPKI or full leaf certificate) with SHA-256 and verify.
    pub fn verifyDer(
        self: TlsPinVerifier,
        host: []const u8,
        port: u16,
        kind: PinKind,
        der_bytes: []const u8,
    ) PinError!void {
        const digest = sha256Digest(der_bytes);
        return self.verify(host, port, kind, &digest);
    }
};

pub const PinStoreConfig = struct {
    /// When `true` (strict OPDS mode), any host without a registered pin is rejected.
    /// When `false`, hosts with registered pins are strictly checked and unpinned hosts pass.
    require_pin_for_all_hosts: bool = true,
};

/// Fixed-capacity zero-heap TLS pin registry (primary + backup pin rotation).
pub const PinStore = struct {
    cfg: PinStoreConfig = .{},
    entries: [MAX_PINS]PinEntry = @splat(.{}),
    count: usize = 0,
    verified_count: u32 = 0,
    rejected_count: u32 = 0,

    pub fn init(cfg: PinStoreConfig) PinStore {
        return .{ .cfg = cfg };
    }

    pub fn addPin(
        self: *PinStore,
        host_pattern: []const u8,
        kind: PinKind,
        sha256: [SHA256_LEN]u8,
        backup: bool,
    ) PinError!void {
        if (!isValidHostPattern(host_pattern)) return PinError.InvalidHostPattern;
        if (self.count >= MAX_PINS) return PinError.PinStoreFull;

        var entry = PinEntry{
            .kind = kind,
            .sha256 = sha256,
            .backup = backup,
            .active = true,
        };
        @memcpy(entry.host_pattern_buf[0..host_pattern.len], host_pattern);
        entry.host_pattern_len = @intCast(host_pattern.len);
        self.entries[self.count] = entry;
        self.count += 1;
    }

    /// Convenience helper: compute SHA-256 of DER SPKI or cert bytes and register it.
    pub fn addDerPin(
        self: *PinStore,
        host_pattern: []const u8,
        kind: PinKind,
        der_bytes: []const u8,
        backup: bool,
    ) PinError!void {
        return self.addPin(host_pattern, kind, sha256Digest(der_bytes), backup);
    }

    pub fn clearHost(self: *PinStore, host_pattern: []const u8) usize {
        var removed: usize = 0;
        var dst: usize = 0;
        for (self.entries[0..self.count]) |entry| {
            if (entry.active and std.ascii.eqlIgnoreCase(entry.hostPattern(), host_pattern)) {
                removed += 1;
                continue;
            }
            self.entries[dst] = entry;
            dst += 1;
        }
        for (self.entries[dst..self.count]) |*slot| {
            slot.* = .{};
        }
        self.count = dst;
        return removed;
    }

    pub fn hasPinForHost(self: *const PinStore, host: []const u8) bool {
        const clean_host = stripPort(host);
        for (self.entries[0..self.count]) |*entry| {
            if (entry.active and hostMatchesPattern(clean_host, entry.hostPattern())) return true;
        }
        return false;
    }

    pub fn verifyDigest(
        self: *PinStore,
        host: []const u8,
        kind: PinKind,
        presented_sha256: *const [SHA256_LEN]u8,
    ) PinError!void {
        const clean_host = stripPort(host);
        if (clean_host.len == 0) {
            self.rejected_count += 1;
            return PinError.InvalidHostPattern;
        }

        var host_had_pin = false;
        var matched = false;
        for (self.entries[0..self.count]) |*entry| {
            if (!entry.active) continue;
            if (!hostMatchesPattern(clean_host, entry.hostPattern())) continue;
            host_had_pin = true;
            if (entry.kind == kind and std.crypto.timing_safe.eql([SHA256_LEN]u8, entry.sha256, presented_sha256.*)) {
                matched = true;
            }
        }

        if (matched) {
            self.verified_count += 1;
            return;
        }
        if (!host_had_pin) {
            if (!self.cfg.require_pin_for_all_hosts) {
                self.verified_count += 1;
                return;
            }
            self.rejected_count += 1;
            return PinError.HostNotPinned;
        }
        self.rejected_count += 1;
        return PinError.PinMismatch;
    }

    pub fn verifier(self: *PinStore) TlsPinVerifier {
        return .{
            .ptr = @ptrCast(self),
            .verifyFn = verifyThunk,
        };
    }

    fn verifyThunk(
        raw: *anyopaque,
        host: []const u8,
        _: u16,
        kind: PinKind,
        presented_sha256: *const [SHA256_LEN]u8,
    ) PinError!void {
        const self: *PinStore = @ptrCast(@alignCast(raw));
        return self.verifyDigest(host, kind, presented_sha256);
    }
};

pub fn sha256Digest(data: []const u8) [SHA256_LEN]u8 {
    var digest: [SHA256_LEN]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(data, &digest, .{});
    return digest;
}

/// Match `host` against an exact hostname or a single-label wildcard `*.example.org`.
/// Per RFC 6125, `*.example.org` matches `opds.example.org` but NOT `example.org`
/// and NOT `a.b.example.org`.
pub fn hostMatchesPattern(host: []const u8, pattern: []const u8) bool {
    if (host.len == 0 or pattern.len == 0) return false;
    if (std.mem.startsWith(u8, pattern, "*.")) {
        const suffix = pattern[1..]; // includes leading '.'
        if (host.len <= suffix.len) return false;
        const prefix_len = host.len - suffix.len;
        const label = host[0..prefix_len];
        if (label.len == 0 or std.mem.indexOfScalar(u8, label, '.') != null) return false;
        return std.ascii.eqlIgnoreCase(host[prefix_len..], suffix);
    }
    return std.ascii.eqlIgnoreCase(host, pattern);
}

fn stripPort(host: []const u8) []const u8 {
    if (std.mem.indexOfScalar(u8, host, ':')) |colon| {
        return host[0..colon];
    }
    return host;
}

fn isValidHostPattern(pattern: []const u8) bool {
    if (pattern.len == 0 or pattern.len > MAX_HOST_PATTERN_LEN) return false;
    const body = if (std.mem.startsWith(u8, pattern, "*.")) pattern[2..] else pattern;
    if (body.len == 0 or body[0] == '.' or body[body.len - 1] == '.') return false;
    // Wildcards must cover at least two labels (reject `*.com`).
    if (std.mem.startsWith(u8, pattern, "*.") and std.mem.indexOfScalar(u8, body, '.') == null) {
        return false;
    }
    var prev_dot = false;
    for (body) |ch| {
        if (ch == '.') {
            if (prev_dot) return false;
            prev_dot = true;
            continue;
        }
        prev_dot = false;
        const ok = std.ascii.isAlphanumeric(ch) or ch == '-';
        if (!ok) return false;
    }
    return true;
}

test "PinStore enforces primary and backup rotation pins with wildcard host matching" {
    var store = comms.PinStore.init(.{ .require_pin_for_all_hosts = true });
    const primary_spki = "OPDS-PRIMARY-SPKI-DER-2026";
    const backup_spki = "OPDS-BACKUP-SPKI-DER-2027";
    const evil_spki = "MITM-FORGED-SPKI-DER";

    try store.addDerPin("*.opds.example.org", .spki_sha256, primary_spki, false);
    try store.addDerPin("*.opds.example.org", .spki_sha256, backup_spki, true);
    try store.addDerPin("sync.example.org", .cert_der_sha256, "SYNC-LEAF-CERT", false);

    // RFC 6125 single-label wildcard matching checks.
    try testing.expect(comms.tls_pin.hostMatchesPattern("books.opds.example.org", "*.opds.example.org"));
    try testing.expect(comms.tls_pin.hostMatchesPattern("BOOKS.OPDS.EXAMPLE.ORG", "*.opds.example.org"));
    try testing.expect(!comms.tls_pin.hostMatchesPattern("opds.example.org", "*.opds.example.org"));
    try testing.expect(!comms.tls_pin.hostMatchesPattern("a.b.opds.example.org", "*.opds.example.org"));

    const v = store.verifier();
    try v.verifyDer("books.opds.example.org:443", 443, .spki_sha256, primary_spki);
    try v.verifyDer("books.opds.example.org", 443, .spki_sha256, backup_spki);
    try v.verifyDer("sync.example.org", 443, .cert_der_sha256, "SYNC-LEAF-CERT");

    // Wrong digest or wrong pin kind must fail closed.
    try testing.expectError(comms.PinError.PinMismatch, v.verifyDer("books.opds.example.org", 443, .spki_sha256, evil_spki));
    try testing.expectError(comms.PinError.PinMismatch, v.verifyDer("sync.example.org", 443, .spki_sha256, "SYNC-LEAF-CERT"));

    // Unpinned host fails closed in strict mode.
    try testing.expectError(comms.PinError.HostNotPinned, v.verifyDer("unknown.example.net", 443, .spki_sha256, primary_spki));
    try testing.expectEqual(@as(u32, 3), store.verified_count);
    try testing.expectEqual(@as(u32, 3), store.rejected_count);

    // Invalid wildcard patterns rejected.
    try testing.expectError(comms.PinError.InvalidHostPattern, store.addDerPin("*.com", .spki_sha256, primary_spki, false));
    try testing.expectError(comms.PinError.InvalidHostPattern, store.addDerPin("bad..host.org", .spki_sha256, primary_spki, false));

    // Clear host removes both primary and backup entries cleanly.
    try testing.expectEqual(@as(usize, 2), store.clearHost("*.opds.example.org"));
    try testing.expect(!store.hasPinForHost("books.opds.example.org"));
}

test "PinStore permissive mode allows unpinned hosts while still strictly blocking pinned host mismatch" {
    var store = comms.PinStore.init(.{ .require_pin_for_all_hosts = false });
    try store.addDerPin("opds.example.org", .spki_sha256, "PINNED-KEY", false);

    const v = store.verifier();
    try v.verifyDer("public.example.net", 443, .spki_sha256, "ANY-KEY");
    try v.verifyDer("opds.example.org", 443, .spki_sha256, "PINNED-KEY");
    try testing.expectError(comms.PinError.PinMismatch, v.verifyDer("opds.example.org", 443, .spki_sha256, "ROGUE-KEY"));
}

test "Esp32C6 openPinnedTlsSocket and HttpClient enforce OPDS TLS pin and fault on mismatch" {
    var link = comms.bus.MockLinkTransport{ .max_read_chunk = 4 };
    var pwr = comms.bus.MockGpioPin{};
    var rst = comms.bus.MockGpioPin{};
    var clk = comms.bus.MockClock{};

    link.queueRx("OK\r\nOK\r\nOK\r\n"); // powerUp (3 cmds)
    link.queueRx("OK\r\n"); // connect
    link.queueRx("OK\r\nOK\r\n"); // openPinnedTlsSocket (good pin: CIPSSLCCONF + CIPSTART)
    link.queueRx("OK\r\n"); // closeTlsSocket
    link.queueRx("OK\r\nOK\r\nOK\r\n"); // openPinnedTlsSocket (bad pin -> CIPSSLCCONF + CIPSTART + CIPCLOSE)

    var wifi = comms.Esp32C6.init(.{
        .link = link.transport(),
        .pwr_en = pwr.pin(),
        .reset_n = rst.pin(),
        .clock = clk.clock(),
    });
    var store = comms.PinStore.init(.{ .require_pin_for_all_hosts = true });
    const good_digest = comms.tls_pin.sha256Digest("OPDS-CERT-2026");
    const bad_digest = comms.tls_pin.sha256Digest("MITM-CERT-2026");
    try store.addPin("opds.example.org", .spki_sha256, good_digest, false);
    wifi.setTlsPinVerifier(store.verifier());

    try wifi.powerUp();
    try wifi.connect("LibraryWiFi", "SecretPass2026!", .wpa2_wpa3_psk);

    // Matching pin succeeds -> tls_open.
    try wifi.openPinnedTlsSocket("opds.example.org", 443, true, .spki_sha256, &good_digest);
    try testing.expectEqual(comms.SocketState.tls_open, wifi.socket_state);
    try wifi.closeTlsSocket();

    // Mismatched pin immediately closes socket, faults socket_state, and returns TlsPinMismatch!
    try testing.expectError(
        comms.WifiError.TlsPinMismatch,
        wifi.openPinnedTlsSocket("opds.example.org", 443, true, .spki_sha256, &bad_digest),
    );
    try testing.expectEqual(comms.SocketState.faulted, wifi.socket_state);

    // HttpClient pin verifier hook also fails closed and marks connection non-reusable.
    var http = comms.HttpClient.init(wifi.asHttpTransport());
    http.setPinVerifier(store.verifier());
    try http.verifyPeerPin("opds.example.org", 443, .spki_sha256, &good_digest);
    try testing.expect(http.canReuseConnection());
    try testing.expectError(comms.HttpError.TlsPinRejected, http.verifyPeerPin("opds.example.org", 443, .spki_sha256, &bad_digest));
    try testing.expect(!http.canReuseConnection());
}

const comms = @import("root.zig");
const testing = std.testing;
