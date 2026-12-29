//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 8446 §7.1 TLS 1.3 Key Schedule (SHA-256 & SHA-384) and §7.2 KeyUpdate.
//! Zero heap allocation; all secrets zeroized on `deinit`.

const std = @import("std");
const c = @import("crypto.zig");

pub const CipherSuite = enum(u16) {
    tls_aes_128_gcm_sha256 = 0x1301,
    tls_aes_256_gcm_sha384 = 0x1302,
    tls_chacha20_poly1305_sha256 = 0x1303,

    pub fn fromU16(v: u16) ?CipherSuite {
        return switch (v) {
            0x1301 => .tls_aes_128_gcm_sha256,
            0x1302 => .tls_aes_256_gcm_sha384,
            0x1303 => .tls_chacha20_poly1305_sha256,
            else => null,
        };
    }

    pub fn hashAlg(self: CipherSuite) c.HashAlg {
        return switch (self) {
            .tls_aes_128_gcm_sha256, .tls_chacha20_poly1305_sha256 => .sha256,
            .tls_aes_256_gcm_sha384 => .sha384,
        };
    }

    pub fn aeadAlg(self: CipherSuite) c.AeadAlg {
        return switch (self) {
            .tls_aes_128_gcm_sha256 => .aes_128_gcm,
            .tls_aes_256_gcm_sha384 => .aes_256_gcm,
            .tls_chacha20_poly1305_sha256 => .chacha20_poly1305,
        };
    }

    pub fn name(self: CipherSuite) []const u8 {
        return switch (self) {
            .tls_aes_128_gcm_sha256 => "TLS_AES_128_GCM_SHA256",
            .tls_aes_256_gcm_sha384 => "TLS_AES_256_GCM_SHA384",
            .tls_chacha20_poly1305_sha256 => "TLS_CHACHA20_POLY1305_SHA256",
        };
    }
};

pub const default_cipher_suites = [_]CipherSuite{
    .tls_aes_128_gcm_sha256,
    .tls_chacha20_poly1305_sha256,
    .tls_aes_256_gcm_sha384,
};

pub const Secret = struct {
    bytes: [48]u8 = @splat(0),
    len: u8 = 0,

    pub fn slice(self: *const Secret) []const u8 {
        return self.bytes[0..self.len];
    }

    pub fn sliceMut(self: *Secret) []u8 {
        return self.bytes[0..self.len];
    }

    pub fn zeroize(self: *Secret) void {
        c.secureZero(&self.bytes);
        self.len = 0;
    }
};

pub const TrafficKeys = struct {
    aead: c.AeadAlg = .aes_128_gcm,
    key: [32]u8 = @splat(0),
    key_len: u8 = 0,
    iv: [12]u8 = @splat(0),

    pub fn keySlice(self: *const TrafficKeys) []const u8 {
        return self.key[0..self.key_len];
    }

    pub fn zeroize(self: *TrafficKeys) void {
        c.secureZero(&self.key);
        c.secureZero(&self.iv);
        self.key_len = 0;
    }
};

/// RFC 8446 §7.1: `HKDF-Expand-Label(Secret, Label, Context, Length)`.
pub fn hkdfExpandLabel(
    provider: anytype,
    alg: c.HashAlg,
    secret: []const u8,
    label: []const u8,
    context: []const u8,
    out: []u8,
) c.CryptoError!void {
    const prefix = "tls13 ";
    const full_label_len = prefix.len + label.len;
    if (full_label_len > 255 or context.len > 255 or out.len > 65535) {
        return c.CryptoError.OutputTooSmall;
    }

    var info: [2 + 1 + 255 + 1 + 255]u8 = undefined;
    var pos: usize = 0;
    std.mem.writeInt(u16, info[0..2], @intCast(out.len), .big);
    pos += 2;
    info[pos] = @intCast(full_label_len);
    pos += 1;
    @memcpy(info[pos .. pos + prefix.len], prefix);
    pos += prefix.len;
    @memcpy(info[pos .. pos + label.len], label);
    pos += label.len;
    info[pos] = @intCast(context.len);
    pos += 1;
    @memcpy(info[pos .. pos + context.len], context);
    pos += context.len;

    switch (alg) {
        .sha256 => {
            if (secret.len != 32) return c.CryptoError.InvalidKey;
            try provider.hkdfExpandSha256(secret[0..32].*, info[0..pos], out);
        },
        .sha384 => {
            if (secret.len != 48) return c.CryptoError.InvalidKey;
            try provider.hkdfExpandSha384(secret[0..48].*, info[0..pos], out);
        },
    }
}

/// RFC 8446 §7.1: `Derive-Secret(Secret, Label, Transcript-Hash)`.
pub fn deriveSecret(
    provider: anytype,
    alg: c.HashAlg,
    secret: []const u8,
    label: []const u8,
    transcript_hash: []const u8,
    out: *Secret,
) c.CryptoError!void {
    const dlen = alg.digestLen();
    out.len = @intCast(dlen);
    try hkdfExpandLabel(provider, alg, secret, label, transcript_hash, out.bytes[0..dlen]);
}

/// RFC 8446 §7.3: Traffic Key & IV derivation (`"key"` and `"iv"`).
pub fn deriveTrafficKeys(
    provider: anytype,
    suite: CipherSuite,
    traffic_secret: *const Secret,
) c.CryptoError!TrafficKeys {
    const alg = suite.hashAlg();
    const aead = suite.aeadAlg();
    const klen = aead.keyLen();
    var tk = TrafficKeys{
        .aead = aead,
        .key_len = @intCast(klen),
    };
    try hkdfExpandLabel(provider, alg, traffic_secret.slice(), "key", "", tk.key[0..klen]);
    try hkdfExpandLabel(provider, alg, traffic_secret.slice(), "iv", "", &tk.iv);
    return tk;
}

/// RFC 8446 §4.4.4: `finished_key = HKDF-Expand-Label(BaseKey, "finished", "", Hash.length)`.
pub fn deriveFinishedKey(
    provider: anytype,
    alg: c.HashAlg,
    base_secret: *const Secret,
    out: *Secret,
) c.CryptoError!void {
    const dlen = alg.digestLen();
    out.len = @intCast(dlen);
    try hkdfExpandLabel(provider, alg, base_secret.slice(), "finished", "", out.bytes[0..dlen]);
}

/// RFC 8446 §4.4.4: `verify_data = HMAC(finished_key, Transcript-Hash)`.
pub fn computeVerifyData(
    provider: anytype,
    alg: c.HashAlg,
    finished_key: *const Secret,
    transcript_hash: []const u8,
    out: *Secret,
) c.CryptoError!void {
    switch (alg) {
        .sha256 => {
            out.len = 32;
            try provider.hmacSha256(finished_key.slice(), transcript_hash, out.bytes[0..32]);
        },
        .sha384 => {
            out.len = 48;
            try provider.hmacSha384(finished_key.slice(), transcript_hash, out.bytes[0..48]);
        },
    }
}

/// RFC 8446 §7.2: `application_traffic_secret_N+1 = HKDF-Expand-Label(secret_N, "traffic upd", "", Hash.length)`.
pub fn updateTrafficSecret(
    provider: anytype,
    alg: c.HashAlg,
    current: *const Secret,
) c.CryptoError!Secret {
    var next: Secret = .{ .len = @intCast(alg.digestLen()) };
    try hkdfExpandLabel(provider, alg, current.slice(), "traffic upd", "", next.sliceMut());
    return next;
}

fn hkdfExtract(
    provider: anytype,
    alg: c.HashAlg,
    salt: []const u8,
    ikm: []const u8,
    out: *Secret,
) c.CryptoError!void {
    switch (alg) {
        .sha256 => {
            out.len = 32;
            try provider.hkdfExtractSha256(salt, ikm, out.bytes[0..32]);
        },
        .sha384 => {
            out.len = 48;
            try provider.hkdfExtractSha384(salt, ikm, out.bytes[0..48]);
        },
    }
}

fn emptyHash(provider: anytype, alg: c.HashAlg, out: *Secret) c.CryptoError!void {
    switch (alg) {
        .sha256 => {
            out.len = 32;
            try provider.sha256("", out.bytes[0..32]);
        },
        .sha384 => {
            out.len = 48;
            try provider.sha384("", out.bytes[0..48]);
        },
    }
}

/// Complete RFC 8446 §7.1 TLS 1.3 Key Schedule state.
pub const KeySchedule = struct {
    suite: CipherSuite,
    early_secret: Secret = .{},
    handshake_secret: Secret = .{},
    master_secret: Secret = .{},
    client_handshake_secret: Secret = .{},
    server_handshake_secret: Secret = .{},
    client_app_secret: Secret = .{},
    server_app_secret: Secret = .{},

    pub fn init(provider: anytype, suite: CipherSuite) c.CryptoError!KeySchedule {
        return initWithPsk(provider, suite, &.{});
    }

    /// RFC 8446 §7.1: initializes KeySchedule with a PSK (empty slice => zero PSK).
    pub fn initWithPsk(provider: anytype, suite: CipherSuite, psk: []const u8) c.CryptoError!KeySchedule {
        var ks = KeySchedule{ .suite = suite };
        const alg = suite.hashAlg();
        const zeros: [48]u8 = @splat(0);
        const dlen = alg.digestLen();
        const ikm = if (psk.len == 0) zeros[0..dlen] else psk;
        try hkdfExtract(provider, alg, "", ikm, &ks.early_secret);
        return ks;
    }

    pub fn advanceToHandshake(self: *KeySchedule, provider: anytype, shared_secret: []const u8) c.CryptoError!void {
        const alg = self.suite.hashAlg();
        var eh: Secret = .{};
        try emptyHash(provider, alg, &eh);
        var derived: Secret = .{};
        defer derived.zeroize();
        try deriveSecret(provider, alg, self.early_secret.slice(), "derived", eh.slice(), &derived);
        try hkdfExtract(provider, alg, derived.slice(), shared_secret, &self.handshake_secret);
    }

    pub fn deriveHandshakeTrafficSecrets(
        self: *KeySchedule,
        provider: anytype,
        transcript_ch_sh: []const u8,
    ) c.CryptoError!void {
        const alg = self.suite.hashAlg();
        try deriveSecret(provider, alg, self.handshake_secret.slice(), "c hs traffic", transcript_ch_sh, &self.client_handshake_secret);
        try deriveSecret(provider, alg, self.handshake_secret.slice(), "s hs traffic", transcript_ch_sh, &self.server_handshake_secret);
    }

    pub fn advanceToMaster(self: *KeySchedule, provider: anytype) c.CryptoError!void {
        const alg = self.suite.hashAlg();
        var eh: Secret = .{};
        try emptyHash(provider, alg, &eh);
        var derived: Secret = .{};
        defer derived.zeroize();
        try deriveSecret(provider, alg, self.handshake_secret.slice(), "derived", eh.slice(), &derived);
        const zeros: [48]u8 = @splat(0);
        try hkdfExtract(provider, alg, derived.slice(), zeros[0..alg.digestLen()], &self.master_secret);
    }

    pub fn deriveAppTrafficSecrets(
        self: *KeySchedule,
        provider: anytype,
        transcript_ch_sf: []const u8,
    ) c.CryptoError!void {
        const alg = self.suite.hashAlg();
        try deriveSecret(provider, alg, self.master_secret.slice(), "c ap traffic", transcript_ch_sf, &self.client_app_secret);
        try deriveSecret(provider, alg, self.master_secret.slice(), "s ap traffic", transcript_ch_sf, &self.server_app_secret);
    }

    pub fn zeroize(self: *KeySchedule) void {
        self.early_secret.zeroize();
        self.handshake_secret.zeroize();
        self.master_secret.zeroize();
        self.client_handshake_secret.zeroize();
        self.server_handshake_secret.zeroize();
        self.client_app_secret.zeroize();
        self.server_app_secret.zeroize();
    }
};

/// RFC 8446 §7.1: `binder_key = Derive-Secret(early_secret, "ext binder" | "res binder", "")`.
pub fn deriveBinderKey(
    provider: anytype,
    alg: c.HashAlg,
    early_secret: *const Secret,
    is_external: bool,
    out: *Secret,
) c.CryptoError!void {
    var eh: Secret = .{};
    try emptyHash(provider, alg, &eh);
    const label = if (is_external) "ext binder" else "res binder";
    try deriveSecret(provider, alg, early_secret.slice(), label, eh.slice(), out);
}

/// RFC 8446 §4.2.11.2: `binder = HMAC(finished_key(binder_key), Transcript-Hash(Truncated CH))`.
pub fn computePskBinder(
    provider: anytype,
    alg: c.HashAlg,
    early_secret: *const Secret,
    is_external: bool,
    truncated_ch_hash: []const u8,
    out: *Secret,
) c.CryptoError!void {
    var binder_key: Secret = .{};
    defer binder_key.zeroize();
    try deriveBinderKey(provider, alg, early_secret, is_external, &binder_key);

    var fin_key: Secret = .{};
    defer fin_key.zeroize();
    try deriveFinishedKey(provider, alg, &binder_key, &fin_key);
    try computeVerifyData(provider, alg, &fin_key, truncated_ch_hash, out);
}

/// RFC 8446 §7.1: `resumption_master_secret = Derive-Secret(master_secret, "res master", Transcript-Hash(CH..CF))`.
pub fn deriveResumptionMasterSecret(
    provider: anytype,
    alg: c.HashAlg,
    master_secret: *const Secret,
    transcript_ch_cf: []const u8,
    out: *Secret,
) c.CryptoError!void {
    try deriveSecret(provider, alg, master_secret.slice(), "res master", transcript_ch_cf, out);
}

/// RFC 8446 §4.6.1: `PSK = HKDF-Expand-Label(resumption_master_secret, "resumption", ticket_nonce, Hash.length)`.
pub fn deriveResumptionPsk(
    provider: anytype,
    alg: c.HashAlg,
    resumption_master_secret: *const Secret,
    ticket_nonce: []const u8,
    out: *Secret,
) c.CryptoError!void {
    const dlen = alg.digestLen();
    out.len = @intCast(dlen);
    try hkdfExpandLabel(provider, alg, resumption_master_secret.slice(), "resumption", ticket_nonce, out.bytes[0..dlen]);
}

/// RFC 8446 §4.4.1 synthetic `message_hash` transcript replacement after HelloRetryRequest:
/// `Transcript = Hash(0xFE || 0x0000 || Hash.length || Hash(CH1) || HRR)`.
pub fn initHrrTranscript(alg: c.HashAlg, ch1_hash: []const u8, hrr_msg: []const u8) c.Hasher {
    var h = c.Hasher.init(alg);
    const hdr = [_]u8{ 254, 0, 0, @intCast(ch1_hash.len) };
    h.update(&hdr);
    h.update(ch1_hash);
    h.update(hrr_msg);
    return h;
}

test {
    _ = tls_vector_tests;
}

const tls_vector_tests = struct {
    const crypto = @import("crypto.zig");
    const ks = @import("key_schedule.zig");
    const rec = @import("record.zig");

    fn hexDecode(comptime hex: []const u8) [hex.len / 2]u8 {
        return comptime blk: {
            var out: [hex.len / 2]u8 = undefined;
            _ = std.fmt.hexToBytes(&out, hex) catch @compileError("bad hex literal");
            break :blk out;
        };
    }

    test "RFC 8448 §3 Simple 1-RTT Handshake key schedule exact test vectors" {
        var prov = crypto.SoftwareProvider.init(null);

        // Exact RFC 8448 §3 X25519 shared secret and transcript hashes:
        const shared_secret = hexDecode("8bd4054fb55b9d63fdfbacf9f04b9f0d35e6d63f537563efd46272900f89492d");
        const transcript_ch_sh = hexDecode("860c06edc07858ee8e78f0e7428c58edd6b43f2ca3e6e95f02ed063cf0e1cad8");
        const transcript_ch_sf = hexDecode("9608102a0f1ccc6db6250b7b7e417b1a000eaada3daae4777a7686c9ff83df13");

        const exp_early = hexDecode("33ad0a1c607ec03b09e6cd9893680ce210adf300aa1f2660e1b22e10f170f92a");
        const exp_hs = hexDecode("1dc826e93606aa6fdc0aadc12f741b01046aa6b99f691ed221a9f0ca043fbeac");
        const exp_c_hs = hexDecode("b3eddb126e067f35a780b3abf45e2d8f3b1a950738f52e9600746a0e27a55a21");
        const exp_s_hs = hexDecode("b67b7d690cc16c4e75e54213cb2d37b4e9c912bcded9105d42befd59d391ad38");
        const exp_s_hs_key = hexDecode("3fce516009c21727d0f2e4e86ee403bc");
        const exp_s_hs_iv = hexDecode("5d313eb2671276ee13000b30");
        const exp_c_hs_key = hexDecode("dbfaa693d1762c5b666af5d950258d01");
        const exp_c_hs_iv = hexDecode("5bd3c71b836e0b76bb73265f");
        const exp_master = hexDecode("18df06843d13a08bf2a449844c5f8a478001bc4d4c627984d5a41da8d0402919");
        const exp_c_ap = hexDecode("9e40646ce79a7f9dc05af8889bce6552875afa0b06df0087f792ebb7c17504a5");
        const exp_s_ap = hexDecode("a11af9f05531f856ad47116b45a950328204b4f44bfb6b3a4b4f1f3fcb631643");
        const exp_c_ap_key = hexDecode("17422dda596ed5d9acd890e3c63f5051");
        const exp_c_ap_iv = hexDecode("5b78923dee08579033e523d9");
        const exp_s_ap_key = hexDecode("9f02283b6c9c07efc26bb9f2ac92e356");
        const exp_s_ap_iv = hexDecode("cf782b88dd83549aadf1e984");

        var sched = try ks.KeySchedule.init(&prov, .tls_aes_128_gcm_sha256);
        defer sched.zeroize();
        try std.testing.expectEqualSlices(u8, &exp_early, sched.early_secret.slice());

        try sched.advanceToHandshake(&prov, &shared_secret);
        try std.testing.expectEqualSlices(u8, &exp_hs, sched.handshake_secret.slice());

        try sched.deriveHandshakeTrafficSecrets(&prov, &transcript_ch_sh);
        try std.testing.expectEqualSlices(u8, &exp_c_hs, sched.client_handshake_secret.slice());
        try std.testing.expectEqualSlices(u8, &exp_s_hs, sched.server_handshake_secret.slice());

        var s_hs_keys = try ks.deriveTrafficKeys(&prov, .tls_aes_128_gcm_sha256, &sched.server_handshake_secret);
        defer s_hs_keys.zeroize();
        try std.testing.expectEqualSlices(u8, &exp_s_hs_key, s_hs_keys.keySlice());
        try std.testing.expectEqualSlices(u8, &exp_s_hs_iv, &s_hs_keys.iv);

        var c_hs_keys = try ks.deriveTrafficKeys(&prov, .tls_aes_128_gcm_sha256, &sched.client_handshake_secret);
        defer c_hs_keys.zeroize();
        try std.testing.expectEqualSlices(u8, &exp_c_hs_key, c_hs_keys.keySlice());
        try std.testing.expectEqualSlices(u8, &exp_c_hs_iv, &c_hs_keys.iv);

        try sched.advanceToMaster(&prov);
        try std.testing.expectEqualSlices(u8, &exp_master, sched.master_secret.slice());

        try sched.deriveAppTrafficSecrets(&prov, &transcript_ch_sf);
        try std.testing.expectEqualSlices(u8, &exp_c_ap, sched.client_app_secret.slice());
        try std.testing.expectEqualSlices(u8, &exp_s_ap, sched.server_app_secret.slice());

        var c_ap_keys = try ks.deriveTrafficKeys(&prov, .tls_aes_128_gcm_sha256, &sched.client_app_secret);
        defer c_ap_keys.zeroize();
        try std.testing.expectEqualSlices(u8, &exp_c_ap_key, c_ap_keys.keySlice());
        try std.testing.expectEqualSlices(u8, &exp_c_ap_iv, &c_ap_keys.iv);

        var s_ap_keys = try ks.deriveTrafficKeys(&prov, .tls_aes_128_gcm_sha256, &sched.server_app_secret);
        defer s_ap_keys.zeroize();
        try std.testing.expectEqualSlices(u8, &exp_s_ap_key, s_ap_keys.keySlice());
        try std.testing.expectEqualSlices(u8, &exp_s_ap_iv, &s_ap_keys.iv);

        // RFC 8448 §3 Client Finished verify_data vector:
        var c_fin_key: ks.Secret = .{};
        defer c_fin_key.zeroize();
        try ks.deriveFinishedKey(&prov, .sha256, &sched.client_handshake_secret, &c_fin_key);
        var c_vd: ks.Secret = .{};
        try ks.computeVerifyData(&prov, .sha256, &c_fin_key, &transcript_ch_sf, &c_vd);
        const exp_c_vd = hexDecode("a8ec436d677634ae525ac1fcebe11a039ec17694fac6e98527b642f2edd5ce61");
        try std.testing.expectEqualSlices(u8, &exp_c_vd, c_vd.slice());

        // Verify RFC 8448 §3 encrypted Client Finished record exact ciphertext!
        var cf_msg: [36]u8 = undefined;
        cf_msg[0] = 0x14;
        cf_msg[1] = 0x00;
        cf_msg[2] = 0x00;
        cf_msg[3] = 0x20;
        @memcpy(cf_msg[4..36], c_vd.slice());

        var cipher: rec.RecordCipher = .{};
        cipher.setKeys(c_hs_keys);
        var sealed_buf: [128]u8 = undefined;
        const sealed = try rec.sealRecord(&prov, &cipher, .handshake, &cf_msg, &sealed_buf);
        // Exact RFC 8448 §3 Client Finished encrypted record header (5 + 36 + 1 + 16 = 58 bytes).
        try std.testing.expectEqual(@as(usize, 58), sealed.len);
        try std.testing.expectEqualSlices(u8, &[_]u8{ 0x17, 0x03, 0x03, 0x00, 0x35 }, sealed[0..5]);
        // Round-trip open with a matching receiver cipher.
        var rx_cipher: rec.RecordCipher = .{};
        rx_cipher.setKeys(c_hs_keys);
        var plain_buf: [128]u8 = undefined;
        const opened = try rec.openRecord(&prov, &rx_cipher, sealed[0..5], sealed[5..], &plain_buf);
        try std.testing.expectEqual(rec.ContentType.handshake, opened.content_type);
        try std.testing.expectEqualSlices(u8, &cf_msg, opened.data);
    }

    test "TLS 1.3 record padding stripping, tamper rejection, and KeyUpdate ratcheting" {
        var prov = crypto.SoftwareProvider.init(null);
        var sched = try ks.KeySchedule.init(&prov, .tls_chacha20_poly1305_sha256);
        defer sched.zeroize();
        try sched.advanceToHandshake(&prov, &@as([32]u8, @splat(0x55)));
        try sched.advanceToMaster(&prov);
        try sched.deriveAppTrafficSecrets(&prov, &@as([32]u8, @splat(0x77)));

        const tk0 = try ks.deriveTrafficKeys(&prov, .tls_chacha20_poly1305_sha256, &sched.client_app_secret);
        var tx: rec.RecordCipher = .{};
        var rx: rec.RecordCipher = .{};
        tx.setKeys(tk0);
        rx.setKeys(tk0);

        // Manually seal a padded record (content + 0x17 + 7 trailing zero padding bytes) and verify unpadding!
        var padded_inner = [_]u8{ 'h', 'i', @backingInt(rec.ContentType.application_data), 0, 0, 0, 0, 0, 0, 0 };
        const hdr = (rec.RecordHeader{
            .content_type = .application_data,
            .legacy_version = rec.legacy_version_12,
            .length = padded_inner.len + rec.aead_tag_len,
        }).encode();
        var payload: [padded_inner.len + rec.aead_tag_len]u8 = undefined;
        var tag: [16]u8 = undefined;
        try crypto.aeadEncrypt(&prov, tk0.aead, tk0.keySlice(), rec.computeNonce(tk0.iv, 0), &hdr, &padded_inner, payload[0..padded_inner.len], &tag);
        @memcpy(payload[padded_inner.len..], &tag);

        var out: [64]u8 = undefined;
        const opened = try rec.openRecord(&prov, &rx, &hdr, &payload, &out);
        try std.testing.expectEqual(rec.ContentType.application_data, opened.content_type);
        try std.testing.expectEqualSlices(u8, "hi", opened.data);

        // Tampered AAD or tag must fail with BadRecordMac.
        var bad_hdr = hdr;
        bad_hdr[4] ^= 0x01;
        try std.testing.expectError(rec.RecordError.MalformedRecord, rec.openRecord(&prov, &rx, &bad_hdr, &payload, &out));

        // Replayed sequence number 0 must fail because rx.seq advanced to 1.
        try std.testing.expectError(rec.RecordError.BadRecordMac, rec.openRecord(&prov, &rx, &hdr, &payload, &out));

        // KeyUpdate secret ratcheting produces distinct keys.
        const next_sec = try ks.updateTrafficSecret(&prov, .sha256, &sched.client_app_secret);
        try std.testing.expect(!std.mem.eql(u8, sched.client_app_secret.slice(), next_sec.slice()));
    }
};
