//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 8446 §4 TLS 1.3 Handshake wire codecs (bounded buffers, zero heap alloc).

const std = @import("std");
const ks = @import("key_schedule.zig");

pub const HandshakeError = error{
    BufferTooSmall,
    DecodeError,
    UnsupportedVersion,
    UnsupportedCipherSuite,
    UnsupportedGroup,
    UnsupportedSignatureScheme,
    MissingExtension,
    HelloRetryNotSupported,
    TooManyCertificates,
    IllegalParameter,
};

pub const HandshakeType = enum(u8) {
    client_hello = 1,
    server_hello = 2,
    new_session_ticket = 4,
    encrypted_extensions = 8,
    certificate = 11,
    certificate_request = 13,
    certificate_verify = 15,
    finished = 20,
    key_update = 24,
    _,
};

pub const NamedGroup = enum(u16) {
    secp256r1 = 0x0017,
    x25519 = 0x001D,
    _,

    pub fn keyShareLen(self: NamedGroup) ?usize {
        return switch (self) {
            .x25519 => 32,
            .secp256r1 => 65,
            else => null,
        };
    }
};

pub const SignatureScheme = enum(u16) {
    ecdsa_secp256r1_sha256 = 0x0403,
    ed25519 = 0x0807,
    _,
};

pub const ExtensionType = enum(u16) {
    server_name = 0,
    supported_groups = 10,
    signature_algorithms = 13,
    supported_versions = 43,
    key_share = 51,
    _,
};

pub const tls_version_13: u16 = 0x0304;
pub const tls_version_12: u16 = 0x0303;

/// RFC 8446 §4.1.3 special ServerHello.random indicating HelloRetryRequest.
pub const hello_retry_request_random = [32]u8{
    0xCF, 0x21, 0xAD, 0x74, 0xE5, 0x9A, 0x61, 0x11,
    0xBE, 0x1D, 0x8C, 0x02, 0x1E, 0x65, 0xB8, 0x91,
    0xC2, 0xA2, 0x11, 0x16, 0x7A, 0xBB, 0x8C, 0x5E,
    0x07, 0x9E, 0x09, 0xE2, 0xC8, 0xA8, 0x33, 0x9C,
};

pub const Writer = struct {
    buf: []u8,
    pos: usize = 0,

    pub fn init(buf: []u8) Writer {
        return .{ .buf = buf, .pos = 0 };
    }

    pub fn written(self: Writer) []u8 {
        return self.buf[0..self.pos];
    }

    pub fn putU8(self: *Writer, v: u8) HandshakeError!void {
        if (self.pos + 1 > self.buf.len) return HandshakeError.BufferTooSmall;
        self.buf[self.pos] = v;
        self.pos += 1;
    }

    pub fn putU16(self: *Writer, v: u16) HandshakeError!void {
        if (self.pos + 2 > self.buf.len) return HandshakeError.BufferTooSmall;
        std.mem.writeInt(u16, self.buf[self.pos..][0..2], v, .big);
        self.pos += 2;
    }

    pub fn putU24(self: *Writer, v: u24) HandshakeError!void {
        if (self.pos + 3 > self.buf.len) return HandshakeError.BufferTooSmall;
        self.buf[self.pos] = @intCast((v >> 16) & 0xFF);
        self.buf[self.pos + 1] = @intCast((v >> 8) & 0xFF);
        self.buf[self.pos + 2] = @intCast(v & 0xFF);
        self.pos += 3;
    }

    pub fn putSlice(self: *Writer, data: []const u8) HandshakeError!void {
        if (data.len > self.buf.len - self.pos) return HandshakeError.BufferTooSmall;
        @memcpy(self.buf[self.pos .. self.pos + data.len], data);
        self.pos += data.len;
    }

    /// Reserves a 2-byte big-endian length prefix and returns its offset for `finishLen16`.
    pub fn beginLen16(self: *Writer) HandshakeError!usize {
        const off = self.pos;
        try self.putU16(0);
        return off;
    }

    pub fn finishLen16(self: *Writer, off: usize) HandshakeError!void {
        const span = self.pos - (off + 2);
        if (span > 0xFFFF) return HandshakeError.BufferTooSmall;
        std.mem.writeInt(u16, self.buf[off..][0..2], @intCast(span), .big);
    }

    pub fn beginLen24(self: *Writer) HandshakeError!usize {
        const off = self.pos;
        try self.putU24(0);
        return off;
    }

    pub fn finishLen24(self: *Writer, off: usize) HandshakeError!void {
        const span = self.pos - (off + 3);
        if (span > 0xFFFFFF) return HandshakeError.BufferTooSmall;
        const v: u24 = @intCast(span);
        self.buf[off] = @intCast((v >> 16) & 0xFF);
        self.buf[off + 1] = @intCast((v >> 8) & 0xFF);
        self.buf[off + 2] = @intCast(v & 0xFF);
    }
};

pub const Reader = struct {
    data: []const u8,
    pos: usize = 0,

    pub fn init(data: []const u8) Reader {
        return .{ .data = data, .pos = 0 };
    }

    pub fn remaining(self: Reader) usize {
        return self.data.len - self.pos;
    }

    pub fn expectEnd(self: Reader) HandshakeError!void {
        if (self.pos != self.data.len) return HandshakeError.DecodeError;
    }

    pub fn readU8(self: *Reader) HandshakeError!u8 {
        if (self.remaining() < 1) return HandshakeError.DecodeError;
        const v = self.data[self.pos];
        self.pos += 1;
        return v;
    }

    pub fn readU16(self: *Reader) HandshakeError!u16 {
        if (self.remaining() < 2) return HandshakeError.DecodeError;
        const v = std.mem.readInt(u16, self.data[self.pos..][0..2], .big);
        self.pos += 2;
        return v;
    }

    pub fn readU24(self: *Reader) HandshakeError!u24 {
        if (self.remaining() < 3) return HandshakeError.DecodeError;
        const v: u24 = (@as(u24, self.data[self.pos]) << 16) |
            (@as(u24, self.data[self.pos + 1]) << 8) |
            @as(u24, self.data[self.pos + 2]);
        self.pos += 3;
        return v;
    }

    pub fn readSlice(self: *Reader, n: usize) HandshakeError![]const u8 {
        if (n > self.remaining()) return HandshakeError.DecodeError;
        const s = self.data[self.pos .. self.pos + n];
        self.pos += n;
        return s;
    }

    pub fn readVec8(self: *Reader) HandshakeError![]const u8 {
        const n = try self.readU8();
        return self.readSlice(n);
    }

    pub fn readVec16(self: *Reader) HandshakeError![]const u8 {
        const n = try self.readU16();
        return self.readSlice(n);
    }

    pub fn readVec24(self: *Reader) HandshakeError![]const u8 {
        const n = try self.readU24();
        return self.readSlice(n);
    }
};

pub const KeyShareEntry = struct {
    group: NamedGroup,
    key_exchange: []const u8,
};

pub const ClientHelloParams = struct {
    random: [32]u8,
    legacy_session_id: []const u8,
    cipher_suites: []const ks.CipherSuite,
    server_name: ?[]const u8,
    key_shares: []const KeyShareEntry,
};

/// Serializes a complete RFC 8446 ClientHello handshake message (with 4-byte header).
pub fn buildClientHello(params: ClientHelloParams, out: []u8) HandshakeError![]u8 {
    var w = Writer.init(out);
    try w.putU8(@backingInt(HandshakeType.client_hello));
    const msg_len_off = try w.beginLen24();

    try w.putU16(tls_version_12); // legacy_version
    try w.putSlice(&params.random);
    if (params.legacy_session_id.len > 32) return HandshakeError.IllegalParameter;
    try w.putU8(@intCast(params.legacy_session_id.len));
    try w.putSlice(params.legacy_session_id);

    // cipher_suites
    if (params.cipher_suites.len == 0) return HandshakeError.IllegalParameter;
    try w.putU16(@intCast(params.cipher_suites.len * 2));
    for (params.cipher_suites) |cs| try w.putU16(@backingInt(cs));

    // legacy_compression_methods = { 0x00 }
    try w.putU8(1);
    try w.putU8(0);

    // extensions
    const ext_len_off = try w.beginLen16();

    // 1. server_name (SNI)
    if (params.server_name) |host| {
        if (host.len > 0 and host.len <= 253) {
            try w.putU16(@backingInt(ExtensionType.server_name));
            const e_off = try w.beginLen16();
            const list_off = try w.beginLen16();
            try w.putU8(0); // host_name
            try w.putU16(@intCast(host.len));
            try w.putSlice(host);
            try w.finishLen16(list_off);
            try w.finishLen16(e_off);
        }
    }

    // 2. supported_versions = { 0x0304 }
    try w.putU16(@backingInt(ExtensionType.supported_versions));
    try w.putU16(3);
    try w.putU8(2);
    try w.putU16(tls_version_13);

    // 3. supported_groups = { x25519, secp256r1 }
    try w.putU16(@backingInt(ExtensionType.supported_groups));
    try w.putU16(6);
    try w.putU16(4);
    try w.putU16(@backingInt(NamedGroup.x25519));
    try w.putU16(@backingInt(NamedGroup.secp256r1));

    // 4. signature_algorithms = { ed25519, ecdsa_secp256r1_sha256 }
    try w.putU16(@backingInt(ExtensionType.signature_algorithms));
    try w.putU16(6);
    try w.putU16(4);
    try w.putU16(@backingInt(SignatureScheme.ed25519));
    try w.putU16(@backingInt(SignatureScheme.ecdsa_secp256r1_sha256));

    // 5. key_share
    try w.putU16(@backingInt(ExtensionType.key_share));
    const ks_ext_off = try w.beginLen16();
    const ks_list_off = try w.beginLen16();
    for (params.key_shares) |share| {
        try w.putU16(@backingInt(share.group));
        try w.putU16(@intCast(share.key_exchange.len));
        try w.putSlice(share.key_exchange);
    }
    try w.finishLen16(ks_list_off);
    try w.finishLen16(ks_ext_off);

    try w.finishLen16(ext_len_off);
    try w.finishLen24(msg_len_off);
    return w.written();
}

pub const ParsedClientHello = struct {
    random: [32]u8,
    legacy_session_id: []const u8,
    cipher_suites: [8]ks.CipherSuite = undefined,
    cipher_suite_count: usize = 0,
    server_name: ?[]const u8 = null,
    supports_tls13: bool = false,
    key_shares: [4]KeyShareEntry = undefined,
    key_share_count: usize = 0,
};

pub fn parseClientHello(body: []const u8) HandshakeError!ParsedClientHello {
    var r = Reader.init(body);
    const legacy_ver = try r.readU16();
    if (legacy_ver != tls_version_12) return HandshakeError.UnsupportedVersion;

    var ch = ParsedClientHello{
        .random = (try r.readSlice(32))[0..32].*,
        .legacy_session_id = try r.readVec8(),
    };
    if (ch.legacy_session_id.len > 32) return HandshakeError.DecodeError;

    const cs_bytes = try r.readVec16();
    if (cs_bytes.len == 0 or (cs_bytes.len % 2) != 0) return HandshakeError.DecodeError;
    var csr = Reader.init(cs_bytes);
    while (csr.remaining() > 0) {
        const raw_cs = try csr.readU16();
        if (ks.CipherSuite.fromU16(raw_cs)) |cs| {
            if (ch.cipher_suite_count < ch.cipher_suites.len) {
                ch.cipher_suites[ch.cipher_suite_count] = cs;
                ch.cipher_suite_count += 1;
            }
        }
    }

    const comp = try r.readVec8();
    if (comp.len == 0) return HandshakeError.DecodeError;

    const ext_bytes = try r.readVec16();
    try r.expectEnd();

    var er = Reader.init(ext_bytes);
    while (er.remaining() > 0) {
        const ext_type: ExtensionType = @fromBackingInt(@intCast(try er.readU16()));
        const ext_val = try er.readVec16();
        switch (ext_type) {
            .server_name => {
                var sr = Reader.init(ext_val);
                const list = try sr.readVec16();
                var lr = Reader.init(list);
                while (lr.remaining() > 0) {
                    const name_type = try lr.readU8();
                    const host = try lr.readVec16();
                    if (name_type == 0) ch.server_name = host;
                }
            },
            .supported_versions => {
                var vr = Reader.init(ext_val);
                const vlist = try vr.readVec8();
                if ((vlist.len % 2) != 0) return HandshakeError.DecodeError;
                var vlr = Reader.init(vlist);
                while (vlr.remaining() > 0) {
                    if (try vlr.readU16() == tls_version_13) ch.supports_tls13 = true;
                }
            },
            .key_share => {
                var kr = Reader.init(ext_val);
                const klist = try kr.readVec16();
                var klr = Reader.init(klist);
                while (klr.remaining() > 0) {
                    const group: NamedGroup = @fromBackingInt(@intCast(try klr.readU16()));
                    const kex = try klr.readVec16();
                    if (ch.key_share_count < ch.key_shares.len) {
                        ch.key_shares[ch.key_share_count] = .{ .group = group, .key_exchange = kex };
                        ch.key_share_count += 1;
                    }
                }
            },
            else => {},
        }
    }
    return ch;
}

pub const ServerHelloParams = struct {
    random: [32]u8,
    legacy_session_id_echo: []const u8,
    cipher_suite: ks.CipherSuite,
    key_share: KeyShareEntry,
    selected_version: u16 = tls_version_13,
};

pub fn buildServerHello(params: ServerHelloParams, out: []u8) HandshakeError![]u8 {
    var w = Writer.init(out);
    try w.putU8(@backingInt(HandshakeType.server_hello));
    const msg_off = try w.beginLen24();

    try w.putU16(tls_version_12);
    try w.putSlice(&params.random);
    try w.putU8(@intCast(params.legacy_session_id_echo.len));
    try w.putSlice(params.legacy_session_id_echo);
    try w.putU16(@backingInt(params.cipher_suite));
    try w.putU8(0); // legacy_compression_method = 0

    const ext_off = try w.beginLen16();
    // supported_versions
    try w.putU16(@backingInt(ExtensionType.supported_versions));
    try w.putU16(2);
    try w.putU16(params.selected_version);

    // key_share
    try w.putU16(@backingInt(ExtensionType.key_share));
    const ks_off = try w.beginLen16();
    try w.putU16(@backingInt(params.key_share.group));
    try w.putU16(@intCast(params.key_share.key_exchange.len));
    try w.putSlice(params.key_share.key_exchange);
    try w.finishLen16(ks_off);

    try w.finishLen16(ext_off);
    try w.finishLen24(msg_off);
    return w.written();
}

pub const ParsedServerHello = struct {
    random: [32]u8,
    legacy_session_id_echo: []const u8,
    cipher_suite: ks.CipherSuite,
    key_share: KeyShareEntry,
};

pub fn parseServerHello(body: []const u8) HandshakeError!ParsedServerHello {
    var r = Reader.init(body);
    const legacy_ver = try r.readU16();
    if (legacy_ver != tls_version_12) return HandshakeError.UnsupportedVersion;

    const random = (try r.readSlice(32))[0..32].*;
    if (std.mem.eql(u8, &random, &hello_retry_request_random)) {
        return HandshakeError.HelloRetryNotSupported;
    }

    const session_id = try r.readVec8();
    if (session_id.len > 32) return HandshakeError.DecodeError;

    const raw_cs = try r.readU16();
    const cipher_suite = ks.CipherSuite.fromU16(raw_cs) orelse return HandshakeError.UnsupportedCipherSuite;

    const comp = try r.readU8();
    if (comp != 0) return HandshakeError.IllegalParameter;

    const ext_bytes = try r.readVec16();
    try r.expectEnd();

    var has_ver = false;
    var key_share: ?KeyShareEntry = null;
    var er = Reader.init(ext_bytes);
    while (er.remaining() > 0) {
        const ext_type: ExtensionType = @fromBackingInt(@intCast(try er.readU16()));
        const ext_val = try er.readVec16();
        switch (ext_type) {
            .supported_versions => {
                var vr = Reader.init(ext_val);
                const ver = try vr.readU16();
                try vr.expectEnd();
                if (ver != tls_version_13) return HandshakeError.UnsupportedVersion;
                has_ver = true;
            },
            .key_share => {
                var kr = Reader.init(ext_val);
                const group: NamedGroup = @fromBackingInt(@intCast(try kr.readU16()));
                const kex = try kr.readVec16();
                try kr.expectEnd();
                const expected_len = group.keyShareLen() orelse return HandshakeError.UnsupportedGroup;
                if (kex.len != expected_len) return HandshakeError.IllegalParameter;
                key_share = .{ .group = group, .key_exchange = kex };
            },
            else => {},
        }
    }

    if (!has_ver) return HandshakeError.UnsupportedVersion;
    const share = key_share orelse return HandshakeError.MissingExtension;

    return .{
        .random = random,
        .legacy_session_id_echo = session_id,
        .cipher_suite = cipher_suite,
        .key_share = share,
    };
}

pub fn buildEncryptedExtensions(out: []u8) HandshakeError![]u8 {
    var w = Writer.init(out);
    try w.putU8(@backingInt(HandshakeType.encrypted_extensions));
    try w.putU24(2);
    try w.putU16(0); // empty extensions list
    return w.written();
}

pub fn parseEncryptedExtensions(body: []const u8) HandshakeError!void {
    var r = Reader.init(body);
    const ext_bytes = try r.readVec16();
    try r.expectEnd();
    var er = Reader.init(ext_bytes);
    while (er.remaining() > 0) {
        _ = try er.readU16();
        _ = try er.readVec16();
    }
}

pub fn buildCertificate(chain_ders: []const []const u8, out: []u8) HandshakeError![]u8 {
    var w = Writer.init(out);
    try w.putU8(@backingInt(HandshakeType.certificate));
    const msg_off = try w.beginLen24();
    try w.putU8(0); // certificate_request_context empty
    const list_off = try w.beginLen24();
    for (chain_ders) |der| {
        if (der.len > 0xFFFFFF) return HandshakeError.BufferTooSmall;
        try w.putU24(@intCast(der.len));
        try w.putSlice(der);
        try w.putU16(0); // empty per-cert extensions
    }
    try w.finishLen24(list_off);
    try w.finishLen24(msg_off);
    return w.written();
}

pub fn parseCertificate(body: []const u8, out_ders: [][]const u8) HandshakeError!usize {
    var r = Reader.init(body);
    const req_ctx = try r.readVec8();
    if (req_ctx.len != 0) return HandshakeError.IllegalParameter;
    const list_bytes = try r.readVec24();
    try r.expectEnd();

    var lr = Reader.init(list_bytes);
    var count: usize = 0;
    while (lr.remaining() > 0) {
        const der = try lr.readVec24();
        _ = try lr.readVec16(); // per-cert extensions
        if (der.len == 0) return HandshakeError.DecodeError;
        if (count >= out_ders.len) return HandshakeError.TooManyCertificates;
        out_ders[count] = der;
        count += 1;
    }
    return count;
}

/// RFC 8446 §4.4.3 CertificateVerify signed content: 64 spaces || context string || 0x00 || transcript_hash.
pub fn buildCertVerifyInput(is_server: bool, transcript_hash: []const u8, out: *[147]u8) []u8 {
    const server_ctx = "TLS 1.3, server CertificateVerify";
    const client_ctx = "TLS 1.3, client CertificateVerify";
    const ctx = if (is_server) server_ctx else client_ctx;

    @memset(out[0..64], 0x20);
    @memcpy(out[64 .. 64 + ctx.len], ctx);
    out[64 + ctx.len] = 0x00;
    const off = 64 + ctx.len + 1;
    @memcpy(out[off .. off + transcript_hash.len], transcript_hash);
    return out[0 .. off + transcript_hash.len];
}

pub fn buildCertificateVerify(scheme: SignatureScheme, signature: []const u8, out: []u8) HandshakeError![]u8 {
    var w = Writer.init(out);
    try w.putU8(@backingInt(HandshakeType.certificate_verify));
    const msg_off = try w.beginLen24();
    try w.putU16(@backingInt(scheme));
    try w.putU16(@intCast(signature.len));
    try w.putSlice(signature);
    try w.finishLen24(msg_off);
    return w.written();
}

pub const ParsedCertificateVerify = struct {
    scheme: SignatureScheme,
    signature: []const u8,
};

pub fn parseCertificateVerify(body: []const u8) HandshakeError!ParsedCertificateVerify {
    var r = Reader.init(body);
    const scheme: SignatureScheme = @fromBackingInt(@intCast(try r.readU16()));
    const sig = try r.readVec16();
    try r.expectEnd();
    if (sig.len == 0) return HandshakeError.DecodeError;
    return .{ .scheme = scheme, .signature = sig };
}

pub fn buildFinished(verify_data: []const u8, out: []u8) HandshakeError![]u8 {
    var w = Writer.init(out);
    try w.putU8(@backingInt(HandshakeType.finished));
    try w.putU24(@intCast(verify_data.len));
    try w.putSlice(verify_data);
    return w.written();
}

pub fn parseFinished(body: []const u8, expected_len: usize) HandshakeError![]const u8 {
    if (body.len != expected_len) return HandshakeError.DecodeError;
    return body;
}

pub fn buildKeyUpdate(request_update: bool, out: []u8) HandshakeError![]u8 {
    var w = Writer.init(out);
    try w.putU8(@backingInt(HandshakeType.key_update));
    try w.putU24(1);
    try w.putU8(if (request_update) 1 else 0);
    return w.written();
}

pub fn parseKeyUpdate(body: []const u8) HandshakeError!bool {
    if (body.len != 1) return HandshakeError.DecodeError;
    return switch (body[0]) {
        0 => false,
        1 => true,
        else => HandshakeError.IllegalParameter,
    };
}
