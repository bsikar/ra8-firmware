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
