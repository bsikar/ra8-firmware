//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic client<->server TLS 1.3 (RFC 8446) handshake, application data,
//! KeyUpdate, RSIP hybrid provider, C transport adapter, and fault-injection tests.

const std = @import("std");
const tls = @import("fw_tls");
const asn1 = tls.asn1;
const cli = tls.client;
const crypto = tls.crypto;
const hs = tls.handshake;
const ks = tls.key_schedule;
const rsip = tls.rsip_backend;
const srv = tls.server;
const verify = tls.x509_verify;

const TestBufCfg: cli.BufferConfig = .{
    .record_buf_size = 4357,
    .hs_buf_size = 4096,
};

const TestCertBundle = struct {
    root_buf: [1536]u8 = undefined,
    root_len: usize = 0,
    leaf_buf: [1536]u8 = undefined,
    leaf_len: usize = 0,
    signer: srv.ServerSigner = undefined,

    fn rootDer(self: *const TestCertBundle) []const u8 {
        return self.root_buf[0..self.root_len];
    }

    fn leafDer(self: *const TestCertBundle) []const u8 {
        return self.leaf_buf[0..self.leaf_len];
    }
};

fn buildSimpleName(buf: []u8, cn: []const u8) ![]const u8 {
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

fn makeCert(
    prov: anytype,
    serial: u32,
    subject_cn: []const u8,
    issuer_cn: []const u8,
    not_after_utc: []const u8,
    is_ca: bool,
    san_dns: ?[]const u8,
    subject_key: union(enum) { ed25519: [32]u8, p256: [65]u8 },
    issuer_signer: srv.ServerSigner,
    out: []u8,
) !usize {
    const is_ed = issuer_signer == .ed25519;

    var alg_in: [24]u8 = undefined;
    var wai = asn1.DerWriter.init(&alg_in);
    try wai.writeOid(if (is_ed) &asn1.Oid.ed25519 else &asn1.Oid.ecdsa_with_sha256);
    var alg_buf: [32]u8 = undefined;
    var wa = asn1.DerWriter.init(&alg_buf);
    try wa.writeTlv(asn1.Tag.sequence, wai.written());
    const alg_der = wa.written();

    var tbs_in: [1024]u8 = undefined;
    var wt = asn1.DerWriter.init(&tbs_in);
    var vb: [8]u8 = undefined;
    var wv = asn1.DerWriter.init(&vb);
    try wv.writeSmallInt(2);
    try wt.writeTlv(asn1.Tag.ctx_constructed_0, wv.written());
    try wt.writeSmallInt(serial);
    try wt.writeRaw(alg_der);

    var ib: [192]u8 = undefined;
    try wt.writeRaw(try buildSimpleName(&ib, issuer_cn));

    var val_b: [48]u8 = undefined;
    var wval = asn1.DerWriter.init(&val_b);
    try wval.writeTlv(asn1.Tag.utc_time, "260101000000Z");
    try wval.writeTlv(asn1.Tag.utc_time, not_after_utc);
    try wt.writeTlv(asn1.Tag.sequence, wval.written());

    var sb: [192]u8 = undefined;
    try wt.writeRaw(try buildSimpleName(&sb, subject_cn));

    // SPKI
    var spki_in: [128]u8 = undefined;
    var ws = asn1.DerWriter.init(&spki_in);
    var spki_ai: [32]u8 = undefined;
    var wsai = asn1.DerWriter.init(&spki_ai);
    switch (subject_key) {
        .ed25519 => |pk| {
            try wsai.writeOid(&asn1.Oid.ed25519);
            try ws.writeTlv(asn1.Tag.sequence, wsai.written());
            try ws.writeBitString(&pk);
        },
        .p256 => |pk| {
            try wsai.writeOid(&asn1.Oid.ec_public_key);
            try wsai.writeOid(&asn1.Oid.secp256r1);
            try ws.writeTlv(asn1.Tag.sequence, wsai.written());
            try ws.writeBitString(&pk);
        },
    }
    try wt.writeTlv(asn1.Tag.sequence, ws.written());

    // Extensions [3]
    var exts_in: [320]u8 = undefined;
    var we = asn1.DerWriter.init(&exts_in);
    {
        var bc_in: [8]u8 = undefined;
        var wbc = asn1.DerWriter.init(&bc_in);
        if (is_ca) try wbc.writeTlv(asn1.Tag.boolean, &.{0xFF});
        var bc_seq: [16]u8 = undefined;
        var wbcs = asn1.DerWriter.init(&bc_seq);
        try wbcs.writeTlv(asn1.Tag.sequence, wbc.written());
        var eb: [48]u8 = undefined;
        var web = asn1.DerWriter.init(&eb);
        try web.writeOid(&asn1.Oid.ext_basic_constraints);
        try web.writeTlv(asn1.Tag.boolean, &.{0xFF});
        try web.writeTlv(asn1.Tag.octet_string, wbcs.written());
        try we.writeTlv(asn1.Tag.sequence, web.written());
    }
    if (san_dns) |dns| {
        var si: [128]u8 = undefined;
        var wsi = asn1.DerWriter.init(&si);
        try wsi.writeTlv(asn1.Tag.ctx_primitive_2, dns);
        var ss: [144]u8 = undefined;
        var wss = asn1.DerWriter.init(&ss);
        try wss.writeTlv(asn1.Tag.sequence, wsi.written());
        var eb: [192]u8 = undefined;
        var web = asn1.DerWriter.init(&eb);
        try web.writeOid(&asn1.Oid.ext_subject_alt_name);
        try web.writeTlv(asn1.Tag.octet_string, wss.written());
        try we.writeTlv(asn1.Tag.sequence, web.written());
    }
    var exts_seq: [360]u8 = undefined;
    var wes = asn1.DerWriter.init(&exts_seq);
    try wes.writeTlv(asn1.Tag.sequence, we.written());
    try wt.writeTlv(asn1.Tag.ctx_constructed_3, wes.written());

    var tbs_buf: [1200]u8 = undefined;
    var wtbs = asn1.DerWriter.init(&tbs_buf);
    try wtbs.writeTlv(asn1.Tag.sequence, wt.written());
    const tbs_bytes = wtbs.written();

    var sig_buf: [72]u8 = undefined;
    const sig_bytes: []const u8 = switch (issuer_signer) {
        .ed25519 => |seed| blk: {
            var s: [64]u8 = undefined;
            try prov.ed25519Sign(seed, tbs_bytes, &s);
            @memcpy(sig_buf[0..64], &s);
            break :blk sig_buf[0..64];
        },
        .ecdsa_p256 => |sk| try prov.ecdsaP256SignDer(sk, tbs_bytes, &sig_buf),
    };

    var cert_in: [1400]u8 = undefined;
    var wc = asn1.DerWriter.init(&cert_in);
    try wc.writeRaw(tbs_bytes);
    try wc.writeRaw(alg_der);
    try wc.writeBitString(sig_bytes);

    var wout = asn1.DerWriter.init(out);
    try wout.writeTlv(asn1.Tag.sequence, wc.written());
    return wout.pos;
}

fn generateBundle(prov: anytype, use_ecdsa: bool, host: []const u8, not_after: []const u8) !TestCertBundle {
    var b: TestCertBundle = .{};
    var root_seed: [32]u8 = undefined;
    var root_pk: [32]u8 = undefined;
    try prov.ed25519Keypair(&root_seed, &root_pk);
    b.root_len = try makeCert(prov, 1, "RA8 Test Root CA", "RA8 Test Root CA", "271231235959Z", true, null, .{ .ed25519 = root_pk }, .{ .ed25519 = root_seed }, &b.root_buf);

    if (use_ecdsa) {
        var leaf_sk: [32]u8 = undefined;
        var leaf_pk: [65]u8 = undefined;
        try prov.p256Keypair(&leaf_sk, &leaf_pk);
        b.leaf_len = try makeCert(prov, 2, host, "RA8 Test Root CA", not_after, false, host, .{ .p256 = leaf_pk }, .{ .ed25519 = root_seed }, &b.leaf_buf);
        b.signer = .{ .ecdsa_p256 = leaf_sk };
    } else {
        var leaf_seed: [32]u8 = undefined;
        var leaf_pk: [32]u8 = undefined;
        try prov.ed25519Keypair(&leaf_seed, &leaf_pk);
        b.leaf_len = try makeCert(prov, 2, host, "RA8 Test Root CA", not_after, false, host, .{ .ed25519 = leaf_pk }, .{ .ed25519 = root_seed }, &b.leaf_buf);
        b.signer = .{ .ed25519 = leaf_seed };
    }
    return b;
}

fn runFullHandshake(
    suite: ks.CipherSuite,
    group: hs.NamedGroup,
    use_ecdsa: bool,
    faults: srv.FaultInjection,
) !void {
    var c_rng = crypto.DeterministicRng.init(@splat(0x31));
    var s_rng = crypto.DeterministicRng.init(@splat(0x97));
    var c_prov = crypto.SoftwareProvider.init(&c_rng);
    var s_prov = crypto.SoftwareProvider.init(&s_rng);

    const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);
    const bundle = try generateBundle(&s_prov, use_ecdsa, "ota.example.com", "271231235959Z");

    var store: verify.TrustStore = .{};
    try store.addDer(bundle.rootDer());

    var pipe: srv.LoopbackPipe(16384) = .{};
    var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
        .server_name = "ota.example.com",
        .verify_mode = .required,
        .trust_store = &store,
        .now_unix = now,
        .preferred_group = group,
        .cipher_suites = &.{suite},
    });
    defer client.deinit();

    const chain = [_][]const u8{bundle.leafDer()};
    var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
        .cert_chain_ders = &chain,
        .signer = bundle.signer,
        .preferred_suite = suite,
        .faults = faults,
    });
    defer server.deinit();

    try client.startHandshake(pipe.clientTransport());
    try server.acceptClientHello(pipe.serverTransport());
    try client.completeHandshake(pipe.clientTransport());
    try server.finishHandshake(pipe.serverTransport());

    try std.testing.expect(client.isConnected());
    try std.testing.expectEqual(suite, client.cipherSuite().?);
    try std.testing.expectEqualStrings("ota.example.com", server.sni().?);

    // Bidirectional HTTP-style application data exchange
    const req = "GET /fw/v2.bin HTTP/1.1\r\nHost: ota.example.com\r\n\r\n";
    _ = try client.send(pipe.clientTransport(), req);
    var srv_rx: [128]u8 = undefined;
    const n1 = try server.recv(pipe.serverTransport(), &srv_rx);
    try std.testing.expectEqualSlices(u8, req, srv_rx[0..n1]);

    const resp = "HTTP/1.1 200 OK\r\nContent-Length: 4\r\n\r\nRA8!";
    _ = try server.send(pipe.serverTransport(), resp);
    var cli_rx: [128]u8 = undefined;
    const n2 = try client.recv(pipe.clientTransport(), &cli_rx);
    try std.testing.expectEqualSlices(u8, resp, cli_rx[0..n2]);

    // Test RFC 8446 §4.6.3 bidirectional KeyUpdate
    try server.initiateKeyUpdate(pipe.serverTransport(), true);
    _ = try server.send(pipe.serverTransport(), "post-keyupdate-srv");
    const n3 = try client.recv(pipe.clientTransport(), &cli_rx);
    try std.testing.expectEqualSlices(u8, "post-keyupdate-srv", cli_rx[0..n3]);

    _ = try client.send(pipe.clientTransport(), "post-keyupdate-cli");
    const n4 = try server.recv(pipe.serverTransport(), &srv_rx);
    try std.testing.expectEqualSlices(u8, "post-keyupdate-cli", srv_rx[0..n4]);

    // Clean close_notify teardown
    try server.close(pipe.serverTransport());
    const n_eof = try client.recv(pipe.clientTransport(), &cli_rx);
    try std.testing.expectEqual(@as(usize, 0), n_eof);
    try std.testing.expectEqual(cli.State.closed, client.state);
}

test "TLS 1.3 handshake matrix: all 3 cipher suites, X25519 & P-256, Ed25519 & ECDSA-P256" {
    // 1. AES-128-GCM-SHA256 + X25519 + Ed25519 + coalesced flight + middlebox CCS + NST
    try runFullHandshake(.tls_aes_128_gcm_sha256, .x25519, false, .{
        .emit_middlebox_ccs = true,
        .emit_new_session_ticket = true,
        .coalesce_flight = true,
    });
    // 2. ChaCha20-Poly1305-SHA256 + P-256 + ECDSA-P256 + uncoalesced records
    try runFullHandshake(.tls_chacha20_poly1305_sha256, .secp256r1, true, .{
        .emit_middlebox_ccs = false,
        .coalesce_flight = false,
    });
    // 3. AES-256-GCM-SHA384 + X25519 + ECDSA-P256
    try runFullHandshake(.tls_aes_256_gcm_sha384, .x25519, true, .{
        .emit_middlebox_ccs = true,
        .coalesce_flight = true,
    });
}

test "TLS 1.3 handshake with RsipHybridProvider hardware hooks" {
    const Hw = struct {
        fn getBackend(op: u8) callconv(.c) u8 {
            return if (op == 0 or op == 1) @backingInt(crypto.BackendKind.hardware) else @backingInt(crypto.BackendKind.software);
        }
        fn trngRead(buf: ?[*]u8, len: u32) callconv(.c) u16 {
            const p = buf orelse return rsip.RsipErr.null_ptr;
            for (0..len) |i| p[i] = @truncate(0x3C +% i *% 7);
            return rsip.RsipErr.ok;
        }
        fn sha256(msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8) callconv(.c) u16 {
            const slice: []const u8 = if (msg_len == 0) "" else msg.?[0..msg_len];
            std.crypto.hash.sha2.Sha256.hash(slice, digest.?[0..32], .{});
            return rsip.RsipErr.ok;
        }
    };

    var c_rng = crypto.DeterministicRng.init(@splat(0x5A));
    var s_rng = crypto.DeterministicRng.init(@splat(0xA5));
    var c_prov = rsip.RsipHybridProvider.init(.{
        .get_backend = &Hw.getBackend,
        .trng_read = &Hw.trngRead,
        .sha256 = &Hw.sha256,
    }, &c_rng, .{ .allow_software_fallback = true });
    var s_prov = crypto.SoftwareProvider.init(&s_rng);

    const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);
    const bundle = try generateBundle(&s_prov, false, "vault.example.com", "271231235959Z");
    var store: verify.TrustStore = .{};
    try store.addDer(bundle.rootDer());

    var pipe: srv.LoopbackPipe(16384) = .{};
    var client = cli.TlsClient(rsip.RsipHybridProvider, TestBufCfg).init(&c_prov, .{
        .server_name = "vault.example.com",
        .verify_mode = .required,
        .trust_store = &store,
        .now_unix = now,
    });
    defer client.deinit();

    const chain = [_][]const u8{bundle.leafDer()};
    var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
        .cert_chain_ders = &chain,
        .signer = bundle.signer,
    });
    defer server.deinit();

    try client.startHandshake(pipe.clientTransport());
    try server.acceptClientHello(pipe.serverTransport());
    try client.completeHandshake(pipe.clientTransport());
    try server.finishHandshake(pipe.serverTransport());

    try std.testing.expect(client.isConnected());
    try std.testing.expect(c_prov.stats.hw_trng_calls >= 3);
    try std.testing.expect(c_prov.stats.hw_sha256_calls >= 1);
}

test "TLS 1.3 security fault-injection failure tests (Finished, CertVerify, MAC, version, hostname, expired, untrusted)" {
    try std.testing.expectError(cli.TlsError.FinishedMismatch, runFullHandshake(.tls_aes_128_gcm_sha256, .x25519, false, .{
        .corrupt_server_finished = true,
    }));
    try std.testing.expectError(cli.TlsError.CertificateVerifyFailed, runFullHandshake(.tls_aes_128_gcm_sha256, .x25519, false, .{
        .corrupt_cert_verify = true,
    }));
    try std.testing.expectError(cli.TlsError.BadRecordMac, runFullHandshake(.tls_aes_128_gcm_sha256, .x25519, false, .{
        .corrupt_record_tag = true,
    }));
    try std.testing.expectError(cli.TlsError.UnsupportedVersion, runFullHandshake(.tls_aes_128_gcm_sha256, .x25519, false, .{
        .downgrade_version_12 = true,
    }));
    try std.testing.expectError(cli.TlsError.HelloRetryNotSupported, runFullHandshake(.tls_aes_128_gcm_sha256, .x25519, false, .{
        .send_hrr_magic = true,
    }));

    // Wrong hostname & expired leaf rejected during handshake.
    var c_rng = crypto.DeterministicRng.init(@splat(0x44));
    var s_rng = crypto.DeterministicRng.init(@splat(0x55));
    var c_prov = crypto.SoftwareProvider.init(&c_rng);
    var s_prov = crypto.SoftwareProvider.init(&s_rng);
    const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);

    const bad_host_bundle = try generateBundle(&s_prov, false, "other.example.com", "271231235959Z");
    var store: verify.TrustStore = .{};
    try store.addDer(bad_host_bundle.rootDer());

    var pipe1: srv.LoopbackPipe(16384) = .{};
    var client1 = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
        .server_name = "expected.example.com",
        .verify_mode = .required,
        .trust_store = &store,
        .now_unix = now,
    });
    defer client1.deinit();
    const chain1 = [_][]const u8{bad_host_bundle.leafDer()};
    var server1 = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
        .cert_chain_ders = &chain1,
        .signer = bad_host_bundle.signer,
    });
    defer server1.deinit();

    try client1.startHandshake(pipe1.clientTransport());
    try server1.acceptClientHello(pipe1.serverTransport());
    try std.testing.expectError(cli.TlsError.HostnameMismatch, client1.completeHandshake(pipe1.clientTransport()));
    try std.testing.expectEqual(cli.State.failed, client1.state);

    // Expired cert rejected during handshake.
    const exp_bundle = try generateBundle(&s_prov, false, "ota.example.com", "260201000000Z");
    var store2: verify.TrustStore = .{};
    try store2.addDer(exp_bundle.rootDer());
    var pipe2: srv.LoopbackPipe(16384) = .{};
    var client2 = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
        .server_name = "ota.example.com",
        .verify_mode = .required,
        .trust_store = &store2,
        .now_unix = now,
    });
    defer client2.deinit();
    const chain2 = [_][]const u8{exp_bundle.leafDer()};
    var server2 = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
        .cert_chain_ders = &chain2,
        .signer = exp_bundle.signer,
    });
    defer server2.deinit();
    try client2.startHandshake(pipe2.clientTransport());
    try server2.acceptClientHello(pipe2.serverTransport());
    try std.testing.expectError(cli.TlsError.Expired, client2.completeHandshake(pipe2.clientTransport()));
}

test "TLS 1.3 via Ra8TlsCTransport C-ABI callbacks + multi-record fragmented payload" {
    const Pipe = srv.LoopbackPipe(24576);
    const CCallbacks = struct {
        fn cSend(ctx: ?*anyopaque, buf: ?[*]const u8, len: usize, out_sent: ?*usize) callconv(.c) u16 {
            const pipe: *Pipe = @ptrCast(@alignCast(ctx.?));
            const n = pipe.clientTransport().write(buf.?[0..len]) catch return 0x401;
            out_sent.?.* = n;
            return 0;
        }
        fn cRecv(ctx: ?*anyopaque, buf: ?[*]u8, len: usize, out_recv: ?*usize) callconv(.c) u16 {
            const pipe: *Pipe = @ptrCast(@alignCast(ctx.?));
            const n = pipe.clientTransport().read(buf.?[0..len]) catch |err| {
                return if (err == cli.TransportError.WouldBlock) 0x10B else 0x401;
            };
            out_recv.?.* = n;
            return 0;
        }
    };

    var c_rng = crypto.DeterministicRng.init(@splat(0x88));
    var s_rng = crypto.DeterministicRng.init(@splat(0x99));
    var c_prov = crypto.SoftwareProvider.init(&c_rng);
    var s_prov = crypto.SoftwareProvider.init(&s_rng);

    const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);
    const bundle = try generateBundle(&s_prov, true, "stream.example.com", "271231235959Z");
    var store: verify.TrustStore = .{};
    try store.addDer(bundle.rootDer());

    var pipe: Pipe = .{};
    var c_tr = cli.Ra8TlsCTransport{
        .send = &CCallbacks.cSend,
        .recv = &CCallbacks.cRecv,
        .ctx = &pipe,
    };

    // Compact 1 KiB record buffer forces multi-record fragmentation on a 6 KiB payload.
    const SmallCfg: cli.BufferConfig = .{ .record_buf_size = 1088, .hs_buf_size = 3072 };
    var client = cli.TlsClient(crypto.SoftwareProvider, SmallCfg).init(&c_prov, .{
        .server_name = "stream.example.com",
        .verify_mode = .required,
        .trust_store = &store,
        .now_unix = now,
    });
    defer client.deinit();

    const chain = [_][]const u8{bundle.leafDer()};
    var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
        .cert_chain_ders = &chain,
        .signer = bundle.signer,
    });
    defer server.deinit();

    try client.startHandshake(c_tr.asTransport());
    try server.acceptClientHello(pipe.serverTransport());
    try client.completeHandshake(c_tr.asTransport());
    try server.finishHandshake(pipe.serverTransport());

    // Send 6000 bytes from client -> server across >= 6 encrypted TLS records.
    var payload: [6000]u8 = undefined;
    for (&payload, 0..) |*b, i| b.* = @truncate(i *% 31 +% 7);

    const sent = try client.send(c_tr.asTransport(), &payload);
    try std.testing.expectEqual(payload.len, sent);

    var received: [6000]u8 = undefined;
    var got: usize = 0;
    while (got < received.len) {
        const n = try server.recv(pipe.serverTransport(), received[got..]);
        try std.testing.expect(n > 0);
        got += n;
    }
    try std.testing.expectEqualSlices(u8, &payload, &received);
}

test "TLS 1.3 client.close and server.close propagate transport write errors and still deinit" {
    const FailTx = struct {
        fn read(_: *anyopaque, _: []u8) cli.TransportError!usize {
            return cli.TransportError.Closed;
        }
        fn write(_: *anyopaque, _: []const u8) cli.TransportError!usize {
            return cli.TransportError.IoError;
        }
    };

    var c_rng = crypto.DeterministicRng.init(@splat(0x73));
    var s_rng = crypto.DeterministicRng.init(@splat(0x29));
    var c_prov = crypto.SoftwareProvider.init(&c_rng);
    var s_prov = crypto.SoftwareProvider.init(&s_rng);

    const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);
    const bundle = try generateBundle(&s_prov, false, "close-err.example.com", "271231235959Z");
    var store: verify.TrustStore = .{};
    try store.addDer(bundle.rootDer());

    const Pipe = srv.LoopbackPipe(24576);
    var pipe: Pipe = .{};
    var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
        .server_name = "close-err.example.com",
        .verify_mode = .required,
        .trust_store = &store,
        .now_unix = now,
    });
    defer client.deinit();

    const chain = [_][]const u8{bundle.leafDer()};
    var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
        .cert_chain_ders = &chain,
        .signer = bundle.signer,
    });
    defer server.deinit();

    try client.startHandshake(pipe.clientTransport());
    try server.acceptClientHello(pipe.serverTransport());
    try client.completeHandshake(pipe.clientTransport());
    try server.finishHandshake(pipe.serverTransport());

    var dummy_ctx: u8 = 0;
    const broken: cli.Transport = .{
        .ctx = &dummy_ctx,
        .read_fn = &FailTx.read,
        .write_fn = &FailTx.write,
    };

    try std.testing.expectError(cli.TransportError.IoError, client.close(broken));
    try std.testing.expectEqual(cli.State.closed, client.state);
    try std.testing.expect(!client.isConnected());

    try std.testing.expectError(cli.TransportError.IoError, server.close(broken));
    try std.testing.expect(!server.connected);
}
