//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding X.509 v3 certificate chain, hostname/SAN, and Ed25519/ECDSA-P256
//! cryptographic signature verifier. Zero heap allocation.

const std = @import("std");
const x509 = @import("x509.zig");

pub const VerifyError = error{
    EmptyChain,
    ChainTooLong,
    MalformedCertificate,
    UnsupportedAlgorithm,
    Expired,
    NotYetValid,
    HostnameMismatch,
    UntrustedRoot,
    IssuerMismatch,
    BadSignature,
    NotACa,
    PathLenExceeded,
    MissingKeyUsage,
    MissingServerAuth,
    MissingClientAuth,
    NameConstraintViolation,
    TrustStoreFull,
};

pub const VerifyPurpose = enum(u8) {
    server_auth = 0,
    client_auth = 1,
};

pub const max_chain_depth: usize = 4;
pub const max_trust_anchors: usize = 8;

/// Fixed-capacity root CA trust store (zero heap allocation).
pub const TrustStore = struct {
    anchors: [max_trust_anchors]?x509.Certificate = @splat(null),
    count: usize = 0,

    pub fn resetInPlace(self: *TrustStore) void {
        for (&self.anchors) |*slot| slot.* = null;
        self.count = 0;
    }

    pub fn addDer(self: *TrustStore, der: []const u8) VerifyError!void {
        if (self.count >= max_trust_anchors) return VerifyError.TrustStoreFull;
        const cert = x509.parseDer(der) catch return VerifyError.MalformedCertificate;
        self.anchors[self.count] = cert;
        self.count += 1;
    }

    pub fn findBySubject(self: *const TrustStore, subject_raw: []const u8) ?*const x509.Certificate {
        for (self.anchors[0..self.count]) |*slot| {
            if (slot.*) |*anchor| {
                if (std.mem.eql(u8, anchor.subject_raw, subject_raw)) return anchor;
            }
        }
        return null;
    }
};

fn asciiLower(ch: u8) u8 {
    return if (ch >= 'A' and ch <= 'Z') ch + 32 else ch;
}

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| {
        if (asciiLower(x) != asciiLower(y)) return false;
    }
    return true;
}

/// RFC 6125 / RFC 9525 strict DNS hostname match (single leftmost-label wildcard only).
pub fn matchDnsName(pattern: []const u8, host: []const u8) bool {
    if (pattern.len == 0 or host.len == 0) return false;
    if (pattern[0] == '.' or host[0] == '.' or pattern[pattern.len - 1] == '.' or host[host.len - 1] == '.') {
        return false;
    }
    // Reject embedded NUL or whitespace.
    for (pattern) |ch| if (ch <= 0x20 or ch >= 0x7F) return false;
    for (host) |ch| if (ch <= 0x20 or ch >= 0x7F) return false;

    if (std.mem.indexOfScalar(u8, pattern, '*') == null) {
        return eqlIgnoreCase(pattern, host);
    }

    // Wildcard MUST be the entire leftmost label: "*.<rest>" and <rest> MUST have >= 1 dot.
    if (pattern.len < 5 or pattern[0] != '*' or pattern[1] != '.') return false;
    const suffix = pattern[1..]; // includes leading '.'
    if (std.mem.indexOfScalar(u8, suffix[1..], '*') != null) return false;
    if (std.mem.indexOfScalar(u8, suffix[1..], '.') == null) return false; // reject "*.com"

    // Host must have a non-empty single label before the first dot, and the remainder must match suffix.
    const first_dot = std.mem.indexOfScalar(u8, host, '.') orelse return false;
    if (first_dot == 0) return false;
    return eqlIgnoreCase(suffix, host[first_dot..]);
}

/// Parses an IPv4 dotted-quad literal into 4 bytes if valid.
pub fn parseIpv4(host: []const u8) ?[4]u8 {
    var out: [4]u8 = undefined;
    var octet: usize = 0;
    var i: usize = 0;
    while (octet < 4) : (octet += 1) {
        if (i >= host.len) return null;
        var val: u32 = 0;
        var digits: usize = 0;
        const start = i;
        while (i < host.len and host[i] != '.') : (i += 1) {
            if (host[i] < '0' or host[i] > '9') return null;
            val = val * 10 + (host[i] - '0');
            digits += 1;
            if (digits > 3 or val > 255) return null;
        }
        if (digits == 0) return null;
        if (digits > 1 and host[start] == '0') return null; // reject leading zeros
        out[octet] = @intCast(val);
        if (octet < 3) {
            if (i >= host.len or host[i] != '.') return null;
            i += 1;
        } else if (i != host.len) {
            return null;
        }
    }
    return out;
}

/// Parses an IPv6 literal (with optional `::` compression, optional `[...]` brackets) into 16 bytes.
pub fn parseIpv6(raw_host: []const u8) ?[16]u8 {
    var host = raw_host;
    if (host.len >= 2 and host[0] == '[' and host[host.len - 1] == ']') {
        host = host[1 .. host.len - 1];
    }
    if (host.len < 2 or std.mem.indexOfScalar(u8, host, ':') == null) return null;

    var head: [8]u16 = @splat(0);
    var head_len: usize = 0;
    var tail: [8]u16 = @splat(0);
    var tail_len: usize = 0;
    var saw_compress = false;

    var i: usize = 0;
    if (host.len >= 2 and host[0] == ':' and host[1] == ':') {
        saw_compress = true;
        i = 2;
        if (i == host.len) return @splat(0);
    } else if (host[0] == ':') {
        return null;
    }

    while (i < host.len) {
        var val: u32 = 0;
        var digits: usize = 0;
        while (i < host.len and host[i] != ':') : (i += 1) {
            const ch = host[i];
            const nib: u32 = if (ch >= '0' and ch <= '9')
                ch - '0'
            else if (ch >= 'a' and ch <= 'f')
                10 + (ch - 'a')
            else if (ch >= 'A' and ch <= 'F')
                10 + (ch - 'A')
            else
                return null;
            val = (val << 4) | nib;
            digits += 1;
            if (digits > 4) return null;
        }
        if (digits == 0) return null;

        if (!saw_compress) {
            if (head_len >= 8) return null;
            head[head_len] = @intCast(val);
            head_len += 1;
        } else {
            if (tail_len >= 8) return null;
            tail[tail_len] = @intCast(val);
            tail_len += 1;
        }

        if (i < host.len) {
            if (host[i] != ':') return null;
            i += 1;
            if (i == host.len) return null;
            if (host[i] == ':') {
                if (saw_compress) return null;
                saw_compress = true;
                i += 1;
                if (i == host.len) break;
            }
        }
    }

    var groups: [8]u16 = @splat(0);
    if (!saw_compress) {
        if (head_len != 8) return null;
        groups = head;
    } else {
        if (head_len + tail_len >= 8) return null;
        for (0..head_len) |idx| groups[idx] = head[idx];
        const tail_start = 8 - tail_len;
        for (0..tail_len) |idx| groups[tail_start + idx] = tail[idx];
    }

    var out: [16]u8 = undefined;
    for (groups, 0..) |g, idx| {
        std.mem.writeInt(u16, out[idx * 2 ..][0..2], g, .big);
    }
    return out;
}

/// Matches a target hostname (DNS, IPv4, or IPv6 literal) against a leaf certificate's SANs
/// (falling back to Subject CN only when no SAN extension is present).
pub fn matchCertificateHost(cert: *const x509.Certificate, hostname: []const u8) bool {
    if (parseIpv4(hostname)) |ip4| {
        for (cert.sanIpSlice()) |san_ip| {
            if (san_ip.len == 4 and std.mem.eql(u8, san_ip, &ip4)) return true;
        }
        return false;
    }
    if (parseIpv6(hostname)) |ip6| {
        for (cert.sanIpSlice()) |san_ip| {
            if (san_ip.len == 16 and std.mem.eql(u8, san_ip, &ip6)) return true;
        }
        return false;
    }

    if (cert.has_san) {
        for (cert.sanDnsSlice()) |dns| {
            if (matchDnsName(dns, hostname)) return true;
        }
        return false;
    }

    if (cert.subject_cn) |cn| {
        return matchDnsName(cn, hostname);
    }
    return false;
}

/// RFC 5280 §4.2.1.10 DNS NameConstraint matching.
pub fn matchDnsConstraint(constraint: []const u8, dns_name: []const u8) bool {
    if (constraint.len == 0) return true;
    var name = dns_name;
    const is_wildcard = name.len >= 2 and name[0] == '*' and name[1] == '.';
    if (is_wildcard) {
        name = name[2..];
    }
    if (name.len == 0) return false;

    if (constraint[0] == '.') {
        if (is_wildcard and eqlIgnoreCase(name, constraint[1..])) return true;
        if (name.len <= constraint.len) return false;
        return eqlIgnoreCase(name[name.len - constraint.len ..], constraint);
    }
    if (eqlIgnoreCase(name, constraint)) return true;
    if (name.len > constraint.len + 1 and name[name.len - constraint.len - 1] == '.') {
        return eqlIgnoreCase(name[name.len - constraint.len ..], constraint);
    }
    return false;
}

fn wildcardIntersectsExcluded(dns_name: []const u8, excluded: []const u8) bool {
    if (dns_name.len < 3 or dns_name[0] != '*' or dns_name[1] != '.') return false;
    if (excluded.len == 0) return true;
    if (excluded[0] == '.') return false;
    return matchDnsName(dns_name, excluded);
}

/// RFC 5280 §4.2.1.10 IP NameConstraint matching (addr || mask, 8 bytes IPv4 or 32 bytes IPv6).
pub fn matchIpConstraint(constraint: []const u8, ip: []const u8) bool {
    if (constraint.len != ip.len * 2) return false;
    const net = constraint[0..ip.len];
    const mask = constraint[ip.len..];
    for (0..ip.len) |i| {
        if ((ip[i] & mask[i]) != (net[i] & mask[i])) return false;
    }
    return true;
}

fn checkNameConstraints(ca: *const x509.Certificate, leaf: *const x509.Certificate) VerifyError!void {
    if (!ca.has_name_constraints) return;
    const perm_dns = ca.ncPermittedDnsSlice();
    const excl_dns = ca.ncExcludedDnsSlice();
    const perm_ips = ca.ncPermittedIpSlice();
    const excl_ips = ca.ncExcludedIpSlice();

    if (leaf.has_san) {
        for (leaf.sanDnsSlice()) |dns| {
            if (perm_dns.len > 0) {
                var ok = false;
                for (perm_dns) |p| {
                    if (matchDnsConstraint(p, dns)) {
                        ok = true;
                        break;
                    }
                }
                if (!ok) return VerifyError.NameConstraintViolation;
            }
            for (excl_dns) |e| {
                if (matchDnsConstraint(e, dns) or wildcardIntersectsExcluded(dns, e)) return VerifyError.NameConstraintViolation;
            }
        }
    } else if (leaf.subject_cn) |cn| {
        if (parseIpv4(cn) == null and parseIpv6(cn) == null) {
            if (perm_dns.len > 0) {
                var ok = false;
                for (perm_dns) |p| {
                    if (matchDnsConstraint(p, cn)) {
                        ok = true;
                        break;
                    }
                }
                if (!ok) return VerifyError.NameConstraintViolation;
            }
            for (excl_dns) |e| {
                if (matchDnsConstraint(e, cn) or wildcardIntersectsExcluded(cn, e)) return VerifyError.NameConstraintViolation;
            }
        }
    }

    for (leaf.sanIpSlice()) |ip| {
        var has_family_perm = false;
        var matched_perm = false;
        for (perm_ips) |p| {
            if (p.len == ip.len * 2) {
                has_family_perm = true;
                if (matchIpConstraint(p, ip)) matched_perm = true;
            }
        }
        if (has_family_perm and !matched_perm) return VerifyError.NameConstraintViolation;
        for (excl_ips) |e| {
            if (matchIpConstraint(e, ip)) return VerifyError.NameConstraintViolation;
        }
    }
}

fn checkEkuPurpose(cert: *const x509.Certificate, purpose: VerifyPurpose) VerifyError!void {
    if (!cert.has_eku or cert.eku_any) return;
    switch (purpose) {
        .server_auth => if (!cert.eku_server_auth) return VerifyError.MissingServerAuth,
        .client_auth => if (!cert.eku_client_auth) return VerifyError.MissingClientAuth,
    }
}

/// Verifies `child`'s cryptographic signature using `issuer`'s public key.
pub fn verifySignature(provider: anytype, child: *const x509.Certificate, issuer: *const x509.Certificate) VerifyError!void {
    switch (child.sig_alg) {
        .ed25519 => {
            const pk = switch (issuer.pubkey) {
                .ed25519 => |k| k,
                else => return VerifyError.BadSignature,
            };
            if (child.signature.len != 64) return VerifyError.BadSignature;
            provider.ed25519Verify(pk, child.tbs_raw, child.signature[0..64].*) catch
                return VerifyError.BadSignature;
        },
        .ecdsa_p256_sha256 => {
            const pk = switch (issuer.pubkey) {
                .ecdsa_p256 => |k| k,
                else => return VerifyError.BadSignature,
            };
            provider.ecdsaP256VerifyDer(&pk, child.tbs_raw, child.signature) catch
                return VerifyError.BadSignature;
        },
    }
}

fn checkValidityWindow(cert: *const x509.Certificate, now_unix: i64) VerifyError!void {
    if (now_unix < cert.not_before) return VerifyError.NotYetValid;
    if (now_unix > cert.not_after) return VerifyError.Expired;
}

/// Verifies a DER certificate chain (`chain_ders[0]` = leaf, followed by optional intermediates)
/// against `trust_store`, optional `hostname`, and `now_unix` timestamp for server authentication.
/// Returns the parsed leaf `Certificate` on success.
pub fn verifyChain(
    provider: anytype,
    chain_ders: []const []const u8,
    trust_store: *const TrustStore,
    hostname: ?[]const u8,
    now_unix: i64,
) VerifyError!x509.Certificate {
    return verifyChainWithPurpose(provider, chain_ders, trust_store, hostname, now_unix, .server_auth);
}

/// Verifies a DER certificate chain for an explicit TLS purpose (`.server_auth` or `.client_auth`),
/// enforcing BasicConstraints, pathLenConstraint, KeyUsage, EKU intersection, NameConstraints, and SANs.
pub fn verifyChainWithPurpose(
    provider: anytype,
    chain_ders: []const []const u8,
    trust_store: *const TrustStore,
    hostname: ?[]const u8,
    now_unix: i64,
    purpose: VerifyPurpose,
) VerifyError!x509.Certificate {
    if (chain_ders.len == 0) return VerifyError.EmptyChain;
    if (chain_ders.len > max_chain_depth) return VerifyError.ChainTooLong;

    const leaf_cert = x509.parseDer(chain_ders[0]) catch return VerifyError.MalformedCertificate;
    try checkValidityWindow(&leaf_cert, now_unix);

    // Leaf policy checks: hostname, EKU (if present), KeyUsage digitalSignature (if present).
    if (hostname) |host| {
        if (!matchCertificateHost(&leaf_cert, host)) return VerifyError.HostnameMismatch;
    }
    try checkEkuPurpose(&leaf_cert, purpose);
    if (leaf_cert.has_key_usage and !leaf_cert.ku_digital_signature) return VerifyError.MissingKeyUsage;

    // Walk up from leaf toward a trust anchor, keeping only current and issuer parsed on stack.
    var cur_cert = leaf_cert;
    var idx: usize = 0;
    while (idx < chain_ders.len) : (idx += 1) {
        const cur = &cur_cert;
        const intermediates_below: usize = idx;

        // Check if `cur` is directly issued by (or pinned as) a trust anchor in `trust_store`.
        var last_anchor_err: ?VerifyError = null;
        for (trust_store.anchors[0..trust_store.count]) |*slot| {
            if (slot.*) |*anchor| {
                if (std.mem.eql(u8, cur.issuer_raw, anchor.subject_raw)) {
                    checkValidityWindow(anchor, now_unix) catch |err| {
                        last_anchor_err = err;
                        continue;
                    };
                    const exact_pinned = (idx == 0 and std.mem.eql(u8, cur.der_raw, anchor.der_raw));
                    if (!exact_pinned) {
                        if (!anchor.is_ca) {
                            last_anchor_err = VerifyError.NotACa;
                            continue;
                        }
                        if (anchor.has_key_usage and !anchor.ku_key_cert_sign) {
                            last_anchor_err = VerifyError.MissingKeyUsage;
                            continue;
                        }
                        checkEkuPurpose(anchor, purpose) catch |err| {
                            last_anchor_err = err;
                            continue;
                        };
                        if (anchor.path_len_constraint) |max_pl| {
                            if (intermediates_below > max_pl) {
                                last_anchor_err = VerifyError.PathLenExceeded;
                                continue;
                            }
                        }
                        checkNameConstraints(anchor, &leaf_cert) catch |err| {
                            last_anchor_err = err;
                            continue;
                        };
                    }
                    verifySignature(provider, cur, anchor) catch |err| {
                        last_anchor_err = err;
                        continue;
                    };
                    return leaf_cert;
                }
            }
        }

        // Otherwise, verify against the next certificate in the presented chain.
        if (idx + 1 >= chain_ders.len) {
            return last_anchor_err orelse VerifyError.UntrustedRoot;
        }
        const issuer = x509.parseDer(chain_ders[idx + 1]) catch return VerifyError.MalformedCertificate;
        if (!std.mem.eql(u8, cur.issuer_raw, issuer.subject_raw)) {
            return last_anchor_err orelse VerifyError.IssuerMismatch;
        }
        try checkValidityWindow(&issuer, now_unix);
        if (!issuer.is_ca) return VerifyError.NotACa;
        if (issuer.has_key_usage and !issuer.ku_key_cert_sign) return VerifyError.MissingKeyUsage;
        try checkEkuPurpose(&issuer, purpose);
        if (issuer.path_len_constraint) |max_pl| {
            if (intermediates_below > max_pl) return VerifyError.PathLenExceeded;
        }
        try checkNameConstraints(&issuer, &leaf_cert);
        try verifySignature(provider, cur, &issuer);
        cur_cert = issuer;
    }

    return VerifyError.UntrustedRoot;
}

test {
    _ = x509_tests;
}

const x509_tests = struct {
    const asn1 = @import("asn1.zig");
    const crypto = @import("crypto.zig");
    const verify = @import("x509_verify.zig");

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
        eku_any: bool = false,
        san_dns: []const []const u8 = &.{},
        san_ipv4: ?[4]u8 = null,
        san_ipv6: ?[16]u8 = null,
        nc_permitted_dns: []const []const u8 = &.{},
        nc_excluded_dns: []const []const u8 = &.{},
        nc_permitted_ipv4: []const [8]u8 = &.{},
        nc_excluded_ipv4: []const [8]u8 = &.{},
        duplicate_bc: bool = false,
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
        var exts_inner: [768]u8 = undefined;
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

        if (spec.duplicate_bc) {
            var bc_seq: [8]u8 = undefined;
            var wbcs = asn1.DerWriter.init(&bc_seq);
            try wbcs.writeTlv(asn1.Tag.sequence, &.{});
            var ext_b: [32]u8 = undefined;
            var wex = asn1.DerWriter.init(&ext_b);
            try wex.writeOid(&asn1.Oid.ext_basic_constraints);
            try wex.writeTlv(asn1.Tag.octet_string, wbcs.written());
            try we.writeTlv(asn1.Tag.sequence, wex.written());
        }

        // EKU
        if (spec.eku_server_auth != null or spec.eku_any) {
            var eku_in: [48]u8 = undefined;
            var wek = asn1.DerWriter.init(&eku_in);
            if (spec.eku_server_auth) |srv| {
                try wek.writeOid(if (srv) &asn1.Oid.eku_server_auth else &asn1.Oid.eku_client_auth);
            }
            if (spec.eku_any) {
                try wek.writeOid(&asn1.Oid.eku_any);
            }
            var eku_seq: [56]u8 = undefined;
            var weks = asn1.DerWriter.init(&eku_seq);
            try weks.writeTlv(asn1.Tag.sequence, wek.written());
            var ext_b: [72]u8 = undefined;
            var wex = asn1.DerWriter.init(&ext_b);
            try wex.writeOid(&asn1.Oid.ext_extended_key_usage);
            try wex.writeTlv(asn1.Tag.octet_string, weks.written());
            try we.writeTlv(asn1.Tag.sequence, wex.written());
        }

        // SAN
        if (spec.san_dns.len > 0 or spec.san_ipv4 != null or spec.san_ipv6 != null) {
            var san_in: [256]u8 = undefined;
            var wsan = asn1.DerWriter.init(&san_in);
            for (spec.san_dns) |d| try wsan.writeTlv(asn1.Tag.ctx_primitive_2, d);
            if (spec.san_ipv4) |ip4| try wsan.writeTlv(asn1.Tag.ctx_primitive_7, &ip4);
            if (spec.san_ipv6) |ip6| try wsan.writeTlv(asn1.Tag.ctx_primitive_7, &ip6);
            var san_seq: [280]u8 = undefined;
            var wsans = asn1.DerWriter.init(&san_seq);
            try wsans.writeTlv(asn1.Tag.sequence, wsan.written());
            var ext_b: [320]u8 = undefined;
            var wex = asn1.DerWriter.init(&ext_b);
            try wex.writeOid(&asn1.Oid.ext_subject_alt_name);
            try wex.writeTlv(asn1.Tag.octet_string, wsans.written());
            try we.writeTlv(asn1.Tag.sequence, wex.written());
        }

        // NameConstraints
        if (spec.nc_permitted_dns.len > 0 or spec.nc_excluded_dns.len > 0 or
            spec.nc_permitted_ipv4.len > 0 or spec.nc_excluded_ipv4.len > 0)
        {
            var nc_in: [256]u8 = undefined;
            var wnc = asn1.DerWriter.init(&nc_in);
            if (spec.nc_permitted_dns.len > 0 or spec.nc_permitted_ipv4.len > 0) {
                var sub_in: [192]u8 = undefined;
                var wsub = asn1.DerWriter.init(&sub_in);
                for (spec.nc_permitted_dns) |d| {
                    var gs_in: [96]u8 = undefined;
                    var wgs = asn1.DerWriter.init(&gs_in);
                    try wgs.writeTlv(asn1.Tag.ctx_primitive_2, d);
                    try wsub.writeTlv(asn1.Tag.sequence, wgs.written());
                }
                for (spec.nc_permitted_ipv4) |ipm| {
                    var gs_in: [32]u8 = undefined;
                    var wgs = asn1.DerWriter.init(&gs_in);
                    try wgs.writeTlv(asn1.Tag.ctx_primitive_7, &ipm);
                    try wsub.writeTlv(asn1.Tag.sequence, wgs.written());
                }
                try wnc.writeTlv(asn1.Tag.ctx_constructed_0, wsub.written());
            }
            if (spec.nc_excluded_dns.len > 0 or spec.nc_excluded_ipv4.len > 0) {
                var sub_in: [192]u8 = undefined;
                var wsub = asn1.DerWriter.init(&sub_in);
                for (spec.nc_excluded_dns) |d| {
                    var gs_in: [96]u8 = undefined;
                    var wgs = asn1.DerWriter.init(&gs_in);
                    try wgs.writeTlv(asn1.Tag.ctx_primitive_2, d);
                    try wsub.writeTlv(asn1.Tag.sequence, wgs.written());
                }
                for (spec.nc_excluded_ipv4) |ipm| {
                    var gs_in: [32]u8 = undefined;
                    var wgs = asn1.DerWriter.init(&gs_in);
                    try wgs.writeTlv(asn1.Tag.ctx_primitive_7, &ipm);
                    try wsub.writeTlv(asn1.Tag.sequence, wgs.written());
                }
                try wnc.writeTlv(asn1.Tag.ctx_constructed_1, wsub.written());
            }
            var nc_seq: [280]u8 = undefined;
            var wncs = asn1.DerWriter.init(&nc_seq);
            try wncs.writeTlv(asn1.Tag.sequence, wnc.written());
            var ext_b: [320]u8 = undefined;
            var wex = asn1.DerWriter.init(&ext_b);
            try wex.writeOid(&asn1.Oid.ext_name_constraints);
            try wex.writeTlv(asn1.Tag.boolean, &.{0xFF});
            try wex.writeTlv(asn1.Tag.octet_string, wncs.written());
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

        var exts_seq: [800]u8 = undefined;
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
        try std.testing.expect(verify.matchDnsName("api.example.com", "API.EXAMPLE.COM"));
        try std.testing.expect(verify.matchDnsName("*.example.com", "ota.example.com"));
        try std.testing.expect(!verify.matchDnsName("*.example.com", "example.com"));
        try std.testing.expect(!verify.matchDnsName("*.example.com", "a.b.example.com"));
        try std.testing.expect(!verify.matchDnsName("*.cv", "example.com"));
        try std.testing.expect(!verify.matchDnsName("a*.example.com", "ab.example.com"));
        try std.testing.expect(!verify.matchDnsName("", "example.com"));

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
            .subject_cn = "ota.example.com",
            .issuer_cn = "RA8 Intermediate CA",
            .subject_key = .{ .p256 = leaf_pk },
            .issuer_signer = .{ .p256 = inter_sk },
            .is_ca = false,
            .key_usage_byte = 0x80,
            .eku_server_auth = true,
            .san_dns = &.{ "*.example.com", "ota.ra8.local" },
            .san_ipv4 = .{ 10, 42, 0, 1 },
        }, &leaf_buf);

        var store: verify.TrustStore = .{};
        try store.addDer(root_der);

        const chain = [_][]const u8{ leaf_der, inter_der };
        const verified = try verify.verifyChain(&prov, &chain, &store, "firmware.example.com", now);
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
            .subject_cn = "ota.example.com",
            .issuer_cn = "RA8 Root CA",
            .not_before_utc = "240101000000Z",
            .not_after_utc = "250101000000Z",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = root_seed },
            .san_dns = &.{"ota.example.com"},
        }, &exp_buf);
        try std.testing.expectError(verify.VerifyError.Expired, verify.verifyChain(&prov, &.{exp_der}, &store, "ota.example.com", now));

        // 2. Not yet valid leaf
        const before_time: i64 = try asn1.civilToUnix(2023, 1, 1, 0, 0, 0);
        try std.testing.expectError(verify.VerifyError.NotYetValid, verify.verifyChain(&prov, &.{exp_der}, &store, "ota.example.com", before_time));

        // 3. Valid cert checked against wrong hostname
        var ok_buf: [2048]u8 = undefined;
        const ok_der = try buildCertDer(&prov, .{
            .subject_cn = "ota.example.com",
            .issuer_cn = "RA8 Root CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = root_seed },
            .san_dns = &.{"ota.example.com"},
        }, &ok_buf);
        try std.testing.expectError(verify.VerifyError.HostnameMismatch, verify.verifyChain(&prov, &.{ok_der}, &store, "evil.example.com", now));

        // 4. Tampered signature -> BadSignature
        var bad_sig_buf: [2048]u8 = undefined;
        @memcpy(bad_sig_buf[0..ok_der.len], ok_der);
        bad_sig_buf[ok_der.len - 1] ^= 0xFF;
        try std.testing.expectError(verify.VerifyError.BadSignature, verify.verifyChain(&prov, &.{bad_sig_buf[0..ok_der.len]}, &store, "ota.example.com", now));

        // 5. Untrusted issuer -> UntrustedRoot
        var untrusted_buf: [2048]u8 = undefined;
        const untrusted_der = try buildCertDer(&prov, .{
            .subject_cn = "ota.example.com",
            .issuer_cn = "Rogue CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = rogue_seed },
            .san_dns = &.{"ota.example.com"},
        }, &untrusted_buf);
        try std.testing.expectError(verify.VerifyError.UntrustedRoot, verify.verifyChain(&prov, &.{untrusted_der}, &store, "ota.example.com", now));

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
            .subject_cn = "ota.example.com",
            .issuer_cn = "Sneaky Leaf",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = rogue_seed },
            .san_dns = &.{"ota.example.com"},
        }, &forged_leaf_buf);
        try std.testing.expectError(verify.VerifyError.NotACa, verify.verifyChain(&prov, &.{ forged_leaf_der, non_ca_der }, &store, "ota.example.com", now));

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
            .subject_cn = "ota.example.com",
            .issuer_cn = "Mid CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = rogue_seed },
            .san_dns = &.{"ota.example.com"},
        }, &under_mid_buf);
        try std.testing.expectError(verify.VerifyError.PathLenExceeded, verify.verifyChain(&prov, &.{ under_mid_der, inter_der }, &store, "ota.example.com", now));

        // 8. Missing serverAuth EKU -> MissingServerAuth
        var client_eku_buf: [2048]u8 = undefined;
        const client_eku_der = try buildCertDer(&prov, .{
            .subject_cn = "ota.example.com",
            .issuer_cn = "RA8 Root CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = root_seed },
            .eku_server_auth = false,
            .san_dns = &.{"ota.example.com"},
        }, &client_eku_buf);
        try std.testing.expectError(verify.VerifyError.MissingServerAuth, verify.verifyChain(&prov, &.{client_eku_der}, &store, "ota.example.com", now));

        // 9. Unknown critical extension -> MalformedCertificate
        var crit_buf: [2048]u8 = undefined;
        const crit_der = try buildCertDer(&prov, .{
            .subject_cn = "ota.example.com",
            .issuer_cn = "RA8 Root CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = root_seed },
            .san_dns = &.{"ota.example.com"},
            .unknown_critical_ext = true,
        }, &crit_buf);
        try std.testing.expectError(verify.VerifyError.MalformedCertificate, verify.verifyChain(&prov, &.{crit_der}, &store, "ota.example.com", now));

        // 10. Non-canonical DER length (0x81 0x05) rejected
        var noncanon = asn1.DerReader.init(&.{ 0x30, 0x81, 0x05, 0, 0, 0, 0, 0 });
        try std.testing.expectError(asn1.DerError.NonCanonicalDer, noncanon.next());
    }

    test "RA8FW-1720: X.509v3 NameConstraints (permitted/excluded DNS & IPv4 CIDR)" {
        var rng = crypto.DeterministicRng.init(@splat(0x61));
        var prov = crypto.SoftwareProvider.init(&rng);
        const now: i64 = try asn1.civilToUnix(2026, 6, 15, 0, 0, 0);

        var root_sk: [32]u8 = undefined;
        var root_pk: [32]u8 = undefined;
        var leaf_sk: [32]u8 = undefined;
        var leaf_pk: [32]u8 = undefined;
        try prov.ed25519Keypair(&root_sk, &root_pk);
        try prov.ed25519Keypair(&leaf_sk, &leaf_pk);

        // Root CA constrains permitted DNS to `.example.com`, excludes `blocked.example.com`,
        // permits IPv4 10.0.0.0/8, and excludes 10.255.0.0/16.
        const nc_perm_ip = [_][8]u8{.{ 10, 0, 0, 0, 255, 0, 0, 0 }};
        const nc_excl_ip = [_][8]u8{.{ 10, 255, 0, 0, 255, 255, 0, 0 }};
        var root_buf: [1536]u8 = undefined;
        const root_der = try buildCertDer(&prov, .{
            .serial = 100,
            .subject_cn = "NC Root CA",
            .issuer_cn = "NC Root CA",
            .subject_key = .{ .ed25519 = root_pk },
            .issuer_signer = .{ .ed25519 = root_sk },
            .is_ca = true,
            .key_usage_byte = 0x04,
            .nc_permitted_dns = &.{".example.com"},
            .nc_excluded_dns = &.{"blocked.example.com"},
            .nc_permitted_ipv4 = &nc_perm_ip,
            .nc_excluded_ipv4 = &nc_excl_ip,
        }, &root_buf);

        var store: verify.TrustStore = .{};
        try store.addDer(root_der);

        // 1. Permitted subdomain + permitted IPv4 passes.
        var ok_buf: [1536]u8 = undefined;
        const ok_der = try buildCertDer(&prov, .{
            .serial = 101,
            .subject_cn = "ota.example.com",
            .issuer_cn = "NC Root CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = root_sk },
            .key_usage_byte = 0x80,
            .eku_server_auth = true,
            .san_dns = &.{"ota.example.com"},
            .san_ipv4 = .{ 10, 1, 2, 3 },
        }, &ok_buf);
        _ = try verify.verifyChain(&prov, &.{ok_der}, &store, "ota.example.com", now);
        _ = try verify.verifyChain(&prov, &.{ok_der}, &store, "10.1.2.3", now);

        // 2. Bare `example.com` fails `.example.com` leading-dot constraint.
        var bare_buf: [1536]u8 = undefined;
        const bare_der = try buildCertDer(&prov, .{
            .serial = 102,
            .subject_cn = "example.com",
            .issuer_cn = "NC Root CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = root_sk },
            .san_dns = &.{"example.com"},
        }, &bare_buf);
        try std.testing.expectError(verify.VerifyError.NameConstraintViolation, verify.verifyChain(&prov, &.{bare_der}, &store, "example.com", now));

        // 3. Excluded DNS subtree rejected.
        var excl_buf: [1536]u8 = undefined;
        const excl_der = try buildCertDer(&prov, .{
            .serial = 103,
            .subject_cn = "sub.blocked.example.com",
            .issuer_cn = "NC Root CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = root_sk },
            .san_dns = &.{"sub.blocked.example.com"},
        }, &excl_buf);
        try std.testing.expectError(verify.VerifyError.NameConstraintViolation, verify.verifyChain(&prov, &.{excl_der}, &store, "sub.blocked.example.com", now));

        // 4. Out-of-range IPv4 and excluded IPv4 both rejected.
        var bad_ip_buf: [1536]u8 = undefined;
        const bad_ip_der = try buildCertDer(&prov, .{
            .serial = 104,
            .subject_cn = "ota.example.com",
            .issuer_cn = "NC Root CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = root_sk },
            .san_dns = &.{"ota.example.com"},
            .san_ipv4 = .{ 192, 168, 1, 1 },
        }, &bad_ip_buf);
        try std.testing.expectError(verify.VerifyError.NameConstraintViolation, verify.verifyChain(&prov, &.{bad_ip_der}, &store, "ota.example.com", now));

        var excl_ip_buf: [1536]u8 = undefined;
        const excl_ip_der = try buildCertDer(&prov, .{
            .serial = 105,
            .subject_cn = "ota.example.com",
            .issuer_cn = "NC Root CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = root_sk },
            .san_dns = &.{"ota.example.com"},
            .san_ipv4 = .{ 10, 255, 42, 1 },
        }, &excl_ip_buf);
        try std.testing.expectError(verify.VerifyError.NameConstraintViolation, verify.verifyChain(&prov, &.{excl_ip_der}, &store, "ota.example.com", now));
    }

    test "RA8FW-1720: IPv6 SAN, clientAuth EKU, CA EKU intersection, duplicate extension, and invalid BasicConstraints" {
        // IPv6 parser & SAN matching
        const v6 = verify.parseIpv6("2001:db8::1").?;
        try std.testing.expectEqualSlices(u8, &.{ 0x20, 0x01, 0x0d, 0xb8, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1 }, &v6);
        const v6b = verify.parseIpv6("[::1]").?;
        try std.testing.expectEqual(@as(u8, 1), v6b[15]);
        try std.testing.expect(verify.parseIpv6("2001::db8::1") == null);

        var rng = crypto.DeterministicRng.init(@splat(0x62));
        var prov = crypto.SoftwareProvider.init(&rng);
        const now: i64 = try asn1.civilToUnix(2026, 6, 15, 0, 0, 0);

        var root_sk: [32]u8 = undefined;
        var root_pk: [32]u8 = undefined;
        var int_sk: [32]u8 = undefined;
        var int_pk: [32]u8 = undefined;
        var leaf_sk: [32]u8 = undefined;
        var leaf_pk: [32]u8 = undefined;
        try prov.ed25519Keypair(&root_sk, &root_pk);
        try prov.ed25519Keypair(&int_sk, &int_pk);
        try prov.ed25519Keypair(&leaf_sk, &leaf_pk);

        var root_buf: [1536]u8 = undefined;
        const root_der = try buildCertDer(&prov, .{
            .serial = 200,
            .subject_cn = "EKU Root CA",
            .issuer_cn = "EKU Root CA",
            .subject_key = .{ .ed25519 = root_pk },
            .issuer_signer = .{ .ed25519 = root_sk },
            .is_ca = true,
            .path_len = 1,
            .key_usage_byte = 0x04,
        }, &root_buf);

        // Intermediate restricted to serverAuth EKU only
        var int_buf: [1536]u8 = undefined;
        const int_der = try buildCertDer(&prov, .{
            .serial = 201,
            .subject_cn = "Server-Only Inter CA",
            .issuer_cn = "EKU Root CA",
            .subject_key = .{ .ed25519 = int_pk },
            .issuer_signer = .{ .ed25519 = root_sk },
            .is_ca = true,
            .path_len = 0,
            .key_usage_byte = 0x04,
            .eku_server_auth = true,
        }, &int_buf);

        // Client-auth leaf with IPv6 SAN
        var client_leaf_buf: [1536]u8 = undefined;
        const client_leaf_der = try buildCertDer(&prov, .{
            .serial = 202,
            .subject_cn = "device-01.example.com",
            .issuer_cn = "EKU Root CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = root_sk },
            .key_usage_byte = 0x80,
            .eku_server_auth = false, // emits eku_client_auth
            .san_ipv6 = v6,
        }, &client_leaf_buf);

        var store: verify.TrustStore = .{};
        try store.addDer(root_der);

        // client_auth succeeds with IPv6 SAN; server_auth fails with MissingServerAuth.
        _ = try verify.verifyChainWithPurpose(&prov, &.{client_leaf_der}, &store, "[2001:db8::1]", now, .client_auth);
        try std.testing.expectError(
            verify.VerifyError.MissingServerAuth,
            verify.verifyChainWithPurpose(&prov, &.{client_leaf_der}, &store, "2001:db8::1", now, .server_auth),
        );

        // Client-auth leaf under a server-only intermediate CA must fail CA EKU intersection.
        var bad_chain_leaf_buf: [1536]u8 = undefined;
        const bad_chain_leaf = try buildCertDer(&prov, .{
            .serial = 203,
            .subject_cn = "device-02.example.com",
            .issuer_cn = "Server-Only Inter CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = int_sk },
            .key_usage_byte = 0x80,
            .eku_server_auth = false,
        }, &bad_chain_leaf_buf);
        try std.testing.expectError(
            verify.VerifyError.MissingClientAuth,
            verify.verifyChainWithPurpose(&prov, &.{ bad_chain_leaf, int_der }, &store, null, now, .client_auth),
        );

        // anyExtendedKeyUsage permits both server_auth and client_auth.
        var any_eku_buf: [1536]u8 = undefined;
        const any_eku_der = try buildCertDer(&prov, .{
            .serial = 204,
            .subject_cn = "dual.example.com",
            .issuer_cn = "EKU Root CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = root_sk },
            .key_usage_byte = 0x80,
            .eku_any = true,
            .san_dns = &.{"dual.example.com"},
        }, &any_eku_buf);
        _ = try verify.verifyChainWithPurpose(&prov, &.{any_eku_der}, &store, "dual.example.com", now, .server_auth);
        _ = try verify.verifyChainWithPurpose(&prov, &.{any_eku_der}, &store, "dual.example.com", now, .client_auth);

        // Invalid BasicConstraints: pathLenConstraint set when cA=false rejected.
        var bad_bc_buf: [1536]u8 = undefined;
        const bad_bc_der = try buildCertDer(&prov, .{
            .serial = 205,
            .subject_cn = "badbc.example.com",
            .issuer_cn = "EKU Root CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = root_sk },
            .is_ca = false,
            .path_len = 0,
        }, &bad_bc_buf);
        try std.testing.expectError(x509.ParseError.InvalidExtension, x509.parseDer(bad_bc_der));

        // Duplicate BasicConstraints extension rejected.
        var dup_ext_buf: [1536]u8 = undefined;
        const dup_ext_der = try buildCertDer(&prov, .{
            .serial = 206,
            .subject_cn = "dup.example.com",
            .issuer_cn = "EKU Root CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = root_sk },
            .duplicate_bc = true,
        }, &dup_ext_buf);
        try std.testing.expectError(x509.ParseError.DuplicateExtension, x509.parseDer(dup_ext_der));

        // All-zero KeyUsage rejected.
        var zero_ku_buf: [1536]u8 = undefined;
        const zero_ku_der = try buildCertDer(&prov, .{
            .serial = 207,
            .subject_cn = "zeroku.example.com",
            .issuer_cn = "EKU Root CA",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = root_sk },
            .key_usage_byte = 0x00,
        }, &zero_ku_buf);
        try std.testing.expectError(x509.ParseError.InvalidExtension, x509.parseDer(zero_ku_der));
    }

    test "adversarial x509: wildcard NameConstraints bypass blocked and mid-stream PEM padding rejected" {
        try std.testing.expect(verify.matchDnsConstraint(".example.com", "*.example.com"));
        try std.testing.expect(verify.matchDnsConstraint(".example.com", "*.sub.example.com"));
        try std.testing.expect(!verify.matchDnsConstraint(".example.com", "example.com"));

        const bad_pem =
            "-----BEGIN CERTIFICATE-----\n" ++
            "AA==AAAA\n" ++
            "-----END CERTIFICATE-----\n";
        var der_out: [64]u8 = undefined;
        try std.testing.expectError(x509.ParseError.InvalidPem, x509.decodePemCert(bad_pem, &der_out));

        var rng = crypto.DeterministicRng.init(@splat(0x91));
        var prov = crypto.SoftwareProvider.init(&rng);
        const now: i64 = try asn1.civilToUnix(2026, 6, 15, 0, 0, 0);

        var ca_sk: [32]u8 = undefined;
        var ca_pk: [32]u8 = undefined;
        var leaf_sk: [32]u8 = undefined;
        var leaf_pk: [32]u8 = undefined;
        try prov.ed25519Keypair(&ca_sk, &ca_pk);
        try prov.ed25519Keypair(&leaf_sk, &leaf_pk);

        // CA excluding "sub.example.com" MUST reject wildcard SAN "*.example.com".
        var ca_buf: [1536]u8 = undefined;
        const ca_der = try buildCertDer(&prov, .{
            .serial = 301,
            .subject_cn = "NC Exclude Root",
            .issuer_cn = "NC Exclude Root",
            .subject_key = .{ .ed25519 = ca_pk },
            .issuer_signer = .{ .ed25519 = ca_sk },
            .is_ca = true,
            .nc_excluded_dns = &.{"sub.example.com"},
        }, &ca_buf);

        var leaf_buf: [1536]u8 = undefined;
        const leaf_der = try buildCertDer(&prov, .{
            .serial = 302,
            .subject_cn = "*.example.com",
            .issuer_cn = "NC Exclude Root",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = ca_sk },
            .san_dns = &.{"*.example.com"},
        }, &leaf_buf);

        var store1: verify.TrustStore = .{};
        try store1.addDer(ca_der);
        try std.testing.expectError(
            verify.VerifyError.NameConstraintViolation,
            verify.verifyChain(&prov, &.{leaf_der}, &store1, "app.example.com", now),
        );

        // CA excluding ".example.com" MUST also reject wildcard SAN "*.example.com".
        var ca2_buf: [1536]u8 = undefined;
        const ca2_der = try buildCertDer(&prov, .{
            .serial = 303,
            .subject_cn = "NC Dot Exclude Root",
            .issuer_cn = "NC Dot Exclude Root",
            .subject_key = .{ .ed25519 = ca_pk },
            .issuer_signer = .{ .ed25519 = ca_sk },
            .is_ca = true,
            .nc_excluded_dns = &.{".example.com"},
        }, &ca2_buf);
        var leaf2_buf: [1536]u8 = undefined;
        const leaf2_der = try buildCertDer(&prov, .{
            .serial = 304,
            .subject_cn = "*.example.com",
            .issuer_cn = "NC Dot Exclude Root",
            .subject_key = .{ .ed25519 = leaf_pk },
            .issuer_signer = .{ .ed25519 = ca_sk },
            .san_dns = &.{"*.example.com"},
        }, &leaf2_buf);
        var store2: verify.TrustStore = .{};
        try store2.addDer(ca2_der);
        try std.testing.expectError(
            verify.VerifyError.NameConstraintViolation,
            verify.verifyChain(&prov, &.{leaf2_der}, &store2, "app.example.com", now),
        );
    }
};
