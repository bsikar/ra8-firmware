//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding zero-allocation X.509 v3 certificate parser and bounded PEM decoder.

const std = @import("std");
const asn1 = @import("asn1.zig");

pub const ParseError = asn1.DerError || error{
    UnsupportedVersion,
    UnsupportedAlgorithm,
    AlgorithmMismatch,
    InvalidPublicKey,
    UnknownCriticalExtension,
    TooManySans,
    InvalidPem,
};

pub const SignatureAlgorithm = enum(u8) {
    ed25519,
    ecdsa_p256_sha256,
};

pub const PublicKey = union(enum) {
    ed25519: [32]u8,
    ecdsa_p256: [65]u8,
};

pub const max_san_dns: usize = 16;
pub const max_san_ips: usize = 4;

/// Parsed X.509 certificate view borrowing directly from its DER buffer (zero heap).
pub const Certificate = struct {
    der_raw: []const u8,
    tbs_raw: []const u8,
    version: u8,
    serial: []const u8,
    sig_alg: SignatureAlgorithm,
    issuer_raw: []const u8,
    issuer_cn: ?[]const u8,
    not_before: i64,
    not_after: i64,
    subject_raw: []const u8,
    subject_cn: ?[]const u8,
    pubkey: PublicKey,
    signature: []const u8,

    // Extensions
    has_basic_constraints: bool = false,
    is_ca: bool = false,
    path_len_constraint: ?u8 = null,

    has_key_usage: bool = false,
    ku_digital_signature: bool = false,
    ku_key_cert_sign: bool = false,

    has_eku: bool = false,
    eku_server_auth: bool = false,

    has_san: bool = false,
    san_dns: [max_san_dns][]const u8 = @splat(&.{}),
    san_dns_count: usize = 0,
    san_ips: [max_san_ips][]const u8 = @splat(&.{}),
    san_ip_count: usize = 0,

    pub fn sanDnsSlice(self: *const Certificate) []const []const u8 {
        return self.san_dns[0..self.san_dns_count];
    }

    pub fn sanIpSlice(self: *const Certificate) []const []const u8 {
        return self.san_ips[0..self.san_ip_count];
    }
};

fn parseSigAlgorithm(r: *asn1.DerReader) ParseError!SignatureAlgorithm {
    var seq = try r.readSequence();
    const oid = try seq.readOid();
    if (std.mem.eql(u8, oid, &asn1.Oid.ed25519)) {
        // RFC 8410 §3: Ed25519 AlgorithmIdentifier parameters MUST be absent.
        try seq.expectEnd();
        return .ed25519;
    }
    if (std.mem.eql(u8, oid, &asn1.Oid.ecdsa_with_sha256)) {
        // RFC 5758 §3.2: parameters MUST be omitted (some legacy emitters put NULL, reject trailing garbage).
        if (!seq.isEmpty()) {
            const param = try seq.next();
            if (param.tag != asn1.Tag.null_tag or param.value.len != 0) return ParseError.NonCanonicalDer;
            try seq.expectEnd();
        }
        return .ecdsa_p256_sha256;
    }
    return ParseError.UnsupportedAlgorithm;
}

fn parseSubjectPublicKeyInfo(r: *asn1.DerReader) ParseError!PublicKey {
    var spki = try r.readSequence();
    var alg = try spki.readSequence();
    const oid = try alg.readOid();

    if (std.mem.eql(u8, oid, &asn1.Oid.ed25519)) {
        try alg.expectEnd();
        const key_bits = try spki.readBitString();
        try spki.expectEnd();
        if (key_bits.len != 32) return ParseError.InvalidPublicKey;
        return .{ .ed25519 = key_bits[0..32].* };
    }

    if (std.mem.eql(u8, oid, &asn1.Oid.ec_public_key)) {
        const curve_oid = try alg.readOid();
        try alg.expectEnd();
        if (!std.mem.eql(u8, curve_oid, &asn1.Oid.secp256r1)) return ParseError.UnsupportedAlgorithm;
        const key_bits = try spki.readBitString();
        try spki.expectEnd();
        if (key_bits.len != 65 or key_bits[0] != 0x04) return ParseError.InvalidPublicKey;
        return .{ .ecdsa_p256 = key_bits[0..65].* };
    }

    return ParseError.UnsupportedAlgorithm;
}

/// Extracts CommonName (OID 2.5.4.3) from a DER Name sequence if present.
fn extractCommonName(name_value: []const u8) ParseError!?[]const u8 {
    var r = asn1.DerReader.init(name_value);
    var found_cn: ?[]const u8 = null;
    while (!r.isEmpty()) {
        const rdn_tlv = try r.expectTag(asn1.Tag.set);
        var set_r = rdn_tlv.reader();
        while (!set_r.isEmpty()) {
            var atv = try set_r.readSequence();
            const oid = try atv.readOid();
            const val = try atv.next();
            try atv.expectEnd();
            if (std.mem.eql(u8, oid, &asn1.Oid.common_name)) {
                if (val.tag == asn1.Tag.utf8_string or
                    val.tag == asn1.Tag.printable_string or
                    val.tag == asn1.Tag.ia5_string or
                    val.tag == asn1.Tag.teletex_string)
                {
                    found_cn = val.value;
                }
            }
        }
    }
    return found_cn;
}

fn parseBasicConstraints(cert: *Certificate, ext_val: []const u8) ParseError!void {
    cert.has_basic_constraints = true;
    var outer = asn1.DerReader.init(ext_val);
    var r = try outer.readSequence();
    try outer.expectEnd();
    if (!r.isEmpty() and r.peekTag() == asn1.Tag.boolean) {
        cert.is_ca = try r.readBoolean();
    }
    if (!r.isEmpty() and r.peekTag() == asn1.Tag.integer) {
        const pl = try r.readSmallNonNegativeInt();
        cert.path_len_constraint = if (pl > 255) 255 else @intCast(pl);
    }
    try r.expectEnd();
}

fn parseKeyUsage(cert: *Certificate, ext_val: []const u8) ParseError!void {
    cert.has_key_usage = true;
    var r = asn1.DerReader.init(ext_val);
    const bs = try r.readBitStringRaw();
    try r.expectEnd();
    if (bs.bytes.len >= 1) {
        // RFC 5280 §4.2.1.3: bit 0 (MSB 0x80) = digitalSignature, bit 5 (0x04) = keyCertSign.
        cert.ku_digital_signature = (bs.bytes[0] & 0x80) != 0;
        cert.ku_key_cert_sign = (bs.bytes[0] & 0x04) != 0;
    }
}

fn parseExtendedKeyUsage(cert: *Certificate, ext_val: []const u8) ParseError!void {
    cert.has_eku = true;
    var outer = asn1.DerReader.init(ext_val);
    var r = try outer.readSequence();
    try outer.expectEnd();
    while (!r.isEmpty()) {
        const oid = try r.readOid();
        if (std.mem.eql(u8, oid, &asn1.Oid.eku_server_auth)) {
            cert.eku_server_auth = true;
        }
    }
}

fn parseSan(cert: *Certificate, ext_val: []const u8) ParseError!void {
    cert.has_san = true;
    var outer = asn1.DerReader.init(ext_val);
    var r = try outer.readSequence();
    try outer.expectEnd();
    while (!r.isEmpty()) {
        const entry = try r.next();
        if (entry.tag == asn1.Tag.ctx_primitive_2) {
            if (cert.san_dns_count >= max_san_dns) return ParseError.TooManySans;
            cert.san_dns[cert.san_dns_count] = entry.value;
            cert.san_dns_count += 1;
        } else if (entry.tag == asn1.Tag.ctx_primitive_7) {
            if (entry.value.len == 4 or entry.value.len == 16) {
                if (cert.san_ip_count >= max_san_ips) return ParseError.TooManySans;
                cert.san_ips[cert.san_ip_count] = entry.value;
                cert.san_ip_count += 1;
            }
        }
    }
}

fn parseExtensions(cert: *Certificate, ext_wrapper: []const u8) ParseError!void {
    var top = asn1.DerReader.init(ext_wrapper);
    var exts = try top.readSequence();
    try top.expectEnd();

    while (!exts.isEmpty()) {
        var ext = try exts.readSequence();
        const oid = try ext.readOid();
        var critical = false;
        if (ext.peekTag() == asn1.Tag.boolean) {
            critical = try ext.readBoolean();
        }
        const val = try ext.readOctetString();
        try ext.expectEnd();

        if (std.mem.eql(u8, oid, &asn1.Oid.ext_basic_constraints)) {
            try parseBasicConstraints(cert, val);
        } else if (std.mem.eql(u8, oid, &asn1.Oid.ext_key_usage)) {
            try parseKeyUsage(cert, val);
        } else if (std.mem.eql(u8, oid, &asn1.Oid.ext_extended_key_usage)) {
            try parseExtendedKeyUsage(cert, val);
        } else if (std.mem.eql(u8, oid, &asn1.Oid.ext_subject_alt_name)) {
            try parseSan(cert, val);
        } else if (std.mem.eql(u8, oid, &asn1.Oid.ext_subject_key_id) or
            std.mem.eql(u8, oid, &asn1.Oid.ext_authority_key_id))
        {
            // Recognized informational extensions; no constraint enforcement needed here.
        } else if (critical) {
            return ParseError.UnknownCriticalExtension;
        }
    }
}

/// Parses a single DER-encoded X.509 certificate without heap allocation.
pub fn parseDer(der: []const u8) ParseError!Certificate {
    var root = asn1.DerReader.init(der);
    var cert_seq = try root.readSequence();
    try root.expectEnd();

    const tbs_tlv = try cert_seq.expectTag(asn1.Tag.sequence);
    const outer_sig_alg = try parseSigAlgorithm(&cert_seq);
    const signature = try cert_seq.readBitString();
    try cert_seq.expectEnd();

    var tbs = tbs_tlv.reader();

    // Optional explicit [0] version (default v1 = 0).
    var version: u8 = 0;
    if (tbs.peekTag() == asn1.Tag.ctx_constructed_0) {
        const ver_tlv = try tbs.next();
        var ver_r = ver_tlv.reader();
        const v = try ver_r.readSmallNonNegativeInt();
        try ver_r.expectEnd();
        if (v > 2) return ParseError.UnsupportedVersion;
        version = @intCast(v);
    }

    const serial = try tbs.readIntegerBytes();
    const tbs_sig_alg = try parseSigAlgorithm(&tbs);
    if (tbs_sig_alg != outer_sig_alg) return ParseError.AlgorithmMismatch;

    const issuer_tlv = try tbs.expectTag(asn1.Tag.sequence);
    const issuer_cn = try extractCommonName(issuer_tlv.value);

    var validity = try tbs.readSequence();
    const not_before = try validity.readTime();
    const not_after = try validity.readTime();
    try validity.expectEnd();

    const subject_tlv = try tbs.expectTag(asn1.Tag.sequence);
    const subject_cn = try extractCommonName(subject_tlv.value);

    const pubkey = try parseSubjectPublicKeyInfo(&tbs);

    var cert = Certificate{
        .der_raw = der,
        .tbs_raw = tbs_tlv.raw,
        .version = version,
        .serial = serial,
        .sig_alg = outer_sig_alg,
        .issuer_raw = issuer_tlv.raw,
        .issuer_cn = issuer_cn,
        .not_before = not_before,
        .not_after = not_after,
        .subject_raw = subject_tlv.raw,
        .subject_cn = subject_cn,
        .pubkey = pubkey,
        .signature = signature,
    };

    // Skip optional issuerUniqueID [1] (0x81) and subjectUniqueID [2] (0x82), parse extensions [3] (0xA3).
    while (!tbs.isEmpty()) {
        const opt = try tbs.next();
        if (opt.tag == asn1.Tag.ctx_constructed_3) {
            if (version < 2) return ParseError.UnsupportedVersion;
            try parseExtensions(&cert, opt.value);
            try tbs.expectEnd();
            break;
        } else if (opt.tag == 0x81 or opt.tag == 0x82) {
            if (version < 1) return ParseError.UnsupportedVersion;
        } else {
            return ParseError.UnexpectedTag;
        }
    }

    return cert;
}

/// Bounded zero-allocation PEM certificate decoder (`-----BEGIN CERTIFICATE-----`).
pub fn decodePemCert(pem: []const u8, out_der: []u8) ParseError![]u8 {
    const begin_marker = "-----BEGIN CERTIFICATE-----";
    const end_marker = "-----END CERTIFICATE-----";

    const start_idx = std.mem.indexOf(u8, pem, begin_marker) orelse return ParseError.InvalidPem;
    const after_begin = start_idx + begin_marker.len;
    const end_idx = std.mem.indexOfPos(u8, pem, after_begin, end_marker) orelse return ParseError.InvalidPem;
    const body = pem[after_begin..end_idx];

    // Strip ASCII whitespace into a bounded scratch line chunk and decode base64.
    var out_pos: usize = 0;
    var quad: [4]u8 = undefined;
    var qlen: usize = 0;
    for (body) |ch| {
        if (ch == ' ' or ch == '\t' or ch == '\r' or ch == '\n') continue;
        quad[qlen] = ch;
        qlen += 1;
        if (qlen == 4) {
            const decoded_len = std.base64.standard.Decoder.calcSizeForSlice(&quad) catch return ParseError.InvalidPem;
            if (out_pos + decoded_len > out_der.len) return ParseError.BufferTooSmall;
            std.base64.standard.Decoder.decode(out_der[out_pos .. out_pos + decoded_len], &quad) catch
                return ParseError.InvalidPem;
            out_pos += decoded_len;
            qlen = 0;
        }
    }
    if (qlen != 0 or out_pos == 0) return ParseError.InvalidPem;
    return out_der[0..out_pos];
}
