//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1723: TLS 1.3 HelloRetryRequest (HRR + cookie + message_hash),
//! multi-round bidirectional KeyUpdate, and fragmented handshake/record edge-case tests.

const std = @import("std");
const tls = @import("fw_tls");
const asn1 = tls.asn1;
const cli = tls.client;
const crypto = tls.crypto;
const hs = tls.handshake;
const ks = tls.key_schedule;
const rec = tls.record;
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

/// Transport wrapper that drips at most `max_chunk` bytes per read/write to stress
/// partial record header / payload reassembly and framing boundaries.
const DripTransport = struct {
    inner: cli.Transport,
    max_chunk: usize,

    fn asTransport(self: *DripTransport) cli.Transport {
        return .{ .ctx = self, .read_fn = readFn, .write_fn = writeFn };
    }

    fn readFn(raw: *anyopaque, out: []u8) cli.TransportError!usize {
        const self: *DripTransport = @ptrCast(@alignCast(raw));
        const lim = @min(out.len, self.max_chunk);
        return self.inner.read(out[0..lim]);
    }

    fn writeFn(raw: *anyopaque, data: []const u8) cli.TransportError!usize {
        const self: *DripTransport = @ptrCast(@alignCast(raw));
        const lim = @min(data.len, self.max_chunk);
        return self.inner.write(data[0..lim]);
    }
};

test "RA8FW-1723: HelloRetryRequest with group switch (X25519 -> P-256), cookie, and PSK resumption" {
    var c_rng = crypto.DeterministicRng.init(@splat(0x51));
    var s_rng = crypto.DeterministicRng.init(@splat(0x52));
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
    const ca_der = try makeEdCert(&s_prov, 1, "HRR Root CA", "HRR Root CA", true, ca_pk, ca_sk, &ca_b);
    const srv_der = try makeEdCert(&s_prov, 2, "hrr.locked.cv", "HRR Root CA", false, srv_pk, ca_sk, &srv_b);
    var store: verify.TrustStore = .{};
    try store.addDer(ca_der);
    var cache: res.SessionCache = .{};
    defer cache.zeroizeAll();
    const srv_chain = [_][]const u8{srv_der};

    // 1. Full HRR handshake: client offers X25519 -> server sends HRR requiring P-256 + cookie -> succeeds & issues ticket.
    var ticket: res.SessionTicket = undefined;
    {
        var pipe: srv.LoopbackPipe(16384) = .{};
        var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
            .server_name = "hrr.locked.cv",
            .verify_mode = .required,
            .trust_store = &store,
            .now_unix = now,
            .preferred_group = .x25519,
        });
        defer client.deinit();
        var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
            .cert_chain_ders = &srv_chain,
            .signer = .{ .ed25519 = srv_sk },
            .require_group = .secp256r1,
            .hrr_cookie = "ra8-hrr-cookie-42",
            .session_cache = &cache,
            .now_unix = now,
        });
        defer server.deinit();

        try client.startHandshake(pipe.clientTransport());
        try server.sendHelloRetry(pipe.serverTransport());
        try client.processHelloRetry(pipe.clientTransport());
        try server.acceptClientHello(pipe.serverTransport());
        try client.completeHandshake(pipe.clientTransport());
        try server.finishHandshake(pipe.serverTransport());

        try std.testing.expect(client.received_hrr);
        try std.testing.expectEqual(hs.NamedGroup.secp256r1, client.selected_group);

        _ = try server.send(pipe.serverTransport(), "post-hrr-ok");
        var rx: [64]u8 = undefined;
        const n = try client.recv(pipe.clientTransport(), &rx);
        try std.testing.expectEqualStrings("post-hrr-ok", rx[0..n]);
        ticket = client.lastSessionTicket().?.*;
    }
    defer ticket.zeroize();

    // 2. HRR + PSK resumption combined (recomputes binder over message_hash || HRR || truncated CH2).
    {
        var pipe: srv.LoopbackPipe(16384) = .{};
        var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
            .server_name = "hrr.locked.cv",
            .verify_mode = .required,
            .trust_store = &store,
            .now_unix = now + 10,
            .preferred_group = .x25519,
            .resumption_ticket = &ticket,
        });
        defer client.deinit();
        var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
            .cert_chain_ders = &srv_chain,
            .signer = .{ .ed25519 = srv_sk },
            .require_group = .secp256r1,
            .hrr_cookie = "ra8-hrr-psk-cookie",
            .session_cache = &cache,
            .now_unix = now + 10,
        });
        defer server.deinit();

        try client.startHandshake(pipe.clientTransport());
        try server.sendHelloRetry(pipe.serverTransport());
        try client.processHelloRetry(pipe.clientTransport());
        try server.acceptClientHello(pipe.serverTransport());
        try client.completeHandshake(pipe.clientTransport());
        try server.finishHandshake(pipe.serverTransport());

        try std.testing.expect(client.received_hrr);
        try std.testing.expect(client.isResumed());
        try std.testing.expect(server.isResumed());
    }

    // 3. Double HRR MUST be rejected (RFC 8446 §4.1.4), and allow_hello_retry = false rejects HRR.
    {
        var pipe: srv.LoopbackPipe(16384) = .{};
        var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
            .server_name = "hrr.locked.cv",
            .verify_mode = .required,
            .trust_store = &store,
            .now_unix = now,
            .allow_hello_retry = false,
        });
        defer client.deinit();
        var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
            .cert_chain_ders = &srv_chain,
            .signer = .{ .ed25519 = srv_sk },
            .require_group = .secp256r1,
        });
        defer server.deinit();

        try client.startHandshake(pipe.clientTransport());
        try server.sendHelloRetry(pipe.serverTransport());
        try std.testing.expectError(cli.TlsError.HelloRetryNotSupported, client.processHelloRetry(pipe.clientTransport()));
    }
    {
        var pipe: srv.LoopbackPipe(16384) = .{};
        var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
            .server_name = "hrr.locked.cv",
            .verify_mode = .required,
            .trust_store = &store,
            .now_unix = now,
        });
        defer client.deinit();
        var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
            .cert_chain_ders = &srv_chain,
            .signer = .{ .ed25519 = srv_sk },
            .require_group = .secp256r1,
        });
        defer server.deinit();

        try client.startHandshake(pipe.clientTransport());
        try server.sendHelloRetry(pipe.serverTransport());
        try client.processHelloRetry(pipe.clientTransport());
        // Server illegally sends a SECOND HRR.
        try server.sendHelloRetry(pipe.serverTransport());
        try std.testing.expectError(cli.TlsError.UnexpectedMessage, client.completeHandshake(pipe.clientTransport()));
    }
}

test "RA8FW-1723: multi-round KeyUpdate, 1-byte drip transport, and fragmented KeyUpdate / records" {
    var c_rng = crypto.DeterministicRng.init(@splat(0x55));
    var s_rng = crypto.DeterministicRng.init(@splat(0x56));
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
    const ca_der = try makeEdCert(&s_prov, 1, "Frag CA", "Frag CA", true, ca_pk, ca_sk, &ca_b);
    const srv_der = try makeEdCert(&s_prov, 2, "frag.locked.cv", "Frag CA", false, srv_pk, ca_sk, &srv_b);
    var store: verify.TrustStore = .{};
    try store.addDer(ca_der);
    const srv_chain = [_][]const u8{srv_der};

    // 1-byte drip transport stresses every single header/body read boundary.
    var pipe: srv.LoopbackPipe(32768) = .{};
    var c_drip = DripTransport{ .inner = pipe.clientTransport(), .max_chunk = 1 };
    var s_drip = DripTransport{ .inner = pipe.serverTransport(), .max_chunk = 1 };

    var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
        .server_name = "frag.locked.cv",
        .verify_mode = .required,
        .trust_store = &store,
        .now_unix = now,
    });
    defer client.deinit();
    var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
        .cert_chain_ders = &srv_chain,
        .signer = .{ .ed25519 = srv_sk },
        .faults = .{ .coalesce_flight = false, .emit_middlebox_ccs = true },
    });
    defer server.deinit();

    try client.startHandshake(c_drip.asTransport());
    try server.acceptClientHello(s_drip.asTransport());
    try client.completeHandshake(c_drip.asTransport());
    try server.finishHandshake(s_drip.asTransport());

    // 5 alternating KeyUpdate ratchets (both update_requested=true and false, both directions).
    var rx: [64]u8 = undefined;
    for (0..5) |round| {
        const req = (round % 2) == 0;
        if (round % 2 == 0) {
            try client.initiateKeyUpdate(c_drip.asTransport(), req);
            _ = try client.send(c_drip.asTransport(), "c2s-ku");
            const n1 = try server.recv(s_drip.asTransport(), &rx);
            try std.testing.expectEqualStrings("c2s-ku", rx[0..n1]);
            _ = try server.send(s_drip.asTransport(), "s2c-ku");
            const n2 = try client.recv(c_drip.asTransport(), &rx);
            try std.testing.expectEqualStrings("s2c-ku", rx[0..n2]);
        } else {
            try server.initiateKeyUpdate(s_drip.asTransport(), req);
            _ = try server.send(s_drip.asTransport(), "s2c-ku2");
            const n1 = try client.recv(c_drip.asTransport(), &rx);
            try std.testing.expectEqualStrings("s2c-ku2", rx[0..n1]);
            _ = try client.send(c_drip.asTransport(), "c2s-ku2");
            const n2 = try server.recv(s_drip.asTransport(), &rx);
            try std.testing.expectEqualStrings("c2s-ku2", rx[0..n2]);
        }
    }

    // Fragmented post-handshake KeyUpdate split across 2 separate TLS records (2 bytes + 3 bytes).
    var ku_raw: [8]u8 = undefined;
    const ku_msg = try hs.buildKeyUpdate(false, &ku_raw);
    try std.testing.expectEqual(@as(usize, 5), ku_msg.len);
    var rec_buf: [128]u8 = undefined;
    const frag1 = try rec.sealRecord(&s_prov, &server.write_cipher, .handshake, ku_msg[0..2], &rec_buf);
    try pipe.serverTransport().writeAll(frag1);
    const frag2 = try rec.sealRecord(&s_prov, &server.write_cipher, .handshake, ku_msg[2..5], &rec_buf);
    try pipe.serverTransport().writeAll(frag2);
    // Ratchet server write keys to match the fragmented KeyUpdate we just emitted!
    const next_s = try ks.updateTrafficSecret(&s_prov, server.suite.?.hashAlg(), &server.key_schedule.?.server_app_secret);
    server.key_schedule.?.server_app_secret = next_s;
    server.write_cipher.setKeys(try ks.deriveTrafficKeys(&s_prov, server.suite.?, &server.key_schedule.?.server_app_secret));

    _ = try server.send(pipe.serverTransport(), "after-frag-ku");
    const nf = try client.recv(pipe.clientTransport(), &rx);
    try std.testing.expectEqualStrings("after-frag-ku", rx[0..nf]);

    // Invalid KeyUpdate request value (> 1) rejected.
    try std.testing.expectError(hs.HandshakeError.IllegalParameter, hs.parseKeyUpdate(&.{2}));

    // Post-handshake ChangeCipherSpec MUST be rejected (RFC 8446 §5).
    var ccs_buf: [16]u8 = undefined;
    const bad_ccs = try rec.writePlaintextRecord(.change_cipher_spec, rec.legacy_version_12, &.{1}, &ccs_buf);
    try pipe.serverTransport().writeAll(bad_ccs);
    try std.testing.expectError(cli.TlsError.UnexpectedMessage, client.recv(pipe.clientTransport(), &rx));
}

test "RA8FW-1723: record overflow and padded TLSCiphertext edge cases" {
    var prov = crypto.SoftwareProvider.init(null);
    var tk = ks.TrafficKeys{ .aead = .aes_128_gcm, .key_len = 16, .iv = @splat(0x22) };
    @memset(tk.key[0..16], 0x33);

    var rx: rec.RecordCipher = .{};
    rx.setKeys(tk);

    // Oversized ciphertext record (> 16384 + 256) rejected with RecordOverflow.
    const big_hdr = (rec.RecordHeader{
        .content_type = .application_data,
        .legacy_version = rec.legacy_version_12,
        .length = @intCast(rec.max_ciphertext_len + 1),
    }).encode();
    var big_payload: [rec.max_ciphertext_len + 1]u8 = @splat(0);
    var out_plain: [64]u8 = undefined;
    try std.testing.expectError(rec.RecordError.RecordOverflow, rec.openRecord(&prov, &rx, &big_hdr, &big_payload, &out_plain));

    // Zero-padded inner plaintext (64 trailing zero pad bytes) opens cleanly.
    const pt = "padded-app-data";
    const pad_len: usize = 64;
    const inner_len = pt.len + 1 + pad_len;
    var inner: [inner_len]u8 = @splat(0);
    @memcpy(inner[0..pt.len], pt);
    inner[pt.len] = @backingInt(rec.ContentType.application_data);

    const hdr = (rec.RecordHeader{
        .content_type = .application_data,
        .legacy_version = rec.legacy_version_12,
        .length = @intCast(inner_len + rec.aead_tag_len),
    }).encode();
    var ct_and_tag: [inner_len + rec.aead_tag_len]u8 = undefined;
    var tag: [16]u8 = undefined;
    try prov.aes128GcmEncrypt(tk.key[0..16].*, rec.computeNonce(tk.iv, 0), &hdr, &inner, ct_and_tag[0..inner_len], &tag);
    @memcpy(ct_and_tag[inner_len..], &tag);

    var plain_out: [256]u8 = undefined;
    const opened = try rec.openRecord(&prov, &rx, &hdr, &ct_and_tag, &plain_out);
    try std.testing.expectEqual(rec.ContentType.application_data, opened.content_type);
    try std.testing.expectEqualStrings(pt, opened.data);
}
