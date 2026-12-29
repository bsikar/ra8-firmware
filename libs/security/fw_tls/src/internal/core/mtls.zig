//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1721: Freestanding TLS 1.3 mutual authentication (mTLS) client identity
//! and PSA / RSIP key-binding signer abstraction. Zero heap allocation.

const c = @import("crypto.zig");
const hs = @import("handshake.zig");
const rsip = @import("rsip_backend.zig");
const x509 = @import("x509.zig");

/// Opaque hardware/PSA key-binding callback used to sign RFC 8446 §4.4.3
/// CertificateVerify payloads without exporting raw private key material.
pub const PsaRsipSignFn = *const fn (
    ctx: ?*anyopaque,
    key_id: u32,
    scheme: hs.SignatureScheme,
    msg: []const u8,
    out_sig: []u8,
) c.CryptoError!usize;

pub const PsaRsipKeyBinding = struct {
    ctx: ?*anyopaque = null,
    key_id: u32,
    scheme: hs.SignatureScheme,
    sign_fn: PsaRsipSignFn,
};

pub const KeyVaultBinding = struct {
    vault: *const rsip.KeyVault,
    handle: u8,
    scheme: hs.SignatureScheme,
};

/// Client CertificateVerify signer supporting raw software keys, bounded static
/// `KeyVault` handles, and external PSA / RSIP-E50D wrapped key callbacks.
pub const ClientSigner = union(enum) {
    ed25519: [32]u8,
    ecdsa_p256: [32]u8,
    key_vault: KeyVaultBinding,
    psa_rsip: PsaRsipKeyBinding,

    pub fn scheme(self: ClientSigner) hs.SignatureScheme {
        return switch (self) {
            .ed25519 => .ed25519,
            .ecdsa_p256 => .ecdsa_secp256r1_sha256,
            .key_vault => |kv| kv.scheme,
            .psa_rsip => |pb| pb.scheme,
        };
    }

    pub fn sign(self: ClientSigner, provider: anytype, msg: []const u8, out_buf: *[72]u8) c.CryptoError![]u8 {
        switch (self) {
            .ed25519 => |seed| {
                var sig: [64]u8 = undefined;
                try provider.ed25519Sign(seed, msg, &sig);
                @memcpy(out_buf[0..64], &sig);
                return out_buf[0..64];
            },
            .ecdsa_p256 => |sk| return provider.ecdsaP256SignDer(sk, msg, out_buf),
            .key_vault => |kv| switch (kv.scheme) {
                .ed25519 => {
                    var sig: [64]u8 = undefined;
                    try kv.vault.signMessageEd25519(provider, kv.handle, msg, &sig);
                    @memcpy(out_buf[0..64], &sig);
                    return out_buf[0..64];
                },
                .ecdsa_secp256r1_sha256 => return kv.vault.signMessageP256Der(provider, kv.handle, msg, out_buf),
                else => return c.CryptoError.NotSupported,
            },
            .psa_rsip => |pb| {
                const n = try pb.sign_fn(pb.ctx, pb.key_id, pb.scheme, msg, out_buf);
                if (n == 0 or n > out_buf.len) return c.CryptoError.InvalidSignature;
                return out_buf[0..n];
            },
        }
    }
};

/// Client certificate chain + key-bound signer for TLS 1.3 mTLS.
pub const ClientIdentity = struct {
    cert_chain_ders: []const []const u8,
    signer: ClientSigner,
};

/// Verifies an RFC 8446 §4.4.3 CertificateVerify signature against a peer's X.509 public key.
pub fn verifyPeerCertVerify(
    provider: anytype,
    pubkey: x509.PublicKey,
    cv: hs.ParsedCertificateVerify,
    input: []const u8,
) bool {
    switch (cv.scheme) {
        .ed25519 => {
            const ed_pk = switch (pubkey) {
                .ed25519 => |k| k,
                else => return false,
            };
            if (cv.signature.len != 64) return false;
            provider.ed25519Verify(ed_pk, input, cv.signature[0..64].*) catch return false;
            return true;
        },
        .ecdsa_secp256r1_sha256 => {
            const p256_pk = switch (pubkey) {
                .ecdsa_p256 => |k| k,
                else => return false,
            };
            provider.ecdsaP256VerifyDer(&p256_pk, input, cv.signature) catch return false;
            return true;
        },
        else => return false,
    }
}

test {
    _ = mtls_tests;
}

const mtls_tests = struct {
    const std = @import("std");
    const asn1 = @import("asn1.zig");
    const cli = @import("client.zig");
    const crypto = @import("crypto.zig");
    const mtls = @import("mtls.zig");
    const srv = @import("server.zig");
    const verify = @import("x509_verify.zig");

    const TestBufCfg: cli.BufferConfig = .{
        .record_buf_size = 4357,
        .hs_buf_size = 4096,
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

    const EkuKind = enum { none, server_auth, client_auth };

    fn makeCert(
        prov: anytype,
        serial: u32,
        subject_cn: []const u8,
        issuer_cn: []const u8,
        is_ca: bool,
        eku: EkuKind,
        use_p256: bool,
        subj_pk: []const u8,
        issuer_sk: [32]u8,
        out: []u8,
    ) ![]u8 {
        var alg_in: [32]u8 = undefined;
        var wa = asn1.DerWriter.init(&alg_in);
        try wa.writeOid(if (use_p256) &asn1.Oid.ecdsa_with_sha256 else &asn1.Oid.ed25519);
        var alg_b: [40]u8 = undefined;
        var waa = asn1.DerWriter.init(&alg_b);
        try waa.writeTlv(asn1.Tag.sequence, wa.written());
        const alg_der = waa.written();

        var tbs_in: [1200]u8 = undefined;
        var wt = asn1.DerWriter.init(&tbs_in);
        var ver_b: [8]u8 = undefined;
        var wv = asn1.DerWriter.init(&ver_b);
        try wv.writeSmallInt(2);
        try wt.writeTlv(asn1.Tag.ctx_constructed_0, wv.written());
        try wt.writeSmallInt(serial);
        try wt.writeRaw(alg_der);

        var iss_b: [192]u8 = undefined;
        try wt.writeRaw(try buildSimpleName(&iss_b, issuer_cn));

        var val_in: [48]u8 = undefined;
        var wval = asn1.DerWriter.init(&val_in);
        try wval.writeTlv(asn1.Tag.utc_time, "260101000000Z");
        try wval.writeTlv(asn1.Tag.utc_time, "271231235959Z");
        try wt.writeTlv(asn1.Tag.sequence, wval.written());

        var sub_b: [192]u8 = undefined;
        try wt.writeRaw(try buildSimpleName(&sub_b, subject_cn));

        // SPKI
        var spki_in: [128]u8 = undefined;
        var ws = asn1.DerWriter.init(&spki_in);
        var spki_alg: [40]u8 = undefined;
        var wsa = asn1.DerWriter.init(&spki_alg);
        if (use_p256) {
            try wsa.writeOid(&asn1.Oid.ec_public_key);
            try wsa.writeOid(&asn1.Oid.secp256r1);
        } else {
            try wsa.writeOid(&asn1.Oid.ed25519);
        }
        try ws.writeTlv(asn1.Tag.sequence, wsa.written());
        try ws.writeBitString(subj_pk);
        try wt.writeTlv(asn1.Tag.sequence, ws.written());

        // Extensions
        var exts_in: [384]u8 = undefined;
        var we = asn1.DerWriter.init(&exts_in);

        // BasicConstraints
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

        // KeyUsage
        {
            var ku_bs: [8]u8 = undefined;
            var wku = asn1.DerWriter.init(&ku_bs);
            try wku.writeBitString(&.{if (is_ca) @as(u8, 0x04) else @as(u8, 0x80)});
            var ext_b: [32]u8 = undefined;
            var wex = asn1.DerWriter.init(&ext_b);
            try wex.writeOid(&asn1.Oid.ext_key_usage);
            try wex.writeTlv(asn1.Tag.boolean, &.{0xFF});
            try wex.writeTlv(asn1.Tag.octet_string, wku.written());
            try we.writeTlv(asn1.Tag.sequence, wex.written());
        }

        // EKU
        if (eku != .none) {
            var eku_in: [24]u8 = undefined;
            var wek = asn1.DerWriter.init(&eku_in);
            try wek.writeOid(if (eku == .server_auth) &asn1.Oid.eku_server_auth else &asn1.Oid.eku_client_auth);
            var eku_seq: [32]u8 = undefined;
            var weks = asn1.DerWriter.init(&eku_seq);
            try weks.writeTlv(asn1.Tag.sequence, wek.written());
            var ext_b: [48]u8 = undefined;
            var wex = asn1.DerWriter.init(&ext_b);
            try wex.writeOid(&asn1.Oid.ext_extended_key_usage);
            try wex.writeTlv(asn1.Tag.octet_string, weks.written());
            try we.writeTlv(asn1.Tag.sequence, wex.written());
        }

        // SAN for non-CA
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

        var exts_seq: [416]u8 = undefined;
        var wes = asn1.DerWriter.init(&exts_seq);
        try wes.writeTlv(asn1.Tag.sequence, we.written());
        try wt.writeTlv(asn1.Tag.ctx_constructed_3, wes.written());

        var tbs_tlv: [1300]u8 = undefined;
        var wtbs = asn1.DerWriter.init(&tbs_tlv);
        try wtbs.writeTlv(asn1.Tag.sequence, wt.written());
        const tbs_bytes = wtbs.written();

        var sig_buf: [72]u8 = undefined;
        const sig_bytes: []const u8 = if (use_p256)
            try prov.ecdsaP256SignDer(issuer_sk, tbs_bytes, &sig_buf)
        else blk: {
            var s: [64]u8 = undefined;
            try prov.ed25519Sign(issuer_sk, tbs_bytes, &s);
            @memcpy(sig_buf[0..64], &s);
            break :blk sig_buf[0..64];
        };

        var cert_in: [1500]u8 = undefined;
        var wc = asn1.DerWriter.init(&cert_in);
        try wc.writeRaw(tbs_bytes);
        try wc.writeRaw(alg_der);
        try wc.writeBitString(sig_bytes);

        var wout = asn1.DerWriter.init(out);
        try wout.writeTlv(asn1.Tag.sequence, wc.written());
        return out[0..wout.pos];
    }

    test "RA8FW-1721: mTLS with software Ed25519, KeyVault P-256, and PSA/RSIP key-binding callback" {
        var c_rng = crypto.DeterministicRng.init(@splat(0x31));
        var s_rng = crypto.DeterministicRng.init(@splat(0x32));
        var c_prov = crypto.SoftwareProvider.init(&c_rng);
        var s_prov = crypto.SoftwareProvider.init(&s_rng);
        const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);

        // Server CA + server leaf (Ed25519)
        var sca_sk: [32]u8 = undefined;
        var sca_pk: [32]u8 = undefined;
        var srv_sk: [32]u8 = undefined;
        var srv_pk: [32]u8 = undefined;
        try s_prov.ed25519Keypair(&sca_sk, &sca_pk);
        try s_prov.ed25519Keypair(&srv_sk, &srv_pk);
        var sca_der_b: [1536]u8 = undefined;
        var srv_der_b: [1536]u8 = undefined;
        const sca_der = try makeCert(&s_prov, 1, "Server Root CA", "Server Root CA", true, .none, false, &sca_pk, sca_sk, &sca_der_b);
        const srv_der = try makeCert(&s_prov, 2, "mtls.example.com", "Server Root CA", false, .server_auth, false, &srv_pk, sca_sk, &srv_der_b);

        // Client CA + P-256 client leaf + Ed25519 client leaf
        var cca_sk: [32]u8 = undefined;
        var cca_pk: [65]u8 = undefined;
        var cli_p256_sk: [32]u8 = undefined;
        var cli_p256_pk: [65]u8 = undefined;
        try c_prov.p256Keypair(&cca_sk, &cca_pk);
        try c_prov.p256Keypair(&cli_p256_sk, &cli_p256_pk);
        var cca_der_b: [1536]u8 = undefined;
        var cli_p256_der_b: [1536]u8 = undefined;
        const cca_der = try makeCert(&c_prov, 10, "Client Root CA", "Client Root CA", true, .none, true, &cca_pk, cca_sk, &cca_der_b);
        const cli_p256_der = try makeCert(&c_prov, 11, "ra8d2-unit-01.example.com", "Client Root CA", false, .client_auth, true, &cli_p256_pk, cca_sk, &cli_p256_der_b);

        var c_trust: verify.TrustStore = .{};
        try c_trust.addDer(sca_der);
        var s_trust: verify.TrustStore = .{};
        try s_trust.addDer(cca_der);

        // 1. KeyVault P-256 key-binding mTLS (with non-empty cert_request_context)
        {
            var vault: rsip.KeyVault = .{};
            defer vault.zeroizeAll();
            const key_handle = try vault.importKey(.ecdsa_p256_priv, rsip.KeyVault.Usage.sign, &cli_p256_sk);

            var pipe: srv.LoopbackPipe(16384) = .{};
            const cli_chain = [_][]const u8{cli_p256_der};
            const srv_chain = [_][]const u8{srv_der};
            var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
                .server_name = "mtls.example.com",
                .verify_mode = .required,
                .trust_store = &c_trust,
                .now_unix = now,
                .client_auth = .{
                    .cert_chain_ders = &cli_chain,
                    .signer = .{ .key_vault = .{
                        .vault = &vault,
                        .handle = key_handle,
                        .scheme = .ecdsa_secp256r1_sha256,
                    } },
                },
            });
            defer client.deinit();

            var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
                .cert_chain_ders = &srv_chain,
                .signer = .{ .ed25519 = srv_sk },
                .client_auth_trust_store = &s_trust,
                .require_client_cert = true,
                .client_auth_hostname = "ra8d2-unit-01.example.com",
                .now_unix = now,
                .cert_request_context = "ra8-mtls-ctx-v1",
            });
            defer server.deinit();

            try client.startHandshake(pipe.clientTransport());
            try server.acceptClientHello(pipe.serverTransport());
            try client.completeHandshake(pipe.clientTransport());
            try server.finishHandshake(pipe.serverTransport());

            try std.testing.expect(client.isConnected());
            try std.testing.expect(client.server_requested_client_cert);
            try std.testing.expect(client.sent_client_cert);
            try std.testing.expect(server.client_cert_verified);

            _ = try client.send(pipe.clientTransport(), "authenticated-telemetry");
            var rx: [64]u8 = undefined;
            const n = try server.recv(pipe.serverTransport(), &rx);
            try std.testing.expectEqualStrings("authenticated-telemetry", rx[0..n]);
        }

        // 2. Opaque PSA / RSIP external key-binding callback mTLS
        {
            const PsaCtx = struct {
                prov: *crypto.SoftwareProvider,
                sk: [32]u8,
                calls: u32 = 0,
                last_key_id: u32 = 0,
                corrupt: bool = false,

                fn signCb(
                    raw_ctx: ?*anyopaque,
                    key_id: u32,
                    scheme: hs.SignatureScheme,
                    msg: []const u8,
                    out_sig: []u8,
                ) crypto.CryptoError!usize {
                    const self: *@This() = @ptrCast(@alignCast(raw_ctx.?));
                    self.calls += 1;
                    self.last_key_id = key_id;
                    if (scheme != .ecdsa_secp256r1_sha256) return crypto.CryptoError.NotSupported;
                    var tmp: [72]u8 = undefined;
                    const der = try self.prov.ecdsaP256SignDer(self.sk, msg, &tmp);
                    if (der.len > out_sig.len) return crypto.CryptoError.OutputTooSmall;
                    @memcpy(out_sig[0..der.len], der);
                    if (self.corrupt) out_sig[der.len - 1] ^= 0xFF;
                    return der.len;
                }
            };

            var psa_ctx = PsaCtx{ .prov = &c_prov, .sk = cli_p256_sk };
            var pipe: srv.LoopbackPipe(16384) = .{};
            const cli_chain = [_][]const u8{cli_p256_der};
            const srv_chain = [_][]const u8{srv_der};
            var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
                .server_name = "mtls.example.com",
                .verify_mode = .required,
                .trust_store = &c_trust,
                .now_unix = now,
                .client_auth = .{
                    .cert_chain_ders = &cli_chain,
                    .signer = .{ .psa_rsip = .{
                        .ctx = &psa_ctx,
                        .key_id = 0x5053_4101,
                        .scheme = .ecdsa_secp256r1_sha256,
                        .sign_fn = &PsaCtx.signCb,
                    } },
                },
            });
            defer client.deinit();

            var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
                .cert_chain_ders = &srv_chain,
                .signer = .{ .ed25519 = srv_sk },
                .client_auth_trust_store = &s_trust,
                .require_client_cert = true,
                .now_unix = now,
            });
            defer server.deinit();

            try client.startHandshake(pipe.clientTransport());
            try server.acceptClientHello(pipe.serverTransport());
            try client.completeHandshake(pipe.clientTransport());
            try server.finishHandshake(pipe.serverTransport());

            try std.testing.expectEqual(@as(u32, 1), psa_ctx.calls);
            try std.testing.expectEqual(@as(u32, 0x5053_4101), psa_ctx.last_key_id);
            try std.testing.expect(server.client_cert_verified);

            // Tampered client CertificateVerify signature must fail server verification.
            psa_ctx.corrupt = true;
            var bad_pipe: srv.LoopbackPipe(16384) = .{};
            var bad_client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
                .server_name = "mtls.example.com",
                .verify_mode = .required,
                .trust_store = &c_trust,
                .now_unix = now,
                .client_auth = .{
                    .cert_chain_ders = &cli_chain,
                    .signer = .{ .psa_rsip = .{
                        .ctx = &psa_ctx,
                        .key_id = 0x5053_4102,
                        .scheme = .ecdsa_secp256r1_sha256,
                        .sign_fn = &PsaCtx.signCb,
                    } },
                },
            });
            defer bad_client.deinit();
            var bad_server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
                .cert_chain_ders = &srv_chain,
                .signer = .{ .ed25519 = srv_sk },
                .client_auth_trust_store = &s_trust,
                .require_client_cert = true,
                .now_unix = now,
            });
            defer bad_server.deinit();

            try bad_client.startHandshake(bad_pipe.clientTransport());
            try bad_server.acceptClientHello(bad_pipe.serverTransport());
            try bad_client.completeHandshake(bad_pipe.clientTransport());
            try std.testing.expectError(cli.TlsError.CertificateVerifyFailed, bad_server.finishHandshake(bad_pipe.serverTransport()));
        }
    }

    test "RA8FW-1721: mTLS rejects missing required cert, wrong EKU, and allows optional empty cert" {
        var c_rng = crypto.DeterministicRng.init(@splat(0x35));
        var s_rng = crypto.DeterministicRng.init(@splat(0x36));
        var c_prov = crypto.SoftwareProvider.init(&c_rng);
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
        try c_prov.ed25519Keypair(&cli_sk, &cli_pk);

        var ca_b: [1536]u8 = undefined;
        var srv_b: [1536]u8 = undefined;
        var wrong_eku_b: [1536]u8 = undefined;
        const ca_der = try makeCert(&s_prov, 1, "Unified Root CA", "Unified Root CA", true, .none, false, &ca_pk, ca_sk, &ca_b);
        const srv_der = try makeCert(&s_prov, 2, "mtls.example.com", "Unified Root CA", false, .server_auth, false, &srv_pk, ca_sk, &srv_b);
        // Client cert erroneously marked serverAuth only
        const wrong_eku_der = try makeCert(&c_prov, 3, "bad-client.example.com", "Unified Root CA", false, .server_auth, false, &cli_pk, ca_sk, &wrong_eku_b);

        var store: verify.TrustStore = .{};
        try store.addDer(ca_der);
        const srv_chain = [_][]const u8{srv_der};

        // 1. Missing client cert when require_client_cert = true -> EmptyChain
        {
            var pipe: srv.LoopbackPipe(16384) = .{};
            var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
                .server_name = "mtls.example.com",
                .verify_mode = .required,
                .trust_store = &store,
                .now_unix = now,
            });
            defer client.deinit();
            var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
                .cert_chain_ders = &srv_chain,
                .signer = .{ .ed25519 = srv_sk },
                .client_auth_trust_store = &store,
                .require_client_cert = true,
                .now_unix = now,
            });
            defer server.deinit();

            try client.startHandshake(pipe.clientTransport());
            try server.acceptClientHello(pipe.serverTransport());
            try client.completeHandshake(pipe.clientTransport());
            try std.testing.expectError(cli.TlsError.EmptyChain, server.finishHandshake(pipe.serverTransport()));
        }

        // 2. Optional client cert (require_client_cert = false) accepts empty client cert
        {
            var pipe: srv.LoopbackPipe(16384) = .{};
            var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
                .server_name = "mtls.example.com",
                .verify_mode = .required,
                .trust_store = &store,
                .now_unix = now,
            });
            defer client.deinit();
            var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
                .cert_chain_ders = &srv_chain,
                .signer = .{ .ed25519 = srv_sk },
                .client_auth_trust_store = &store,
                .require_client_cert = false,
                .now_unix = now,
            });
            defer server.deinit();

            try client.startHandshake(pipe.clientTransport());
            try server.acceptClientHello(pipe.serverTransport());
            try client.completeHandshake(pipe.clientTransport());
            try server.finishHandshake(pipe.serverTransport());
            try std.testing.expect(!server.client_cert_verified);
            try std.testing.expect(!client.sent_client_cert);
        }

        // 3. Client cert with serverAuth-only EKU rejected with MissingClientAuth
        {
            var pipe: srv.LoopbackPipe(16384) = .{};
            const bad_cli_chain = [_][]const u8{wrong_eku_der};
            var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
                .server_name = "mtls.example.com",
                .verify_mode = .required,
                .trust_store = &store,
                .now_unix = now,
                .client_auth = .{
                    .cert_chain_ders = &bad_cli_chain,
                    .signer = .{ .ed25519 = cli_sk },
                },
            });
            defer client.deinit();
            var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
                .cert_chain_ders = &srv_chain,
                .signer = .{ .ed25519 = srv_sk },
                .client_auth_trust_store = &store,
                .require_client_cert = true,
                .now_unix = now,
            });
            defer server.deinit();

            try client.startHandshake(pipe.clientTransport());
            try server.acceptClientHello(pipe.serverTransport());
            try client.completeHandshake(pipe.clientTransport());
            try std.testing.expectError(cli.TlsError.MissingClientAuth, server.finishHandshake(pipe.serverTransport()));
        }
    }
};
