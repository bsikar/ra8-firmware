// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native pure-Zig fuzz suite for `fw_tls` (RA8FW-1711):
//! exercises TLS 1.3 record framing & AEAD open, handshake parsers
//! (ClientHello, ServerHello, EncryptedExtensions, Certificate,
//! CertificateVerify, Finished, KeyUpdate), ASN.1 DER recursive TLV
//! decoding, X.509 DER/PEM parsing, and hostname/IP verification.

const std = @import("std");
const tls = @import("fw_tls");
const fuzz_corpus = @import("fuzz_corpus");
const fuzz_common = @import("fuzz_common.zig");

const max_input: usize = 4096;
const max_der_depth: u8 = 8;

var s_in_buf: [max_input]u8 = undefined;
var s_plain_buf: [max_input]u8 = undefined;
var s_pem_der_buf: [max_input]u8 = undefined;

fn walkDer(data: []const u8, depth: u8) void {
    if (depth == 0) return;
    var reader = tls.asn1.DerReader.init(data);
    var steps: usize = 0;
    while (!reader.isEmpty() and steps < 64) : (steps += 1) {
        const tlv = reader.next() catch break;
        if ((tlv.tag & 0x20) != 0) {
            walkDer(tlv.value, depth - 1);
        }
    }
}

fn fuzzRecords(data: []const u8) void {
    if (data.len < tls.record.header_len) return;
    const hdr_ptr: *const [tls.record.header_len]u8 = data[0..tls.record.header_len];
    const hdr = tls.record.RecordHeader.parse(hdr_ptr);
    const re_encoded = hdr.encode();
    std.mem.doNotOptimizeAway(re_encoded);

    const payload = data[tls.record.header_len..];
    var provider = tls.crypto.SoftwareProvider{};
    var cipher = tls.record.RecordCipher{ .active = true };
    cipher.keys.aead = if ((data[0] & 1) == 0) .aes_128_gcm else .chacha20_poly1305;
    _ = tls.record.openRecord(&provider, &cipher, hdr_ptr, payload, &s_plain_buf) catch {};
}

fn fuzzHandshakes(data: []const u8) void {
    _ = tls.handshake.parseClientHello(data) catch {};
    _ = tls.handshake.parseServerHello(data) catch {};
    _ = tls.handshake.parseEncryptedExtensions(data) catch {};

    var cert_ders: [4][]const u8 = undefined;
    if (tls.handshake.parseCertificate(data, &cert_ders)) |count| {
        for (cert_ders[0..count]) |der| {
            _ = tls.x509.parseDer(der) catch {};
        }
    } else |_| {}

    _ = tls.handshake.parseCertificateVerify(data) catch {};
    _ = tls.handshake.parseFinished(data, 32) catch {};
    _ = tls.handshake.parseKeyUpdate(data) catch {};
}

fn fuzzX509AndAsn1(data: []const u8) void {
    walkDer(data, max_der_depth);

    if (data.len >= 6) {
        const y: i32 = 1970 + @as(i32, data[0]);
        _ = tls.asn1.civilToUnix(y, data[1], data[2], data[3], data[4], data[5]) catch {};
    }

    if (tls.x509.parseDer(data)) |cert| {
        _ = tls.x509_verify.matchCertificateHost(&cert, "example.com");
        _ = tls.x509_verify.matchCertificateHost(&cert, "127.0.0.1");
    } else |_| {}

    if (tls.x509.decodePemCert(data, &s_pem_der_buf)) |der| {
        _ = tls.x509.parseDer(der) catch {};
    } else |_| {}

    const host_len = @min(data.len, 128);
    const host = data[0..host_len];
    _ = tls.x509_verify.parseIpv4(host);
    _ = tls.x509_verify.matchDnsName("*.example.com", host);
    _ = tls.x509_verify.matchDnsName(host, "api.example.com");
}

fn fuzzOne(data: []const u8) void {
    if (data.len == 0 or data.len > max_input) return;
    fuzzRecords(data);
    fuzzHandshakes(data);
    fuzzX509AndAsn1(data);
}

// --- tests ---

test "fw_tls corpus seeds replay safely without panics" {
    for (fuzz_corpus.fw_tls) |seed| {
        fuzzOne(seed);
    }
    var prng = std.Random.DefaultPrng.init(0x544C_5331_3300_1711);
    const rng = prng.random();
    var mut: [512]u8 = undefined;
    for (fuzz_corpus.fw_tls) |seed| {
        const len = @min(seed.len, mut.len);
        for (0..32) |_| {
            @memcpy(mut[0..len], seed[0..len]);
            if (len > 0) {
                const idx = rng.uintLessThan(usize, len);
                mut[idx] ^= @as(u8, 1) << rng.int(u3);
            }
            fuzzOne(mut[0..len]);
        }
    }
}

test "fuzz: fw_tls records, handshakes, and x509/asn1 parsers" {
    const one = struct {
        fn one(_: void, smith: *std.testing.Smith) anyerror!void {
            fuzzOne(fuzz_common.nextInput(smith, &s_in_buf));
        }
    }.one;
    const seeds = comptime fuzz_common.frameAll(&fuzz_corpus.fw_tls);
    try std.testing.fuzz({}, one, .{ .corpus = &seeds });
}
