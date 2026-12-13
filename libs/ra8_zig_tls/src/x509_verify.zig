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
    TrustStoreFull,
};

pub const max_chain_depth: usize = 4;
pub const max_trust_anchors: usize = 8;

/// Fixed-capacity root CA trust store (zero heap allocation).
pub const TrustStore = struct {
    anchors: [max_trust_anchors]?x509.Certificate = @splat(null),
    count: usize = 0,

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

/// Matches a target hostname (DNS or IPv4 literal) against a leaf certificate's SANs
/// (falling back to Subject CN only when no SAN extension is present).
pub fn matchCertificateHost(cert: *const x509.Certificate, hostname: []const u8) bool {
    if (parseIpv4(hostname)) |ip4| {
        for (cert.sanIpSlice()) |san_ip| {
            if (san_ip.len == 4 and std.mem.eql(u8, san_ip, &ip4)) return true;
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
/// against `trust_store`, optional `hostname`, and `now_unix` timestamp.
/// Returns the parsed leaf `Certificate` on success.
pub fn verifyChain(
    provider: anytype,
    chain_ders: []const []const u8,
    trust_store: *const TrustStore,
    hostname: ?[]const u8,
    now_unix: i64,
) VerifyError!x509.Certificate {
    if (chain_ders.len == 0) return VerifyError.EmptyChain;
    if (chain_ders.len > max_chain_depth) return VerifyError.ChainTooLong;

    var certs: [max_chain_depth]x509.Certificate = undefined;
    for (chain_ders, 0..) |der, i| {
        certs[i] = x509.parseDer(der) catch return VerifyError.MalformedCertificate;
    }

    const leaf = &certs[0];
    try checkValidityWindow(leaf, now_unix);

    // Leaf policy checks: hostname, EKU serverAuth (if present), KeyUsage digitalSignature (if present).
    if (hostname) |host| {
        if (!matchCertificateHost(leaf, host)) return VerifyError.HostnameMismatch;
    }
    if (leaf.has_eku and !leaf.eku_server_auth) return VerifyError.MissingServerAuth;
    if (leaf.has_key_usage and !leaf.ku_digital_signature) return VerifyError.MissingKeyUsage;

    // Walk up from leaf toward a trust anchor.
    var idx: usize = 0;
    while (idx < chain_ders.len) : (idx += 1) {
        const cur = &certs[idx];
        const intermediates_below: usize = idx; // number of CA certs below the issuer of `cur`

        // Check if `cur` is directly issued by (or pinned as) a trust anchor in `trust_store`.
        for (trust_store.anchors[0..trust_store.count]) |*slot| {
            if (slot.*) |*anchor| {
                if (std.mem.eql(u8, cur.issuer_raw, anchor.subject_raw)) {
                    try checkValidityWindow(anchor, now_unix);
                    // Allow directly pinned self-signed leaf if exact DER match, else require CA anchor.
                    const exact_pinned = (idx == 0 and std.mem.eql(u8, cur.der_raw, anchor.der_raw));
                    if (!exact_pinned) {
                        if (!anchor.is_ca) return VerifyError.NotACa;
                        if (anchor.has_key_usage and !anchor.ku_key_cert_sign) return VerifyError.MissingKeyUsage;
                        if (anchor.path_len_constraint) |max_pl| {
                            if (intermediates_below > max_pl) return VerifyError.PathLenExceeded;
                        }
                    }
                    try verifySignature(provider, cur, anchor);
                    return leaf.*;
                }
            }
        }

        // Otherwise, verify against the next certificate in the presented chain.
        if (idx + 1 >= chain_ders.len) {
            return VerifyError.UntrustedRoot;
        }
        const issuer = &certs[idx + 1];
        if (!std.mem.eql(u8, cur.issuer_raw, issuer.subject_raw)) {
            return VerifyError.IssuerMismatch;
        }
        try checkValidityWindow(issuer, now_unix);
        if (!issuer.is_ca) return VerifyError.NotACa;
        if (issuer.has_key_usage and !issuer.ku_key_cert_sign) return VerifyError.MissingKeyUsage;
        if (issuer.path_len_constraint) |max_pl| {
            if (intermediates_below > max_pl) return VerifyError.PathLenExceeded;
        }
        try verifySignature(provider, cur, issuer);
    }

    return VerifyError.UntrustedRoot;
}
