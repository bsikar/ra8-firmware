//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 8446 §4 TLS 1.3 Handshake wire codecs (bounded buffers, zero heap alloc).

const std = @import("std");
const ks = @import("key_schedule.zig");
const wire = @import("wire.zig");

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
    alpn = 16,
    pre_shared_key = 41,
    supported_versions = 43,
    cookie = 44,
    psk_key_exchange_modes = 45,
    key_share = 51,
    _,
};

pub const PskKeyExchangeMode = enum(u8) {
    psk_ke = 0,
    psk_dhe_ke = 1,
    _,
};

pub const PskOffer = struct {
    identity: []const u8,
    obfuscated_ticket_age: u32,
    binder_len: usize,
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

pub const Writer = wire.Writer;
pub const Reader = wire.Reader;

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
    alpn_protocols: []const []const u8 = &.{},
    cookie: ?[]const u8 = null,
    psk_offer: ?PskOffer = null,
};

/// Serializes a complete RFC 8446 ClientHello handshake message (with 4-byte header).
pub fn buildClientHello(params: ClientHelloParams, out: []u8) HandshakeError![]u8 {
    return buildClientHelloWithBinder(params, out, null);
}

/// Builds a ClientHello handshake message; if `params.psk_offer` is set, appends
/// `psk_key_exchange_modes` and `pre_shared_key` (as the final extension per RFC 8446 §4.2.11)
/// with a zero-filled binder placeholder and writes the exact truncation offset (relative to
/// the start of the returned handshake message) into `out_binders_offset`.
pub fn buildClientHelloWithBinder(
    params: ClientHelloParams,
    out: []u8,
    out_binders_offset: ?*usize,
) HandshakeError![]u8 {
    var w = Writer.init(out);
    try w.putU8(@backingInt(HandshakeType.client_hello));
    const msg_len_off = try w.beginLen24();

    try w.putU16(tls_version_12); // legacy_version
    try w.putSlice(&params.random);
    if (params.legacy_session_id.len > 32) return HandshakeError.IllegalParameter;
    try w.putU8(@intCast(params.legacy_session_id.len));
    try w.putSlice(params.legacy_session_id);

    // cipher_suites
    if (params.cipher_suites.len == 0 or params.cipher_suites.len > 0x7FFF) return HandshakeError.IllegalParameter;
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

    // 6. ALPN (RFC 7301)
    if (params.alpn_protocols.len > 0) {
        try w.putU16(@backingInt(ExtensionType.alpn));
        const alpn_ext_off = try w.beginLen16();
        const alpn_list_off = try w.beginLen16();
        for (params.alpn_protocols) |proto| {
            if (proto.len == 0 or proto.len > 255) return HandshakeError.IllegalParameter;
            try w.putU8(@intCast(proto.len));
            try w.putSlice(proto);
        }
        try w.finishLen16(alpn_list_off);
        try w.finishLen16(alpn_ext_off);
    }

    // 7. Cookie (RFC 8446 §4.2.2, echoed after HelloRetryRequest)
    if (params.cookie) |ck| {
        if (ck.len == 0 or ck.len > 0xFFFF) return HandshakeError.IllegalParameter;
        try w.putU16(@backingInt(ExtensionType.cookie));
        const ck_ext_off = try w.beginLen16();
        try w.putU16(@intCast(ck.len));
        try w.putSlice(ck);
        try w.finishLen16(ck_ext_off);
    }

    // 8. psk_key_exchange_modes (advertised unconditionally so peers may issue NewSessionTicket per RFC 8446 §4.2.9)
    try w.putU16(@backingInt(ExtensionType.psk_key_exchange_modes));
    try w.putU16(2);
    try w.putU8(1);
    try w.putU8(@backingInt(PskKeyExchangeMode.psk_dhe_ke));

    // 9. pre_shared_key (MUST be the last extension per RFC 8446 §4.2.11)
    if (params.psk_offer) |psk| {
        if (psk.identity.len == 0 or psk.identity.len > 0xFFFF or psk.binder_len < 32 or psk.binder_len > 64) {
            return HandshakeError.IllegalParameter;
        }
        try w.putU16(@backingInt(ExtensionType.pre_shared_key));
        const psk_ext_off = try w.beginLen16();
        const id_list_off = try w.beginLen16();
        try w.putU16(@intCast(psk.identity.len));
        try w.putSlice(psk.identity);
        var age_b: [4]u8 = undefined;
        std.mem.writeInt(u32, &age_b, psk.obfuscated_ticket_age, .big);
        try w.putSlice(&age_b);
        try w.finishLen16(id_list_off);

        if (out_binders_offset) |ptr| ptr.* = w.pos;
        const binders_off = try w.beginLen16();
        try w.putU8(@intCast(psk.binder_len));
        var zeros: [64]u8 = @splat(0);
        try w.putSlice(zeros[0..psk.binder_len]);
        try w.finishLen16(binders_off);
        try w.finishLen16(psk_ext_off);
    }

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
    supported_groups: [4]NamedGroup = undefined,
    supported_group_count: usize = 0,
    key_shares: [4]KeyShareEntry = undefined,
    key_share_count: usize = 0,
    alpn_protocols: [8][]const u8 = undefined,
    alpn_count: usize = 0,
    cookie: ?[]const u8 = null,
    psk_dhe_ke: bool = false,
    psk_identity: ?[]const u8 = null,
    psk_obfuscated_age: u32 = 0,
    psk_binder: ?[]const u8 = null,
    /// Byte offset inside the ClientHello *body* where the 2-byte binders vector begins.
    psk_binders_body_offset: usize = 0,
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

    const ext_base_in_body = body.len - ext_bytes.len;
    var er = Reader.init(ext_bytes);
    var saw_psk = false;
    var seen_exts: [32]u16 = undefined;
    var seen_ext_count: usize = 0;
    while (er.remaining() > 0) {
        if (saw_psk) return HandshakeError.IllegalParameter; // RFC 8446 §4.2.11: PSK must be last
        const ext_raw = try er.readU16();
        try recordUniqueExt(&seen_exts, &seen_ext_count, ext_raw);
        const ext_type: ExtensionType = @fromBackingInt(ext_raw);
        const ext_val = try er.readVec16();
        const ext_val_body_off = ext_base_in_body + (er.pos - ext_val.len);
        switch (ext_type) {
            .server_name => {
                var sr = Reader.init(ext_val);
                const list = try sr.readVec16();
                try sr.expectEnd();
                if (list.len == 0) return HandshakeError.DecodeError;
                var lr = Reader.init(list);
                var saw_host_name = false;
                while (lr.remaining() > 0) {
                    const name_type = try lr.readU8();
                    const host = try lr.readVec16();
                    if (name_type == 0) {
                        if (host.len == 0) return HandshakeError.DecodeError;
                        if (saw_host_name) return HandshakeError.IllegalParameter;
                        saw_host_name = true;
                        ch.server_name = host;
                    }
                }
            },
            .supported_versions => {
                var vr = Reader.init(ext_val);
                const list = try vr.readVec8();
                try vr.expectEnd();
                if (list.len == 0 or (list.len % 2) != 0) return HandshakeError.DecodeError;
                var lr = Reader.init(list);
                while (lr.remaining() > 0) {
                    if (try lr.readU16() == tls_version_13) ch.supports_tls13 = true;
                }
            },
            .supported_groups => {
                var gr = Reader.init(ext_val);
                const list = try gr.readVec16();
                try gr.expectEnd();
                if ((list.len % 2) != 0) return HandshakeError.DecodeError;
                var lr = Reader.init(list);
                while (lr.remaining() > 0) {
                    const grp: NamedGroup = @fromBackingInt(@intCast(try lr.readU16()));
                    if (grp.keyShareLen() != null and ch.supported_group_count < ch.supported_groups.len) {
                        ch.supported_groups[ch.supported_group_count] = grp;
                        ch.supported_group_count += 1;
                    }
                }
            },
            .key_share => {
                var kr = Reader.init(ext_val);
                const list = try kr.readVec16();
                try kr.expectEnd();
                var lr = Reader.init(list);
                var seen_groups: [16]u16 = undefined;
                var seen_group_count: usize = 0;
                while (lr.remaining() > 0) {
                    const group_raw = try lr.readU16();
                    for (seen_groups[0..seen_group_count]) |prev| {
                        if (prev == group_raw) return HandshakeError.IllegalParameter;
                    }
                    if (seen_group_count < seen_groups.len) {
                        seen_groups[seen_group_count] = group_raw;
                        seen_group_count += 1;
                    }
                    const group: NamedGroup = @fromBackingInt(group_raw);
                    const kex = try lr.readVec16();
                    if (group.keyShareLen()) |expected_len| {
                        if (kex.len != expected_len) return HandshakeError.IllegalParameter;
                        if (ch.key_share_count < ch.key_shares.len) {
                            ch.key_shares[ch.key_share_count] = .{ .group = group, .key_exchange = kex };
                            ch.key_share_count += 1;
                        }
                    }
                }
            },
            .alpn => {
                var ar = Reader.init(ext_val);
                const list = try ar.readVec16();
                try ar.expectEnd();
                if (list.len == 0) return HandshakeError.DecodeError;
                var lr = Reader.init(list);
                while (lr.remaining() > 0) {
                    const proto = try lr.readVec8();
                    if (proto.len == 0) return HandshakeError.DecodeError;
                    if (ch.alpn_count < ch.alpn_protocols.len) {
                        ch.alpn_protocols[ch.alpn_count] = proto;
                        ch.alpn_count += 1;
                    }
                }
            },
            .cookie => {
                var cr = Reader.init(ext_val);
                const ck = try cr.readVec16();
                try cr.expectEnd();
                if (ck.len == 0) return HandshakeError.DecodeError;
                ch.cookie = ck;
            },
            .psk_key_exchange_modes => {
                var mr = Reader.init(ext_val);
                const list = try mr.readVec8();
                try mr.expectEnd();
                if (list.len == 0) return HandshakeError.DecodeError;
                for (list) |m| {
                    if (m == @backingInt(PskKeyExchangeMode.psk_dhe_ke)) ch.psk_dhe_ke = true;
                }
            },
            .pre_shared_key => {
                saw_psk = true;
                var pr = Reader.init(ext_val);
                const id_list = try pr.readVec16();
                const binders_off_in_ext = pr.pos;
                const binder_list = try pr.readVec16();
                try pr.expectEnd();
                if (id_list.len == 0 or binder_list.len == 0) return HandshakeError.DecodeError;

                var idr = Reader.init(id_list);
                const first_id = try idr.readVec16();
                const age_b = try idr.readSlice(4);
                if (first_id.len == 0) return HandshakeError.DecodeError;
                var id_count: usize = 1;
                while (idr.remaining() > 0) {
                    const next_id = try idr.readVec16();
                    _ = try idr.readSlice(4);
                    if (next_id.len == 0) return HandshakeError.DecodeError;
                    id_count += 1;
                }

                var br = Reader.init(binder_list);
                const first_binder = try br.readVec8();
                if (first_binder.len < 32) return HandshakeError.DecodeError;
                var binder_count: usize = 1;
                while (br.remaining() > 0) {
                    const next_b = try br.readVec8();
                    if (next_b.len < 32) return HandshakeError.DecodeError;
                    binder_count += 1;
                }
                if (id_count != binder_count) return HandshakeError.IllegalParameter;

                ch.psk_identity = first_id;
                ch.psk_obfuscated_age = std.mem.readInt(u32, age_b[0..4], .big);
                ch.psk_binder = first_binder;
                ch.psk_binders_body_offset = ext_val_body_off + binders_off_in_ext;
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
    selected_psk_identity: ?u16 = null,
};

pub fn buildServerHello(params: ServerHelloParams, out: []u8) HandshakeError![]u8 {
    var w = Writer.init(out);
    try w.putU8(@backingInt(HandshakeType.server_hello));
    const msg_off = try w.beginLen24();

    if (params.legacy_session_id_echo.len > 32) return HandshakeError.IllegalParameter;
    if (params.key_share.key_exchange.len > 0xFFFF) return HandshakeError.IllegalParameter;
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

    if (params.selected_psk_identity) |id| {
        try w.putU16(@backingInt(ExtensionType.pre_shared_key));
        try w.putU16(2);
        try w.putU16(id);
    }

    try w.finishLen16(ext_off);
    try w.finishLen24(msg_off);
    return w.written();
}

pub const ParsedServerHello = struct {
    random: [32]u8,
    legacy_session_id_echo: []const u8,
    cipher_suite: ks.CipherSuite,
    key_share: KeyShareEntry,
    selected_psk_identity: ?u16 = null,
    is_hello_retry_request: bool = false,
    hrr_selected_group: ?NamedGroup = null,
    hrr_cookie: ?[]const u8 = null,
};

pub fn buildHelloRetryRequest(
    legacy_session_id_echo: []const u8,
    cipher_suite: ks.CipherSuite,
    selected_group: NamedGroup,
    cookie: ?[]const u8,
    out: []u8,
) HandshakeError![]u8 {
    var w = Writer.init(out);
    try w.putU8(@backingInt(HandshakeType.server_hello));
    const msg_off = try w.beginLen24();

    if (legacy_session_id_echo.len > 32) return HandshakeError.IllegalParameter;
    try w.putU16(tls_version_12);
    try w.putSlice(&hello_retry_request_random);
    try w.putU8(@intCast(legacy_session_id_echo.len));
    try w.putSlice(legacy_session_id_echo);
    try w.putU16(@backingInt(cipher_suite));
    try w.putU8(0);

    const ext_off = try w.beginLen16();
    try w.putU16(@backingInt(ExtensionType.supported_versions));
    try w.putU16(2);
    try w.putU16(tls_version_13);

    try w.putU16(@backingInt(ExtensionType.key_share));
    try w.putU16(2);
    try w.putU16(@backingInt(selected_group));

    if (cookie) |ck| {
        if (ck.len == 0 or ck.len > 0xFFFF) return HandshakeError.IllegalParameter;
        try w.putU16(@backingInt(ExtensionType.cookie));
        const ck_off = try w.beginLen16();
        try w.putU16(@intCast(ck.len));
        try w.putSlice(ck);
        try w.finishLen16(ck_off);
    }

    try w.finishLen16(ext_off);
    try w.finishLen24(msg_off);
    return w.written();
}

pub fn parseServerHello(body: []const u8) HandshakeError!ParsedServerHello {
    const sh = try parseServerHelloOrHrr(body);
    if (sh.is_hello_retry_request) return HandshakeError.HelloRetryNotSupported;
    return sh;
}

pub fn parseServerHelloOrHrr(body: []const u8) HandshakeError!ParsedServerHello {
    var r = Reader.init(body);
    const legacy_ver = try r.readU16();
    if (legacy_ver != tls_version_12) return HandshakeError.UnsupportedVersion;

    const random = (try r.readSlice(32))[0..32].*;
    const is_hrr = std.mem.eql(u8, &random, &hello_retry_request_random);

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
    var hrr_group: ?NamedGroup = null;
    var hrr_cookie: ?[]const u8 = null;
    var selected_psk: ?u16 = null;
    var er = Reader.init(ext_bytes);
    var seen_exts: [32]u16 = undefined;
    var seen_ext_count: usize = 0;
    while (er.remaining() > 0) {
        const ext_raw = try er.readU16();
        try recordUniqueExt(&seen_exts, &seen_ext_count, ext_raw);
        const ext_type: ExtensionType = @fromBackingInt(ext_raw);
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
                if (is_hrr) {
                    if (kr.remaining() != 0) return HandshakeError.HelloRetryNotSupported;
                    if (group.keyShareLen() == null) return HandshakeError.UnsupportedGroup;
                    hrr_group = group;
                } else {
                    const kex = try kr.readVec16();
                    try kr.expectEnd();
                    const expected_len = group.keyShareLen() orelse return HandshakeError.UnsupportedGroup;
                    if (kex.len != expected_len) return HandshakeError.IllegalParameter;
                    key_share = .{ .group = group, .key_exchange = kex };
                }
            },
            .cookie => {
                if (!is_hrr) return HandshakeError.IllegalParameter;
                var cr = Reader.init(ext_val);
                const ck = try cr.readVec16();
                try cr.expectEnd();
                if (ck.len == 0) return HandshakeError.DecodeError;
                hrr_cookie = ck;
            },
            .pre_shared_key => {
                if (is_hrr) return HandshakeError.IllegalParameter;
                var pr = Reader.init(ext_val);
                selected_psk = try pr.readU16();
                try pr.expectEnd();
            },
            else => {},
        }
    }

    if (!has_ver) return HandshakeError.UnsupportedVersion;
    if (is_hrr) {
        if (hrr_group == null and hrr_cookie == null) return HandshakeError.MissingExtension;
        return .{
            .random = random,
            .legacy_session_id_echo = session_id,
            .cipher_suite = cipher_suite,
            .key_share = .{ .group = hrr_group orelse .x25519, .key_exchange = &.{} },
            .is_hello_retry_request = true,
            .hrr_selected_group = hrr_group,
            .hrr_cookie = hrr_cookie,
        };
    }

    const share = key_share orelse return HandshakeError.MissingExtension;
    return .{
        .random = random,
        .legacy_session_id_echo = session_id,
        .cipher_suite = cipher_suite,
        .key_share = share,
        .selected_psk_identity = selected_psk,
    };
}

pub const ParsedEncryptedExtensions = struct {
    alpn: ?[]const u8 = null,
};

pub fn buildEncryptedExtensionsWithAlpn(alpn: ?[]const u8, out: []u8) HandshakeError![]u8 {
    var w = Writer.init(out);
    try w.putU8(@backingInt(HandshakeType.encrypted_extensions));
    const msg_off = try w.beginLen24();
    const ext_off = try w.beginLen16();
    if (alpn) |proto| {
        if (proto.len == 0 or proto.len > 255) return HandshakeError.IllegalParameter;
        try w.putU16(@backingInt(ExtensionType.alpn));
        const e_off = try w.beginLen16();
        const list_off = try w.beginLen16();
        try w.putU8(@intCast(proto.len));
        try w.putSlice(proto);
        try w.finishLen16(list_off);
        try w.finishLen16(e_off);
    }
    try w.finishLen16(ext_off);
    try w.finishLen24(msg_off);
    return w.written();
}

pub fn buildEncryptedExtensions(out: []u8) HandshakeError![]u8 {
    return buildEncryptedExtensionsWithAlpn(null, out);
}

pub fn parseEncryptedExtensionsInfo(body: []const u8) HandshakeError!ParsedEncryptedExtensions {
    var r = Reader.init(body);
    const ext_bytes = try r.readVec16();
    try r.expectEnd();
    var info: ParsedEncryptedExtensions = .{};
    var er = Reader.init(ext_bytes);
    var seen_exts: [32]u16 = undefined;
    var seen_ext_count: usize = 0;
    while (er.remaining() > 0) {
        const ext_raw = try er.readU16();
        try recordUniqueExt(&seen_exts, &seen_ext_count, ext_raw);
        const ext_type: ExtensionType = @fromBackingInt(ext_raw);
        const ext_val = try er.readVec16();
        switch (ext_type) {
            .alpn => {
                var ar = Reader.init(ext_val);
                const list = try ar.readVec16();
                try ar.expectEnd();
                var lr = Reader.init(list);
                const proto = try lr.readVec8();
                try lr.expectEnd();
                if (proto.len == 0) return HandshakeError.DecodeError;
                info.alpn = proto;
            },
            else => {},
        }
    }
    return info;
}

pub fn parseEncryptedExtensions(body: []const u8) HandshakeError!void {
    _ = try parseEncryptedExtensionsInfo(body);
}

pub const ParsedCertificateRequest = struct {
    context: []const u8,
    sig_algs: [8]SignatureScheme = undefined,
    sig_alg_count: usize = 0,

    pub fn allowsScheme(self: *const ParsedCertificateRequest, scheme: SignatureScheme) bool {
        for (self.sig_algs[0..self.sig_alg_count]) |alg| {
            if (alg == scheme) return true;
        }
        return false;
    }
};

/// RFC 8446 §4.3.2 CertificateRequest message builder.
pub fn buildCertificateRequest(
    context: []const u8,
    sig_algs: []const SignatureScheme,
    out: []u8,
) HandshakeError![]u8 {
    if (context.len > 255 or sig_algs.len == 0 or sig_algs.len > 0x7FFF) return HandshakeError.IllegalParameter;
    var w = Writer.init(out);
    try w.putU8(@backingInt(HandshakeType.certificate_request));
    const msg_off = try w.beginLen24();
    try w.putU8(@intCast(context.len));
    try w.putSlice(context);

    const ext_off = try w.beginLen16();
    try w.putU16(@backingInt(ExtensionType.signature_algorithms));
    const sa_ext_off = try w.beginLen16();
    try w.putU16(@intCast(sig_algs.len * 2));
    for (sig_algs) |alg| try w.putU16(@backingInt(alg));
    try w.finishLen16(sa_ext_off);
    try w.finishLen16(ext_off);

    try w.finishLen24(msg_off);
    return w.written();
}

/// RFC 8446 §4.3.2 CertificateRequest message parser.
pub fn parseCertificateRequest(body: []const u8) HandshakeError!ParsedCertificateRequest {
    var r = Reader.init(body);
    const ctx = try r.readVec8();
    const ext_bytes = try r.readVec16();
    try r.expectEnd();

    var cr = ParsedCertificateRequest{ .context = ctx };
    var has_sig_algs = false;
    var er = Reader.init(ext_bytes);
    var seen_exts: [32]u16 = undefined;
    var seen_ext_count: usize = 0;
    while (er.remaining() > 0) {
        const ext_raw = try er.readU16();
        try recordUniqueExt(&seen_exts, &seen_ext_count, ext_raw);
        const ext_type: ExtensionType = @fromBackingInt(ext_raw);
        const ext_val = try er.readVec16();
        switch (ext_type) {
            .signature_algorithms => {
                var sr = Reader.init(ext_val);
                const list = try sr.readVec16();
                try sr.expectEnd();
                if (list.len == 0 or (list.len % 2) != 0) return HandshakeError.DecodeError;
                var lr = Reader.init(list);
                while (lr.remaining() > 0) {
                    const scheme: SignatureScheme = @fromBackingInt(@intCast(try lr.readU16()));
                    if (cr.sig_alg_count < cr.sig_algs.len) {
                        cr.sig_algs[cr.sig_alg_count] = scheme;
                        cr.sig_alg_count += 1;
                    }
                }
                has_sig_algs = true;
            },
            else => {},
        }
    }
    if (!has_sig_algs) return HandshakeError.MissingExtension;
    return cr;
}

pub fn buildCertificateWithContext(
    context: []const u8,
    chain_ders: []const []const u8,
    out: []u8,
) HandshakeError![]u8 {
    if (context.len > 255) return HandshakeError.IllegalParameter;
    var w = Writer.init(out);
    try w.putU8(@backingInt(HandshakeType.certificate));
    const msg_off = try w.beginLen24();
    try w.putU8(@intCast(context.len));
    try w.putSlice(context);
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

pub fn buildCertificate(chain_ders: []const []const u8, out: []u8) HandshakeError![]u8 {
    return buildCertificateWithContext(&.{}, chain_ders, out);
}

pub fn parseCertificateWithContext(
    body: []const u8,
    out_ders: [][]const u8,
    out_context: *[]const u8,
) HandshakeError!usize {
    var r = Reader.init(body);
    out_context.* = try r.readVec8();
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

pub fn parseCertificate(body: []const u8, out_ders: [][]const u8) HandshakeError!usize {
    var req_ctx: []const u8 = &.{};
    const count = try parseCertificateWithContext(body, out_ders, &req_ctx);
    if (req_ctx.len != 0) return HandshakeError.IllegalParameter;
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

fn recordUniqueExt(seen: *[32]u16, count: *usize, ext_raw: u16) HandshakeError!void {
    for (seen[0..count.*]) |prev| {
        if (prev == ext_raw) return HandshakeError.IllegalParameter;
    }
    if (count.* >= seen.len) return HandshakeError.IllegalParameter;
    seen[count.*] = ext_raw;
    count.* += 1;
}

pub fn buildCertificateVerify(scheme: SignatureScheme, signature: []const u8, out: []u8) HandshakeError![]u8 {
    if (signature.len > 0xFFFF) return HandshakeError.IllegalParameter;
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
    if (verify_data.len > 0xFFFFFF) return HandshakeError.IllegalParameter;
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
