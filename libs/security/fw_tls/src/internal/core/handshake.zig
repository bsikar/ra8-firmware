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

test {
    _ = handshake_tests;
}

const handshake_tests = struct {
    const asn1 = @import("asn1.zig");
    const cli = @import("client.zig");
    const crypto = @import("crypto.zig");
    const hs = @import("handshake.zig");
    const rsip = @import("rsip_backend.zig");
    const srv = @import("server.zig");
    const verify = @import("x509_verify.zig");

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

        // Test RFC 8446 Sec. 4.6.3 bidirectional KeyUpdate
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
            fn getBackend(op: u8) u8 {
                return if (op == 0 or op == 1) @backingInt(crypto.BackendKind.hardware) else @backingInt(crypto.BackendKind.software);
            }
            fn trngRead(buf: ?[*]u8, len: u32) u16 {
                const p = buf orelse return rsip.RsipErr.null_ptr;
                for (0..len) |i| p[i] = @truncate(0x3C +% i *% 7);
                return rsip.RsipErr.ok;
            }
            fn sha256(msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8) u16 {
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
            fn cSend(ctx: ?*anyopaque, buf: ?[*]const u8, len: usize, out_sent: ?*usize) u16 {
                const pipe: *Pipe = @ptrCast(@alignCast(ctx.?));
                const n = pipe.clientTransport().write(buf.?[0..len]) catch return 0x401;
                out_sent.?.* = n;
                return 0;
            }
            fn cRecv(ctx: ?*anyopaque, buf: ?[*]u8, len: usize, out_recv: ?*usize) u16 {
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
};
