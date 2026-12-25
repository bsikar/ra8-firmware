//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const testing = std.testing;
const comms = @import("fw_drv_comms");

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
