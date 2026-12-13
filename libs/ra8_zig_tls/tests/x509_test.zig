//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic ASN.1 DER & X.509 v3 certificate chain, SAN hostname, and
//! failure-mode verification tests (zero heap allocation).

const std = @import("std");
const tls = @import("ra8_zig_tls");
const asn1 = tls.asn1;
const crypto = tls.crypto;
const x509 = tls.x509;
const verify = tls.x509_verify;

const CertSpec = struct {
    serial: u32 = 1,
    subject_cn: []const u8,
    issuer_cn: []const u8,
    not_before_utc: []const u8 = "260101000000Z",
    not_after_utc: []const u8 = "271231235959Z",
    subject_key: union(enum) { ed25519: [32]u8, p256: [65]u8 },
    issuer_signer: union(enum) { ed25519: [32]u8, p256: [32]u8 },
    is_ca: bool = false,
    path_len: ?u8 = null,
    key_usage_byte: ?u8 = null,
    eku_server_auth: ?bool = null,
    san_dns: []const []const u8 = &.{},
    san_ipv4: ?[4]u8 = null,
    unknown_critical_ext: bool = false,
};

fn buildName(buf: []u8, cn: []const u8) ![]const u8 {
    var b_atv: [128]u8 = undefined;
    var w_atv = asn1.DerWriter.init(&b_atv);
    try w_atv.writeOid(&asn1.Oid.common_name);
    try w_atv.writeTlv(asn1.Tag.utf8_string, cn);

    var b_seq: [160]u8 = undefined;
    var w_seq = asn1.DerWriter.init(&b_seq);
    try w_seq.writeTlv(asn1.Tag.sequence, w_atv.written());

    var b_set: [192]u8 = undefined;
    var w_set = asn1.DerWriter.init(&b_set);
    try w_set.writeTlv(asn1.Tag.set, w_seq.written());

    var w = asn1.DerWriter.init(buf);
    try w.writeTlv(asn1.Tag.sequence, w_set.written());
    return w.written();
}

fn buildSigAlg(buf: []u8, is_ed25519: bool) ![]const u8 {
    var inner: [32]u8 = undefined;
    var wi = asn1.DerWriter.init(&inner);
    if (is_ed25519) {
        try wi.writeOid(&asn1.Oid.ed25519);
    } else {
        try wi.writeOid(&asn1.Oid.ecdsa_with_sha256);
    }
    var w = asn1.DerWriter.init(buf);
    try w.writeTlv(asn1.Tag.sequence, wi.written());
    return w.written();
}

fn buildCertDer(prov: *crypto.SoftwareProvider, spec: CertSpec, out: []u8) ![]u8 {
    const sig_is_ed = spec.issuer_signer == .ed25519;

    var tbs_body: [1536]u8 = undefined;
    var wt = asn1.DerWriter.init(&tbs_body);

    // [0] EXPLICIT Version = v3 (2)
    var ver_buf: [8]u8 = undefined;
    var wv = asn1.DerWriter.init(&ver_buf);
    try wv.writeSmallInt(2);
    try wt.writeTlv(asn1.Tag.ctx_constructed_0, wv.written());

    // Serial
    try wt.writeSmallInt(spec.serial);

    // SignatureAlgorithm
    var alg_buf: [32]u8 = undefined;
    const alg_der = try buildSigAlg(&alg_buf, sig_is_ed);
    try wt.writeRaw(alg_der);

    // Issuer
    var iss_buf: [256]u8 = undefined;
    try wt.writeRaw(try buildName(&iss_buf, spec.issuer_cn));

    // Validity
    var val_buf: [64]u8 = undefined;
    var wval = asn1.DerWriter.init(&val_buf);
    try wval.writeTlv(asn1.Tag.utc_time, spec.not_before_utc);
    try wval.writeTlv(asn1.Tag.utc_time, spec.not_after_utc);
    try wt.writeTlv(asn1.Tag.sequence, wval.written());

    // Subject
    var sub_buf: [256]u8 = undefined;
    try wt.writeRaw(try buildName(&sub_buf, spec.subject_cn));

    // SPKI
    var spki_inner: [128]u8 = undefined;
    var ws = asn1.DerWriter.init(&spki_inner);
    var spki_alg_inner: [32]u8 = undefined;
    var wsa = asn1.DerWriter.init(&spki_alg_inner);
    switch (spec.subject_key) {
        .ed25519 => |pk| {
            try wsa.writeOid(&asn1.Oid.ed25519);
            try ws.writeTlv(asn1.Tag.sequence, wsa.written());
            try ws.writeBitString(&pk);
        },
        .p256 => |pk| {
            try wsa.writeOid(&asn1.Oid.ec_public_key);
            try wsa.writeOid(&asn1.Oid.secp256r1);
            try ws.writeTlv(asn1.Tag.sequence, wsa.written());
            try ws.writeBitString(&pk);
        },
    }
    try wt.writeTlv(asn1.Tag.sequence, ws.written());

    // Extensions [3]
    var exts_inner: [512]u8 = undefined;
    var we = asn1.DerWriter.init(&exts_inner);

    // BasicConstraints
    {
        var bc_body: [16]u8 = undefined;
        var wbc = asn1.DerWriter.init(&bc_body);
        if (spec.is_ca) try wbc.writeTlv(asn1.Tag.boolean, &.{0xFF});
        if (spec.path_len) |pl| try wbc.writeSmallInt(pl);
        var bc_seq: [24]u8 = undefined;
        var wbcs = asn1.DerWriter.init(&bc_seq);
        try wbcs.writeTlv(asn1.Tag.sequence, wbc.written());

        var ext_b: [64]u8 = undefined;
        var wex = asn1.DerWriter.init(&ext_b);
        try wex.writeOid(&asn1.Oid.ext_basic_constraints);
        try wex.writeTlv(asn1.Tag.boolean, &.{0xFF});
        try wex.writeTlv(asn1.Tag.octet_string, wbcs.written());
        try we.writeTlv(asn1.Tag.sequence, wex.written());
    }

    // KeyUsage
    if (spec.key_usage_byte) |ku| {
        var ku_bs: [8]u8 = undefined;
        var wk = asn1.DerWriter.init(&ku_bs);
        try wk.writeBitString(&.{ku});
        var ext_b: [32]u8 = undefined;
        var wex = asn1.DerWriter.init(&ext_b);
        try wex.writeOid(&asn1.Oid.ext_key_usage);
        try wex.writeTlv(asn1.Tag.boolean, &.{0xFF});
        try wex.writeTlv(asn1.Tag.octet_string, wk.written());
        try we.writeTlv(asn1.Tag.sequence, wex.written());
    }

    // EKU
    if (spec.eku_server_auth) |srv| {
        var eku_in: [32]u8 = undefined;
        var wek = asn1.DerWriter.init(&eku_in);
        try wek.writeOid(if (srv) &asn1.Oid.eku_server_auth else &asn1.Oid.eku_client_auth);
        var eku_seq: [40]u8 = undefined;
        var weks = asn1.DerWriter.init(&eku_seq);
        try weks.writeTlv(asn1.Tag.sequence, wek.written());
        var ext_b: [64]u8 = undefined;
        var wex = asn1.DerWriter.init(&ext_b);
        try wex.writeOid(&asn1.Oid.ext_extended_key_usage);
        try wex.writeTlv(asn1.Tag.octet_string, weks.written());
        try we.writeTlv(asn1.Tag.sequence, wex.written());
    }

    // SAN
    if (spec.san_dns.len > 0 or spec.san_ipv4 != null) {
        var san_in: [256]u8 = undefined;
        var wsan = asn1.DerWriter.init(&san_in);
        for (spec.san_dns) |d| try wsan.writeTlv(asn1.Tag.ctx_primitive_2, d);
        if (spec.san_ipv4) |ip4| try wsan.writeTlv(asn1.Tag.ctx_primitive_7, &ip4);
        var san_seq: [280]u8 = undefined;
        var wsans = asn1.DerWriter.init(&san_seq);
        try wsans.writeTlv(asn1.Tag.sequence, wsan.written());
        var ext_b: [320]u8 = undefined;
        var wex = asn1.DerWriter.init(&ext_b);
        try wex.writeOid(&asn1.Oid.ext_subject_alt_name);
        try wex.writeTlv(asn1.Tag.octet_string, wsans.written());
        try we.writeTlv(asn1.Tag.sequence, wex.written());
    }

    if (spec.unknown_critical_ext) {
        var ext_b: [32]u8 = undefined;
        var wex = asn1.DerWriter.init(&ext_b);
        try wex.writeOid(&.{ 0x2A, 0x03, 0x04, 0x05 });
        try wex.writeTlv(asn1.Tag.boolean, &.{0xFF});
        try wex.writeTlv(asn1.Tag.octet_string, &.{0x01});
        try we.writeTlv(asn1.Tag.sequence, wex.written());
    }

    var exts_seq: [544]u8 = undefined;
    var wes = asn1.DerWriter.init(&exts_seq);
    try wes.writeTlv(asn1.Tag.sequence, we.written());
    try wt.writeTlv(asn1.Tag.ctx_constructed_3, wes.written());

    // Finalize TBS TLV
    var tbs_tlv: [1600]u8 = undefined;
    var wtbs = asn1.DerWriter.init(&tbs_tlv);
    try wtbs.writeTlv(asn1.Tag.sequence, wt.written());
    const tbs_bytes = wtbs.written();

    // Sign TBS
    var sig_buf: [72]u8 = undefined;
    const sig_bytes: []const u8 = switch (spec.issuer_signer) {
        .ed25519 => |seed| blk: {
            var s: [64]u8 = undefined;
            try prov.ed25519Sign(seed, tbs_bytes, &s);
            @memcpy(sig_buf[0..64], &s);
            break :blk sig_buf[0..64];
        },
        .p256 => |sk| try prov.ecdsaP256SignDer(sk, tbs_bytes, &sig_buf),
    };

    var cert_inner: [1800]u8 = undefined;
    var wc = asn1.DerWriter.init(&cert_inner);
    try wc.writeRaw(tbs_bytes);
    try wc.writeRaw(alg_der);
    try wc.writeBitString(sig_bytes);

    var wout = asn1.DerWriter.init(out);
    try wout.writeTlv(asn1.Tag.sequence, wc.written());
    return out[0..wout.pos];
}

test "Hostname & IPv4 SAN matching rules (RFC 6125/9525)" {
    try std.testing.expect(verify.matchDnsName("api.locked.cv", "API.LOCKED.CV"));
    try std.testing.expect(verify.matchDnsName("*.locked.cv", "ota.locked.cv"));
    try std.testing.expect(!verify.matchDnsName("*.locked.cv", "locked.cv"));
    try std.testing.expect(!verify.matchDnsName("*.locked.cv", "a.b.locked.cv"));
    try std.testing.expect(!verify.matchDnsName("*.cv", "locked.cv"));
    try std.testing.expect(!verify.matchDnsName("a*.locked.cv", "ab.locked.cv"));
    try std.testing.expect(!verify.matchDnsName("", "locked.cv"));

    const ip = verify.parseIpv4("192.168.10.42").?;
    try std.testing.expectEqualSlices(u8, &.{ 192, 168, 10, 42 }, &ip);
    try std.testing.expect(verify.parseIpv4("192.168.01.1") == null);
    try std.testing.expect(verify.parseIpv4("256.0.0.1") == null);
}

test "X.509 valid chains (Ed25519 + ECDSA-P256 + intermediate + wildcard + IPv4 + PEM)" {
    var rng = crypto.DeterministicRng.init(@splat(0x11));
    var prov = crypto.SoftwareProvider.init(&rng);
    const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);

    var root_seed: [32]u8 = undefined;
    var root_pk: [32]u8 = undefined;
    try prov.ed25519Keypair(&root_seed, &root_pk);

    var inter_sk: [32]u8 = undefined;
    var inter_pk: [65]u8 = undefined;
    try prov.p256Keypair(&inter_sk, &inter_pk);

    var leaf_sk: [32]u8 = undefined;
    var leaf_pk: [65]u8 = undefined;
    try prov.p256Keypair(&leaf_sk, &leaf_pk);

    var root_buf: [2048]u8 = undefined;
    const root_der = try buildCertDer(&prov, .{
        .serial = 1,
        .subject_cn = "RA8 Root CA",
        .issuer_cn = "RA8 Root CA",
        .subject_key = .{ .ed25519 = root_pk },
        .issuer_signer = .{ .ed25519 = root_seed },
        .is_ca = true,
        .path_len = 1,
        .key_usage_byte = 0x04,
    }, &root_buf);

    var inter_buf: [2048]u8 = undefined;
    const inter_der = try buildCertDer(&prov, .{
        .serial = 2,
        .subject_cn = "RA8 Intermediate CA",
        .issuer_cn = "RA8 Root CA",
        .subject_key = .{ .p256 = inter_pk },
        .issuer_signer = .{ .ed25519 = root_seed },
        .is_ca = true,
        .path_len = 0,
        .key_usage_byte = 0x04,
    }, &inter_buf);

    var leaf_buf: [2048]u8 = undefined;
    const leaf_der = try buildCertDer(&prov, .{
        .serial = 3,
        .subject_cn = "ota.locked.cv",
        .issuer_cn = "RA8 Intermediate CA",
        .subject_key = .{ .p256 = leaf_pk },
        .issuer_signer = .{ .p256 = inter_sk },
        .is_ca = false,
        .key_usage_byte = 0x80,
        .eku_server_auth = true,
        .san_dns = &.{ "*.locked.cv", "ota.ra8.local" },
        .san_ipv4 = .{ 10, 42, 0, 1 },
    }, &leaf_buf);

    var store: verify.TrustStore = .{};
    try store.addDer(root_der);

    const chain = [_][]const u8{ leaf_der, inter_der };
    const verified = try verify.verifyChain(&prov, &chain, &store, "firmware.locked.cv", now);
    try std.testing.expectEqual(@as(u8, 2), verified.version);
    _ = try verify.verifyChain(&prov, &chain, &store, "10.42.0.1", now);

    // PEM round-trip test.
    var b64_buf: [4096]u8 = undefined;
    const b64 = std.base64.standard.Encoder.encode(&b64_buf, root_der);
    var pem_buf: [4200]u8 = undefined;
    const pem = try std.fmt.bufPrint(&pem_buf, "-----BEGIN CERTIFICATE-----\n{s}\n-----END CERTIFICATE-----\n", .{b64});
    var decoded: [2048]u8 = undefined;
    const decoded_der = try x509.decodePemCert(pem, &decoded);
    try std.testing.expectEqualSlices(u8, root_der, decoded_der);
}

test "X.509 certificate chain failure modes (expired, mismatch, tampered, non-CA, pathLen, untrusted, critical ext)" {
    var rng = crypto.DeterministicRng.init(@splat(0x22));
    var prov = crypto.SoftwareProvider.init(&rng);
    const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);

    var root_seed: [32]u8 = undefined;
    var root_pk: [32]u8 = undefined;
    try prov.ed25519Keypair(&root_seed, &root_pk);

    var rogue_seed: [32]u8 = undefined;
    var rogue_pk: [32]u8 = undefined;
    try prov.ed25519Keypair(&rogue_seed, &rogue_pk);

    var leaf_seed: [32]u8 = undefined;
    var leaf_pk: [32]u8 = undefined;
    try prov.ed25519Keypair(&leaf_seed, &leaf_pk);

    var root_buf: [2048]u8 = undefined;
    const root_der = try buildCertDer(&prov, .{
        .serial = 1,
        .subject_cn = "RA8 Root CA",
        .issuer_cn = "RA8 Root CA",
        .subject_key = .{ .ed25519 = root_pk },
        .issuer_signer = .{ .ed25519 = root_seed },
        .is_ca = true,
        .path_len = 0,
        .key_usage_byte = 0x04,
    }, &root_buf);

    var store: verify.TrustStore = .{};
    try store.addDer(root_der);

    // 1. Expired leaf
    var exp_buf: [2048]u8 = undefined;
    const exp_der = try buildCertDer(&prov, .{
        .subject_cn = "ota.locked.cv",
        .issuer_cn = "RA8 Root CA",
        .not_before_utc = "240101000000Z",
        .not_after_utc = "250101000000Z",
        .subject_key = .{ .ed25519 = leaf_pk },
        .issuer_signer = .{ .ed25519 = root_seed },
        .san_dns = &.{"ota.locked.cv"},
    }, &exp_buf);
    try std.testing.expectError(verify.VerifyError.Expired, verify.verifyChain(&prov, &.{exp_der}, &store, "ota.locked.cv", now));

    // 2. Not yet valid leaf
    const before_time: i64 = try asn1.civilToUnix(2023, 1, 1, 0, 0, 0);
    try std.testing.expectError(verify.VerifyError.NotYetValid, verify.verifyChain(&prov, &.{exp_der}, &store, "ota.locked.cv", before_time));

    // 3. Valid cert checked against wrong hostname
    var ok_buf: [2048]u8 = undefined;
    const ok_der = try buildCertDer(&prov, .{
        .subject_cn = "ota.locked.cv",
        .issuer_cn = "RA8 Root CA",
        .subject_key = .{ .ed25519 = leaf_pk },
        .issuer_signer = .{ .ed25519 = root_seed },
        .san_dns = &.{"ota.locked.cv"},
    }, &ok_buf);
    try std.testing.expectError(verify.VerifyError.HostnameMismatch, verify.verifyChain(&prov, &.{ok_der}, &store, "evil.locked.cv", now));

    // 4. Tampered signature -> BadSignature
    var bad_sig_buf: [2048]u8 = undefined;
    @memcpy(bad_sig_buf[0..ok_der.len], ok_der);
    bad_sig_buf[ok_der.len - 1] ^= 0xFF;
    try std.testing.expectError(verify.VerifyError.BadSignature, verify.verifyChain(&prov, &.{bad_sig_buf[0..ok_der.len]}, &store, "ota.locked.cv", now));

    // 5. Untrusted issuer -> UntrustedRoot
    var untrusted_buf: [2048]u8 = undefined;
    const untrusted_der = try buildCertDer(&prov, .{
        .subject_cn = "ota.locked.cv",
        .issuer_cn = "Rogue CA",
        .subject_key = .{ .ed25519 = leaf_pk },
        .issuer_signer = .{ .ed25519 = rogue_seed },
        .san_dns = &.{"ota.locked.cv"},
    }, &untrusted_buf);
    try std.testing.expectError(verify.VerifyError.UntrustedRoot, verify.verifyChain(&prov, &.{untrusted_der}, &store, "ota.locked.cv", now));

    // 6. Non-CA intermediate -> NotACa
    var non_ca_buf: [2048]u8 = undefined;
    const non_ca_der = try buildCertDer(&prov, .{
        .subject_cn = "Sneaky Leaf",
        .issuer_cn = "RA8 Root CA",
        .subject_key = .{ .ed25519 = rogue_pk },
        .issuer_signer = .{ .ed25519 = root_seed },
        .is_ca = false,
    }, &non_ca_buf);
    var forged_leaf_buf: [2048]u8 = undefined;
    const forged_leaf_der = try buildCertDer(&prov, .{
        .subject_cn = "ota.locked.cv",
        .issuer_cn = "Sneaky Leaf",
        .subject_key = .{ .ed25519 = leaf_pk },
        .issuer_signer = .{ .ed25519 = rogue_seed },
        .san_dns = &.{"ota.locked.cv"},
    }, &forged_leaf_buf);
    try std.testing.expectError(verify.VerifyError.NotACa, verify.verifyChain(&prov, &.{ forged_leaf_der, non_ca_der }, &store, "ota.locked.cv", now));

    // 7. PathLenExceeded (root has path_len=0, intermediate inserted below it)
    var inter_buf: [2048]u8 = undefined;
    const inter_der = try buildCertDer(&prov, .{
        .subject_cn = "Mid CA",
        .issuer_cn = "RA8 Root CA",
        .subject_key = .{ .ed25519 = rogue_pk },
        .issuer_signer = .{ .ed25519 = root_seed },
        .is_ca = true,
        .key_usage_byte = 0x04,
    }, &inter_buf);
    var under_mid_buf: [2048]u8 = undefined;
    const under_mid_der = try buildCertDer(&prov, .{
        .subject_cn = "ota.locked.cv",
        .issuer_cn = "Mid CA",
        .subject_key = .{ .ed25519 = leaf_pk },
        .issuer_signer = .{ .ed25519 = rogue_seed },
        .san_dns = &.{"ota.locked.cv"},
    }, &under_mid_buf);
    try std.testing.expectError(verify.VerifyError.PathLenExceeded, verify.verifyChain(&prov, &.{ under_mid_der, inter_der }, &store, "ota.locked.cv", now));

    // 8. Missing serverAuth EKU -> MissingServerAuth
    var client_eku_buf: [2048]u8 = undefined;
    const client_eku_der = try buildCertDer(&prov, .{
        .subject_cn = "ota.locked.cv",
        .issuer_cn = "RA8 Root CA",
        .subject_key = .{ .ed25519 = leaf_pk },
        .issuer_signer = .{ .ed25519 = root_seed },
        .eku_server_auth = false,
        .san_dns = &.{"ota.locked.cv"},
    }, &client_eku_buf);
    try std.testing.expectError(verify.VerifyError.MissingServerAuth, verify.verifyChain(&prov, &.{client_eku_der}, &store, "ota.locked.cv", now));

    // 9. Unknown critical extension -> MalformedCertificate
    var crit_buf: [2048]u8 = undefined;
    const crit_der = try buildCertDer(&prov, .{
        .subject_cn = "ota.locked.cv",
        .issuer_cn = "RA8 Root CA",
        .subject_key = .{ .ed25519 = leaf_pk },
        .issuer_signer = .{ .ed25519 = root_seed },
        .san_dns = &.{"ota.locked.cv"},
        .unknown_critical_ext = true,
    }, &crit_buf);
    try std.testing.expectError(verify.VerifyError.MalformedCertificate, verify.verifyChain(&prov, &.{crit_der}, &store, "ota.locked.cv", now));

    // 10. Non-canonical DER length (0x81 0x05) rejected
    var noncanon = asn1.DerReader.init(&.{ 0x30, 0x81, 0x05, 0, 0, 0, 0, 0 });
    try std.testing.expectError(asn1.DerError.NonCanonicalDer, noncanon.next());
}
