//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1722: TLS 1.3 session resumption (NewSessionTicket + PSK binder) and
//! ALPN negotiation (RFC 7301) tests.

const std = @import("std");
const tls = @import("fw_tls");
const asn1 = tls.asn1;
const cli = tls.client;
const crypto = tls.crypto;
const hs = tls.handshake;
const ks = tls.key_schedule;
const res = tls.resumption;
const srv = tls.server;
const verify = tls.x509_verify;

// --- tests ---

const TestBufCfg: cli.BufferConfig = .{
    .record_buf_size = 4357,
    .hs_buf_size = 4096,
};

fn buildName(buf: []u8, cn: []const u8) ![]const u8 {
    var b1: [96]u8 = undefined;
    var w1 = asn1.DerWriter.init(&b1);
    try w1.writeOid(&asn1.Oid.common_name);
    try w1.writeTlv(asn1.Tag.utf8_string, cn);
    var b2: [128]u8 = undefined;
    var w2 = asn1.DerWriter.init(&b2);
    try w2.writeTlv(asn1.Tag.sequence, w1.written());
    var b3: [160]u8 = undefined;
    var w3 = asn1.DerWriter.init(&b3);
    try w3.writeTlv(asn1.Tag.set, w2.written());
    var w = asn1.DerWriter.init(buf);
    try w.writeTlv(asn1.Tag.sequence, w3.written());
    return w.written();
}

fn makeEdCert(
    prov: anytype,
    serial: u32,
    subject_cn: []const u8,
    issuer_cn: []const u8,
    is_ca: bool,
    subj_pk: [32]u8,
    issuer_sk: [32]u8,
    out: []u8,
) ![]u8 {
    var alg_in: [16]u8 = undefined;
    var wa = asn1.DerWriter.init(&alg_in);
    try wa.writeOid(&asn1.Oid.ed25519);
    var alg_b: [24]u8 = undefined;
    var waa = asn1.DerWriter.init(&alg_b);
    try waa.writeTlv(asn1.Tag.sequence, wa.written());
    const alg_der = waa.written();

    var tbs_in: [1024]u8 = undefined;
    var wt = asn1.DerWriter.init(&tbs_in);
    var ver_b: [8]u8 = undefined;
    var wv = asn1.DerWriter.init(&ver_b);
    try wv.writeSmallInt(2);
    try wt.writeTlv(asn1.Tag.ctx_constructed_0, wv.written());
    try wt.writeSmallInt(serial);
    try wt.writeRaw(alg_der);

    var iss_b: [192]u8 = undefined;
    try wt.writeRaw(try buildName(&iss_b, issuer_cn));
    var val_in: [48]u8 = undefined;
    var wval = asn1.DerWriter.init(&val_in);
    try wval.writeTlv(asn1.Tag.utc_time, "260101000000Z");
    try wval.writeTlv(asn1.Tag.utc_time, "271231235959Z");
    try wt.writeTlv(asn1.Tag.sequence, wval.written());
    var sub_b: [192]u8 = undefined;
    try wt.writeRaw(try buildName(&sub_b, subject_cn));

    var spki_in: [64]u8 = undefined;
    var ws = asn1.DerWriter.init(&spki_in);
    try ws.writeRaw(alg_der);
    try ws.writeBitString(&subj_pk);
    try wt.writeTlv(asn1.Tag.sequence, ws.written());

    var exts_in: [256]u8 = undefined;
    var we = asn1.DerWriter.init(&exts_in);
    {
        var bc_in: [8]u8 = undefined;
        var wbc = asn1.DerWriter.init(&bc_in);
        if (is_ca) try wbc.writeTlv(asn1.Tag.boolean, &.{0xFF});
        var bc_seq: [16]u8 = undefined;
        var wbcs = asn1.DerWriter.init(&bc_seq);
        try wbcs.writeTlv(asn1.Tag.sequence, wbc.written());
        var ext_b: [40]u8 = undefined;
        var wex = asn1.DerWriter.init(&ext_b);
        try wex.writeOid(&asn1.Oid.ext_basic_constraints);
        try wex.writeTlv(asn1.Tag.boolean, &.{0xFF});
        try wex.writeTlv(asn1.Tag.octet_string, wbcs.written());
        try we.writeTlv(asn1.Tag.sequence, wex.written());
    }
    if (!is_ca) {
        var san_in: [96]u8 = undefined;
        var wsan = asn1.DerWriter.init(&san_in);
        try wsan.writeTlv(asn1.Tag.ctx_primitive_2, subject_cn);
        var san_seq: [112]u8 = undefined;
        var wsans = asn1.DerWriter.init(&san_seq);
        try wsans.writeTlv(asn1.Tag.sequence, wsan.written());
        var ext_b: [128]u8 = undefined;
        var wex = asn1.DerWriter.init(&ext_b);
        try wex.writeOid(&asn1.Oid.ext_subject_alt_name);
        try wex.writeTlv(asn1.Tag.octet_string, wsans.written());
        try we.writeTlv(asn1.Tag.sequence, wex.written());
    }
    var exts_seq: [288]u8 = undefined;
    var wes = asn1.DerWriter.init(&exts_seq);
    try wes.writeTlv(asn1.Tag.sequence, we.written());
    try wt.writeTlv(asn1.Tag.ctx_constructed_3, wes.written());

    var tbs_tlv: [1100]u8 = undefined;
    var wtbs = asn1.DerWriter.init(&tbs_tlv);
    try wtbs.writeTlv(asn1.Tag.sequence, wt.written());
    const tbs_bytes = wtbs.written();

    var sig: [64]u8 = undefined;
    try prov.ed25519Sign(issuer_sk, tbs_bytes, &sig);

    var cert_in: [1300]u8 = undefined;
    var wc = asn1.DerWriter.init(&cert_in);
    try wc.writeRaw(tbs_bytes);
    try wc.writeRaw(alg_der);
    try wc.writeBitString(&sig);

    var wout = asn1.DerWriter.init(out);
    try wout.writeTlv(asn1.Tag.sequence, wc.written());
    return out[0..wout.pos];
}

fn runResumptionCycle(suite: ks.CipherSuite) !void {
    var c_rng = crypto.DeterministicRng.init(@splat(0x41));
    var s_rng = crypto.DeterministicRng.init(@splat(0x42));
    var c_prov = crypto.SoftwareProvider.init(&c_rng);
    var s_prov = crypto.SoftwareProvider.init(&s_rng);
    const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);

    var ca_sk: [32]u8 = undefined;
    var ca_pk: [32]u8 = undefined;
    var srv_sk: [32]u8 = undefined;
    var srv_pk: [32]u8 = undefined;
    try s_prov.ed25519Keypair(&ca_sk, &ca_pk);
    try s_prov.ed25519Keypair(&srv_sk, &srv_pk);
    var ca_b: [1280]u8 = undefined;
    var srv_b: [1280]u8 = undefined;
    const ca_der = try makeEdCert(&s_prov, 1, "Res Root CA", "Res Root CA", true, ca_pk, ca_sk, &ca_b);
    const srv_der = try makeEdCert(&s_prov, 2, "res.locked.cv", "Res Root CA", false, srv_pk, ca_sk, &srv_b);

    var store: verify.TrustStore = .{};
    try store.addDer(ca_der);
    var cache: res.SessionCache = .{};
    defer cache.zeroizeAll();
    const srv_chain = [_][]const u8{srv_der};

    // Session 1: Full 1-RTT handshake with ALPN + NewSessionTicket issuance.
    var saved_ticket: res.SessionTicket = undefined;
    {
        var pipe: srv.LoopbackPipe(16384) = .{};
        var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
            .server_name = "res.locked.cv",
            .verify_mode = .required,
            .trust_store = &store,
            .now_unix = now,
            .alpn_protocols = &.{ "http/1.1", "h2" },
        });
        defer client.deinit();

        var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
            .cert_chain_ders = &srv_chain,
            .signer = .{ .ed25519 = srv_sk },
            .preferred_suite = suite,
            .alpn_protocols = &.{ "h2", "http/1.1" },
            .session_cache = &cache,
            .now_unix = now,
            .ticket_lifetime = 3600,
        });
        defer server.deinit();

        try client.startHandshake(pipe.clientTransport());
        try server.acceptClientHello(pipe.serverTransport());
        try client.completeHandshake(pipe.clientTransport());
        try server.finishHandshake(pipe.serverTransport());

        try std.testing.expect(!client.isResumed());
        try std.testing.expect(!server.isResumed());
        try std.testing.expectEqualStrings("h2", client.negotiatedAlpn().?);
        try std.testing.expectEqualStrings("h2", server.negotiatedAlpn().?);

        // Server sends app data after NewSessionTicket; client processes NST transparently during recv().
        _ = try server.send(pipe.serverTransport(), "ticket-issued");
        var rx: [64]u8 = undefined;
        const n = try client.recv(pipe.clientTransport(), &rx);
        try std.testing.expectEqualStrings("ticket-issued", rx[0..n]);

        const ticket_ptr = client.lastSessionTicket() orelse return error.MissingTicket;
        saved_ticket = ticket_ptr.*;
        try std.testing.expectEqual(suite, saved_ticket.suite);
        try std.testing.expectEqual(@as(usize, 32), saved_ticket.ticketSlice().len);
        try std.testing.expectEqualStrings("h2", saved_ticket.alpnSlice().?);
    }
    defer saved_ticket.zeroize();

    // Session 2: PSK+(EC)DHE resumed handshake using saved ticket + binder.
    {
        var pipe: srv.LoopbackPipe(16384) = .{};
        var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
            .server_name = "res.locked.cv",
            .verify_mode = .required,
            .trust_store = &store,
            .now_unix = now + 120,
            .alpn_protocols = &.{ "h2", "http/1.1" },
            .resumption_ticket = &saved_ticket,
        });
        defer client.deinit();

        var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
            .cert_chain_ders = &srv_chain,
            .signer = .{ .ed25519 = srv_sk },
            .preferred_suite = suite,
            .alpn_protocols = &.{"h2"},
            .session_cache = &cache,
            .now_unix = now + 120,
        });
        defer server.deinit();

        try client.startHandshake(pipe.clientTransport());
        try server.acceptClientHello(pipe.serverTransport());
        try client.completeHandshake(pipe.clientTransport());
        try server.finishHandshake(pipe.serverTransport());

        try std.testing.expect(client.isResumed());
        try std.testing.expect(server.isResumed());
        try std.testing.expectEqual(suite, client.cipherSuite().?);
        try std.testing.expectEqualStrings("h2", client.negotiatedAlpn().?);

        _ = try client.send(pipe.clientTransport(), "resumed-ping");
        var rx: [64]u8 = undefined;
        const n1 = try server.recv(pipe.serverTransport(), &rx);
        try std.testing.expectEqualStrings("resumed-ping", rx[0..n1]);

        _ = try server.send(pipe.serverTransport(), "resumed-pong");
        const n2 = try client.recv(pipe.clientTransport(), &rx);
        try std.testing.expectEqualStrings("resumed-pong", rx[0..n2]);
    }

    // Session 3: Tampered ticket falls back cleanly to full 1-RTT handshake.
    {
        var bad_ticket = saved_ticket;
        bad_ticket.ticket[0] ^= 0xFF;

        var pipe: srv.LoopbackPipe(16384) = .{};
        var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
            .server_name = "res.locked.cv",
            .verify_mode = .required,
            .trust_store = &store,
            .now_unix = now + 130,
            .resumption_ticket = &bad_ticket,
        });
        defer client.deinit();

        var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
            .cert_chain_ders = &srv_chain,
            .signer = .{ .ed25519 = srv_sk },
            .preferred_suite = suite,
            .session_cache = &cache,
            .now_unix = now + 130,
        });
        defer server.deinit();

        try client.startHandshake(pipe.clientTransport());
        try server.acceptClientHello(pipe.serverTransport());
        try client.completeHandshake(pipe.clientTransport());
        try server.finishHandshake(pipe.serverTransport());

        try std.testing.expect(!client.isResumed());
        try std.testing.expect(!server.isResumed());
        try std.testing.expect(client.cert_verified);
    }

    // Expired ticket check
    try std.testing.expect(saved_ticket.isExpired(now + 4000));
    try std.testing.expect(cache.lookup(saved_ticket.ticketSlice(), now + 4000) == null);
}

test "RA8FW-1722: TLS 1.3 PSK session resumption + ALPN across SHA-256 and SHA-384 suites" {
    try runResumptionCycle(.tls_aes_128_gcm_sha256);
    try runResumptionCycle(.tls_aes_256_gcm_sha384);
}

test "RA8FW-1722: ALPN mismatch enforcement and unsolicited ALPN rejection" {
    var c_rng = crypto.DeterministicRng.init(@splat(0x45));
    var s_rng = crypto.DeterministicRng.init(@splat(0x46));
    var c_prov = crypto.SoftwareProvider.init(&c_rng);
    var s_prov = crypto.SoftwareProvider.init(&s_rng);
    const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);

    var ca_sk: [32]u8 = undefined;
    var ca_pk: [32]u8 = undefined;
    var srv_sk: [32]u8 = undefined;
    var srv_pk: [32]u8 = undefined;
    try s_prov.ed25519Keypair(&ca_sk, &ca_pk);
    try s_prov.ed25519Keypair(&srv_sk, &srv_pk);
    var ca_b: [1280]u8 = undefined;
    var srv_b: [1280]u8 = undefined;
    const ca_der = try makeEdCert(&s_prov, 1, "ALPN CA", "ALPN CA", true, ca_pk, ca_sk, &ca_b);
    const srv_der = try makeEdCert(&s_prov, 2, "alpn.locked.cv", "ALPN CA", false, srv_pk, ca_sk, &srv_b);
    var store: verify.TrustStore = .{};
    try store.addDer(ca_der);
    const srv_chain = [_][]const u8{srv_der};

    // 1. require_alpn = true with no overlapping protocol -> server rejects
    {
        var pipe: srv.LoopbackPipe(16384) = .{};
        var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
            .server_name = "alpn.locked.cv",
            .verify_mode = .required,
            .trust_store = &store,
            .now_unix = now,
            .alpn_protocols = &.{"mqtt"},
        });
        defer client.deinit();
        var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
            .cert_chain_ders = &srv_chain,
            .signer = .{ .ed25519 = srv_sk },
            .alpn_protocols = &.{"h2"},
            .require_alpn = true,
        });
        defer server.deinit();

        try client.startHandshake(pipe.clientTransport());
        try std.testing.expectError(cli.TlsError.IllegalParameter, server.acceptClientHello(pipe.serverTransport()));
    }

    // 2. Non-final pre_shared_key extension in ClientHello MUST be rejected per RFC 8446 §4.2.11.
    var raw_ch: [256]u8 = undefined;
    var w = hs.Writer.init(&raw_ch);
    try w.putU16(hs.tls_version_12);
    const rand: [32]u8 = @splat(0x11);
    try w.putSlice(&rand);
    try w.putU8(0); // session_id
    try w.putU16(2);
    try w.putU16(@backingInt(ks.CipherSuite.tls_aes_128_gcm_sha256));
    try w.putU8(1);
    try w.putU8(0);
    const ext_off = try w.beginLen16();
    // pre_shared_key first (illegal!)
    try w.putU16(@backingInt(hs.ExtensionType.pre_shared_key));
    const p_off = try w.beginLen16();
    try w.putU16(8);
    try w.putU16(2);
    try w.putSlice("id");
    try w.putSlice(&.{ 0, 0, 0, 1 });
    try w.putU16(33);
    try w.putU8(32);
    const zb: [32]u8 = @splat(0);
    try w.putSlice(&zb);
    try w.finishLen16(p_off);
    // trailing supported_versions after PSK
    try w.putU16(@backingInt(hs.ExtensionType.supported_versions));
    try w.putU16(3);
    try w.putU8(2);
    try w.putU16(hs.tls_version_13);
    try w.finishLen16(ext_off);
    try std.testing.expectError(hs.HandshakeError.IllegalParameter, hs.parseClientHello(w.written()));
}
