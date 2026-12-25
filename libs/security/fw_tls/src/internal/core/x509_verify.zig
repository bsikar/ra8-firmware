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
