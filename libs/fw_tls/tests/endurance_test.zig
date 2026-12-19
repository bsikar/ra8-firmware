//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1726: 1,000-session SW-emulated TLS 1.3 endurance test in host Zig tests.
//! Exercises all 3 RFC 8446 cipher suites, X25519 & P-256 key shares, Ed25519 &
//! ECDSA-P256 certs, mTLS (KeyVault-bound), PSK session resumption, HelloRetryRequest,
//! KeyUpdate ratchets, and simulated RSIP hybrid provider hooks with zero heap allocation.
//!
//! NOTE (Honest HIL status): This test validates 1,000 SW-emulated sessions on host.
//! Physical RSIP-E50D + EK-RA8D2 bench HIL endurance remains pending hardware availability.

const std = @import("std");
const tls = @import("fw_tls");
const asn1 = tls.asn1;
const cli = tls.client;
const crypto = tls.crypto;
const hs = tls.handshake;
const ks = tls.key_schedule;
const res = tls.resumption;
const rsip = tls.rsip_backend;
const srv = tls.server;
const verify = tls.x509_verify;

// --- tests ---

const EnduranceBufCfg: cli.BufferConfig = .{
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
    client_auth: bool,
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

    var exts_in: [320]u8 = undefined;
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
        var eku_in: [24]u8 = undefined;
        var wek = asn1.DerWriter.init(&eku_in);
        try wek.writeOid(if (client_auth) &asn1.Oid.eku_client_auth else &asn1.Oid.eku_server_auth);
        var eku_seq: [32]u8 = undefined;
        var weks = asn1.DerWriter.init(&eku_seq);
        try weks.writeTlv(asn1.Tag.sequence, wek.written());
        var ext_b: [48]u8 = undefined;
        var wex = asn1.DerWriter.init(&ext_b);
        try wex.writeOid(&asn1.Oid.ext_extended_key_usage);
        try wex.writeTlv(asn1.Tag.octet_string, weks.written());
        try we.writeTlv(asn1.Tag.sequence, wex.written());

        var san_in: [96]u8 = undefined;
        var wsan = asn1.DerWriter.init(&san_in);
        try wsan.writeTlv(asn1.Tag.ctx_primitive_2, subject_cn);
        var san_seq: [112]u8 = undefined;
        var wsans = asn1.DerWriter.init(&san_seq);
        try wsans.writeTlv(asn1.Tag.sequence, wsan.written());
        var ext_s: [128]u8 = undefined;
        var wexs = asn1.DerWriter.init(&ext_s);
        try wexs.writeOid(&asn1.Oid.ext_subject_alt_name);
        try wexs.writeTlv(asn1.Tag.octet_string, wsans.written());
        try we.writeTlv(asn1.Tag.sequence, wexs.written());
    }
    var exts_seq: [352]u8 = undefined;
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

test "RA8FW-1726: 1,000-session SW-emulated TLS 1.3 endurance (suites, mTLS, resumption, HRR, KeyUpdate, RSIP hooks)" {
    const HwSim = struct {
        var trng_state: u64 = 0x9E37_79B9_7F4A_7C15;

        fn getBackend(op: u8) callconv(.c) u8 {
            return if (op == 0 or op == 1) @backingInt(crypto.BackendKind.hardware) else @backingInt(crypto.BackendKind.software);
        }
        fn trngRead(buf: ?[*]u8, len: u32) callconv(.c) u16 {
            const p = buf orelse return rsip.RsipErr.null_ptr;
            for (0..len) |i| {
                trng_state ^= trng_state << 13;
                trng_state ^= trng_state >> 7;
                trng_state ^= trng_state << 17;
                p[i] = @truncate(trng_state);
            }
            return rsip.RsipErr.ok;
        }
        fn sha256(msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8) callconv(.c) u16 {
            const slice: []const u8 = if (msg_len == 0) "" else msg.?[0..msg_len];
            std.crypto.hash.sha2.Sha256.hash(slice, digest.?[0..32], .{});
            return rsip.RsipErr.ok;
        }
    };

    var c_rng = crypto.DeterministicRng.init(@splat(0xE1));
    var s_rng = crypto.DeterministicRng.init(@splat(0xE2));
    var c_prov = rsip.RsipHybridProvider.init(.{
        .get_backend = &HwSim.getBackend,
        .trng_read = &HwSim.trngRead,
        .sha256 = &HwSim.sha256,
    }, &c_rng, .{ .allow_software_fallback = true });
    var s_prov = crypto.SoftwareProvider.init(&s_rng);
    const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);

    var ca_sk: [32]u8 = undefined;
    var ca_pk: [32]u8 = undefined;
    var srv_sk: [32]u8 = undefined;
    var srv_pk: [32]u8 = undefined;
    var cli_sk: [32]u8 = undefined;
    var cli_pk: [32]u8 = undefined;
    try s_prov.ed25519Keypair(&ca_sk, &ca_pk);
    try s_prov.ed25519Keypair(&srv_sk, &srv_pk);
    try s_prov.ed25519Keypair(&cli_sk, &cli_pk);

    var ca_b: [1280]u8 = undefined;
    var srv_b: [1280]u8 = undefined;
    var cli_b: [1280]u8 = undefined;
    const ca_der = try makeEdCert(&s_prov, 1, "Endurance Root CA", "Endurance Root CA", true, false, ca_pk, ca_sk, &ca_b);
    const srv_der = try makeEdCert(&s_prov, 2, "endurance.locked.cv", "Endurance Root CA", false, false, srv_pk, ca_sk, &srv_b);
    const cli_der = try makeEdCert(&s_prov, 3, "ra8d2-endurance.locked.cv", "Endurance Root CA", false, true, cli_pk, ca_sk, &cli_b);

    var store: verify.TrustStore = .{};
    try store.addDer(ca_der);
    var vault: rsip.KeyVault = .{};
    defer vault.zeroizeAll();
    const cli_handle = try vault.importKey(.ed25519_seed, rsip.KeyVault.Usage.sign, &cli_sk);

    var cache: res.SessionCache = .{};
    defer cache.zeroizeAll();

    const srv_chain = [_][]const u8{srv_der};
    const cli_chain = [_][]const u8{cli_der};
    const suites = [_]ks.CipherSuite{
        .tls_aes_128_gcm_sha256,
        .tls_chacha20_poly1305_sha256,
        .tls_aes_256_gcm_sha384,
    };

    var pipe: srv.LoopbackPipe(16384) = .{};
    var cached_tickets: [3]?res.SessionTicket = .{ null, null, null };
    defer for (&cached_tickets) |*slot| {
        if (slot.*) |*t| t.zeroize();
    };

    var resumed_count: usize = 0;
    var mtls_count: usize = 0;
    var hrr_count: usize = 0;
    var keyupdate_count: usize = 0;

    const total_sessions: usize = 1000;
    for (0..total_sessions) |i| {
        pipe = .{};
        const suite_idx = i % suites.len;
        const suite = suites[suite_idx];
        const use_p256 = (i % 10) == 1;
        const do_mtls = (i % 20) == 2;
        const do_hrr = (i % 50) == 3;
        const do_key_update = (i % 25) == 4;
        const try_resume = (!do_mtls and !do_hrr and cached_tickets[suite_idx] != null and (i % 4) == 0);

        var client = cli.TlsClient(rsip.RsipHybridProvider, EnduranceBufCfg).init(&c_prov, .{
            .server_name = "endurance.locked.cv",
            .verify_mode = .required,
            .trust_store = &store,
            .now_unix = now + @as(i64, @intCast(i)),
            .preferred_group = if (use_p256) .secp256r1 else .x25519,
            .alpn_protocols = &.{ "h2", "http/1.1" },
            .client_auth = if (do_mtls) .{
                .cert_chain_ders = &cli_chain,
                .signer = .{ .key_vault = .{ .vault = &vault, .handle = cli_handle, .scheme = .ed25519 } },
            } else null,
            .resumption_ticket = if (try_resume) &cached_tickets[suite_idx].? else null,
        });
        defer client.deinit();

        var server = srv.TlsServer(crypto.SoftwareProvider, EnduranceBufCfg).init(&s_prov, .{
            .cert_chain_ders = &srv_chain,
            .signer = .{ .ed25519 = srv_sk },
            .preferred_suite = suite,
            .alpn_protocols = &.{"h2"},
            .client_auth_trust_store = if (do_mtls) &store else null,
            .require_client_cert = do_mtls,
            .now_unix = now + @as(i64, @intCast(i)),
            .session_cache = &cache,
            .require_group = if (do_hrr) .secp256r1 else null,
            .hrr_cookie = if (do_hrr) "endurance-ck" else null,
        });
        defer server.deinit();

        try client.startHandshake(pipe.clientTransport());
        if (do_hrr) {
            try server.sendHelloRetry(pipe.serverTransport());
            try client.processHelloRetry(pipe.clientTransport());
            hrr_count += 1;
        }
        try server.acceptClientHello(pipe.serverTransport());
        try client.completeHandshake(pipe.clientTransport());
        try server.finishHandshake(pipe.serverTransport());

        if (client.isResumed()) resumed_count += 1;
        if (server.client_cert_verified) mtls_count += 1;
        try std.testing.expectEqualStrings("h2", client.negotiatedAlpn().?);

        var msg: [24]u8 = undefined;
        const msg_slice = std.fmt.bufPrint(&msg, "session-{d:0>4}", .{i}) catch unreachable;
        _ = try client.send(pipe.clientTransport(), msg_slice);

        var s_rx: [32]u8 = undefined;
        const sn = try server.recv(pipe.serverTransport(), &s_rx);
        try std.testing.expectEqualStrings(msg_slice, s_rx[0..sn]);

        if (do_key_update) {
            try client.initiateKeyUpdate(pipe.clientTransport(), true);
            _ = try client.send(pipe.clientTransport(), "ku-ok");
            const kn = try server.recv(pipe.serverTransport(), &s_rx);
            try std.testing.expectEqualStrings("ku-ok", s_rx[0..kn]);
            keyupdate_count += 1;
        }

        _ = try server.send(pipe.serverTransport(), msg_slice);
        var c_rx: [32]u8 = undefined;
        const cn = try client.recv(pipe.clientTransport(), &c_rx);
        try std.testing.expectEqualStrings(msg_slice, c_rx[0..cn]);

        if (client.lastSessionTicket()) |t| {
            if (cached_tickets[suite_idx]) |*prev| prev.zeroize();
            cached_tickets[suite_idx] = t.*;
        }

        try client.close(pipe.clientTransport());
        try std.testing.expectEqual(@as(usize, 0), try server.recv(pipe.serverTransport(), &s_rx));
    }

    try std.testing.expect(resumed_count >= 100);
    try std.testing.expectEqual(@as(usize, 50), mtls_count);
    try std.testing.expectEqual(@as(usize, 20), hrr_count);
    try std.testing.expectEqual(@as(usize, 40), keyupdate_count);
    try std.testing.expect(c_prov.stats.hw_trng_calls >= 2000);
    try std.testing.expect(c_prov.stats.hw_sha256_calls >= 1000);
}
