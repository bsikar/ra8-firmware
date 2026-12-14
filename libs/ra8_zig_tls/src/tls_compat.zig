//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C-ABI compatibility exports for Mbed TLS 4.x SSL/X.509 backed by
//! `ra8_zig_tls.client` and `ra8_zig_tls.x509_verify`.

const std = @import("std");
const ztls = @import("ra8_zig_tls");
const zcrypto = ztls.crypto;
const zclient = ztls.client;
const zx509 = ztls.x509;
const zverify = ztls.x509_verify;
extern fn psa_generate_random(out: ?[*]u8, out_size: usize) callconv(.c) i32;

const k_err_want_read: c_int = -0x6900;
const k_err_want_write: c_int = -0x6880;
const k_err_internal: c_int = -0x6C00;
const k_err_close_notify: c_int = -0x7880;

const k_verify_none: c_int = 0;
const k_verify_optional: c_int = 1;
const k_verify_required: c_int = 2;

pub const MbedtlsX509Buf = extern struct {
    tag: c_int = 0,
    len: usize = 0,
    p: ?[*]u8 = null,
};

pub const MbedtlsX509Crt = extern struct {
    raw: MbedtlsX509Buf = .{},
    opaque_bytes: [2048]u8 = @splat(0),
};

pub const MbedtlsSslContext = extern struct {
    slot: ?*TlsSlot = null,
    _pad: [64 - @sizeOf(?*TlsSlot)]u8 = @splat(0),
};

pub const MbedtlsSslConfig = extern struct {
    authmode: c_int = k_verify_required,
    ca_crt: ?*const MbedtlsX509Crt = null,
    _pad: [128 - @sizeOf(c_int) - @sizeOf(?*const MbedtlsX509Crt)]u8 = @splat(0),
};

pub const SendFn = *const fn (?*anyopaque, ?[*]const u8, usize) callconv(.c) c_int;
pub const RecvFn = *const fn (?*anyopaque, ?[*]u8, usize) callconv(.c) c_int;
pub const RecvTimeoutFn = *const fn (?*anyopaque, ?[*]u8, usize, u32) callconv(.c) c_int;

const CompatProvider = struct {
    sw: zcrypto.SoftwareProvider = .{},

    pub fn backendFor(self: *const CompatProvider, op: zcrypto.OpKind) zcrypto.BackendKind {
        return self.sw.backendFor(op);
    }
    pub fn fillRandom(_: *CompatProvider, out: []u8) zcrypto.CryptoError!void {
        if (psa_generate_random(out.ptr, out.len) != 0) {
            return zcrypto.CryptoError.EntropyUnavailable;
        }
    }
    pub fn sha256(self: *CompatProvider, data: []const u8, out: *[32]u8) zcrypto.CryptoError!void {
        return self.sw.sha256(data, out);
    }
    pub fn sha384(self: *CompatProvider, data: []const u8, out: *[48]u8) zcrypto.CryptoError!void {
        return self.sw.sha384(data, out);
    }
    pub fn hmacSha256(self: *CompatProvider, key: []const u8, data: []const u8, out: *[32]u8) zcrypto.CryptoError!void {
        return self.sw.hmacSha256(key, data, out);
    }
    pub fn hmacSha384(self: *CompatProvider, key: []const u8, data: []const u8, out: *[48]u8) zcrypto.CryptoError!void {
        return self.sw.hmacSha384(key, data, out);
    }
    pub fn hkdfExtractSha256(self: *CompatProvider, salt: []const u8, ikm: []const u8, out: *[32]u8) zcrypto.CryptoError!void {
        return self.sw.hkdfExtractSha256(salt, ikm, out);
    }
    pub fn hkdfExpandSha256(self: *CompatProvider, prk: [32]u8, info: []const u8, out: []u8) zcrypto.CryptoError!void {
        return self.sw.hkdfExpandSha256(prk, info, out);
    }
    pub fn hkdfExtractSha384(self: *CompatProvider, salt: []const u8, ikm: []const u8, out: *[48]u8) zcrypto.CryptoError!void {
        return self.sw.hkdfExtractSha384(salt, ikm, out);
    }
    pub fn hkdfExpandSha384(self: *CompatProvider, prk: [48]u8, info: []const u8, out: []u8) zcrypto.CryptoError!void {
        return self.sw.hkdfExpandSha384(prk, info, out);
    }
    pub fn aes128GcmEncrypt(self: *CompatProvider, k: [16]u8, n: [12]u8, a: []const u8, p: []const u8, c: []u8, t: *[16]u8) zcrypto.CryptoError!void {
        return self.sw.aes128GcmEncrypt(k, n, a, p, c, t);
    }
    pub fn aes128GcmDecrypt(self: *CompatProvider, k: [16]u8, n: [12]u8, a: []const u8, c: []const u8, t: [16]u8, p: []u8) zcrypto.CryptoError!void {
        return self.sw.aes128GcmDecrypt(k, n, a, c, t, p);
    }
    pub fn aes256GcmEncrypt(self: *CompatProvider, k: [32]u8, n: [12]u8, a: []const u8, p: []const u8, c: []u8, t: *[16]u8) zcrypto.CryptoError!void {
        return self.sw.aes256GcmEncrypt(k, n, a, p, c, t);
    }
    pub fn aes256GcmDecrypt(self: *CompatProvider, k: [32]u8, n: [12]u8, a: []const u8, c: []const u8, t: [16]u8, p: []u8) zcrypto.CryptoError!void {
        return self.sw.aes256GcmDecrypt(k, n, a, c, t, p);
    }
    pub fn chacha20Poly1305Encrypt(self: *CompatProvider, k: [32]u8, n: [12]u8, a: []const u8, p: []const u8, c: []u8, t: *[16]u8) zcrypto.CryptoError!void {
        return self.sw.chacha20Poly1305Encrypt(k, n, a, p, c, t);
    }
    pub fn chacha20Poly1305Decrypt(self: *CompatProvider, k: [32]u8, n: [12]u8, a: []const u8, c: []const u8, t: [16]u8, p: []u8) zcrypto.CryptoError!void {
        return self.sw.chacha20Poly1305Decrypt(k, n, a, c, t, p);
    }
    pub fn x25519Keypair(self: *CompatProvider, sk: *[32]u8, pk: *[32]u8) zcrypto.CryptoError!void {
        return self.sw.x25519Keypair(sk, pk);
    }
    pub fn x25519Shared(self: *CompatProvider, sk: [32]u8, pk: [32]u8, out: *[32]u8) zcrypto.CryptoError!void {
        return self.sw.x25519Shared(sk, pk, out);
    }
    pub fn p256Keypair(self: *CompatProvider, sk: *[32]u8, pk: *[65]u8) zcrypto.CryptoError!void {
        return self.sw.p256Keypair(sk, pk);
    }
    pub fn p256Ecdh(self: *CompatProvider, sk: [32]u8, pk: []const u8, out: *[32]u8) zcrypto.CryptoError!void {
        return self.sw.p256Ecdh(sk, pk, out);
    }
    pub fn ecdsaP256Sign(self: *CompatProvider, sk: [32]u8, msg: []const u8, sig: *[64]u8) zcrypto.CryptoError!void {
        return self.sw.ecdsaP256Sign(sk, msg, sig);
    }
    pub fn ecdsaP256SignDer(self: *CompatProvider, sk: [32]u8, msg: []const u8, buf: *[72]u8) zcrypto.CryptoError![]u8 {
        return self.sw.ecdsaP256SignDer(sk, msg, buf);
    }
    pub fn ecdsaP256Verify(self: *CompatProvider, pk: []const u8, msg: []const u8, sig: [64]u8) zcrypto.CryptoError!void {
        return self.sw.ecdsaP256Verify(pk, msg, sig);
    }
    pub fn ecdsaP256VerifyPrehashed(self: *CompatProvider, pk: []const u8, digest: [32]u8, sig: [64]u8) zcrypto.CryptoError!void {
        return self.sw.ecdsaP256VerifyPrehashed(pk, digest, sig);
    }
    pub fn ecdsaP256VerifyDer(self: *CompatProvider, pk: []const u8, msg: []const u8, der: []const u8) zcrypto.CryptoError!void {
        return self.sw.ecdsaP256VerifyDer(pk, msg, der);
    }
    pub fn ed25519Keypair(self: *CompatProvider, seed: *[32]u8, pk: *[32]u8) zcrypto.CryptoError!void {
        return self.sw.ed25519Keypair(seed, pk);
    }
    pub fn ed25519Sign(self: *CompatProvider, seed: [32]u8, msg: []const u8, sig: *[64]u8) zcrypto.CryptoError!void {
        return self.sw.ed25519Sign(seed, msg, sig);
    }
    pub fn ed25519Verify(self: *CompatProvider, pk: [32]u8, msg: []const u8, sig: [64]u8) zcrypto.CryptoError!void {
        return self.sw.ed25519Verify(pk, msg, sig);
    }
};

const CompatClient = zclient.TlsClient(CompatProvider, .{});

const TlsSlot = struct {
    in_use: bool = false,
    provider: CompatProvider = .{},
    trust_store: zverify.TrustStore = .{},
    has_trust_store: bool = false,
    verify_mode: zclient.VerifyMode = .required,
    hostname_buf: [256]u8 = @splat(0),
    hostname_len: usize = 0,
    bio_ctx: ?*anyopaque = null,
    send_cb: ?SendFn = null,
    recv_cb: ?RecvFn = null,
    peer_crt: MbedtlsX509Crt = .{},
    client: CompatClient = undefined,

    fn asTransport(self: *TlsSlot) zclient.Transport {
        return .{
            .ctx = self,
            .read_fn = bioReadThunk,
            .write_fn = bioWriteThunk,
        };
    }

    fn bioReadThunk(raw_ctx: *anyopaque, out: []u8) zclient.TransportError!usize {
        const self: *TlsSlot = @ptrCast(@alignCast(raw_ctx));
        const cb = self.recv_cb orelse return zclient.TransportError.IoError;
        const rc = cb(self.bio_ctx, out.ptr, out.len);
        if (rc > 0) return @intCast(rc);
        if (rc == 0) return zclient.TransportError.Closed;
        if (rc == k_err_want_read or rc == k_err_want_write) return zclient.TransportError.WouldBlock;
        return zclient.TransportError.IoError;
    }

    fn bioWriteThunk(raw_ctx: *anyopaque, data: []const u8) zclient.TransportError!usize {
        const self: *TlsSlot = @ptrCast(@alignCast(raw_ctx));
        const cb = self.send_cb orelse return zclient.TransportError.IoError;
        const rc = cb(self.bio_ctx, data.ptr, data.len);
        if (rc > 0) return @intCast(rc);
        if (rc == k_err_want_read or rc == k_err_want_write) return zclient.TransportError.WouldBlock;
        return zclient.TransportError.IoError;
    }
};

const k_max_tls_slots: usize = 4;
var s_tls_slots: [k_max_tls_slots]TlsSlot = @splat(.{});

fn getSlot(ssl_opt: ?*const MbedtlsSslContext) ?*TlsSlot {
    const ssl = ssl_opt orelse return null;
    const slot = ssl.slot orelse return null;
    return if (slot.in_use) slot else null;
}

export fn mbedtls_platform_set_calloc_free(_: ?*anyopaque, _: ?*anyopaque) callconv(.c) c_int {
    return 0;
}

export fn mbedtls_x509_crt_init(crt_opt: ?*MbedtlsX509Crt) callconv(.c) void {
    const crt = crt_opt orelse return;
    crt.* = .{};
}

export fn mbedtls_x509_crt_free(crt_opt: ?*MbedtlsX509Crt) callconv(.c) void {
    const crt = crt_opt orelse return;
    crt.* = .{};
}

export fn mbedtls_x509_crt_parse(crt_opt: ?*MbedtlsX509Crt, buf_opt: ?[*]const u8, buflen: usize) callconv(.c) c_int {
    const crt = crt_opt orelse return -1;
    const buf = buf_opt orelse return -1;
    if (buflen == 0) return -1;
    const raw_in = buf[0..buflen];
    const trimmed = if (raw_in[raw_in.len - 1] == 0) raw_in[0 .. raw_in.len - 1] else raw_in;
    if (std.mem.indexOf(u8, trimmed, "-----BEGIN CERTIFICATE-----") != null) {
        const der = zx509.decodePemCert(trimmed, &crt.opaque_bytes) catch return -1;
        crt.raw.p = &crt.opaque_bytes;
        crt.raw.len = der.len;
        _ = zx509.parseDer(der) catch return -1;
        return 0;
    }
    if (trimmed.len > crt.opaque_bytes.len) return -1;
    @memcpy(crt.opaque_bytes[0..trimmed.len], trimmed);
    crt.raw.p = &crt.opaque_bytes;
    crt.raw.len = trimmed.len;
    _ = zx509.parseDer(crt.opaque_bytes[0..crt.raw.len]) catch return -1;
    return 0;
}

export fn mbedtls_ssl_init(ssl_opt: ?*MbedtlsSslContext) callconv(.c) void {
    const ssl = ssl_opt orelse return;
    ssl.* = .{};
    for (&s_tls_slots) |*slot| {
        if (!slot.in_use) {
            slot.in_use = true;
            slot.has_trust_store = false;
            slot.trust_store = .{};
            slot.hostname_len = 0;
            slot.send_cb = null;
            slot.recv_cb = null;
            slot.bio_ctx = null;
            slot.peer_crt = .{};
            slot.client = CompatClient.init(&slot.provider, .{});
            ssl.slot = slot;
            return;
        }
    }
}

export fn mbedtls_ssl_free(ssl_opt: ?*MbedtlsSslContext) callconv(.c) void {
    const ssl = ssl_opt orelse return;
    if (ssl.slot) |slot| {
        if (slot.in_use) {
            slot.client.deinit();
            slot.in_use = false;
        }
    }
    ssl.slot = null;
}

export fn mbedtls_ssl_config_init(conf_opt: ?*MbedtlsSslConfig) callconv(.c) void {
    const conf = conf_opt orelse return;
    conf.* = .{};
}

export fn mbedtls_ssl_config_free(conf_opt: ?*MbedtlsSslConfig) callconv(.c) void {
    const conf = conf_opt orelse return;
    conf.* = .{};
}

export fn mbedtls_ssl_config_defaults(conf_opt: ?*MbedtlsSslConfig, _: c_int, _: c_int, _: c_int) callconv(.c) c_int {
    const conf = conf_opt orelse return -1;
    conf.authmode = k_verify_required;
    return 0;
}

export fn mbedtls_ssl_conf_authmode(conf_opt: ?*MbedtlsSslConfig, authmode: c_int) callconv(.c) void {
    const conf = conf_opt orelse return;
    conf.authmode = authmode;
}

export fn mbedtls_ssl_conf_ca_chain(conf_opt: ?*MbedtlsSslConfig, ca: ?*const MbedtlsX509Crt, _: ?*anyopaque) callconv(.c) void {
    const conf = conf_opt orelse return;
    conf.ca_crt = ca;
}

export fn mbedtls_ssl_setup(ssl_opt: ?*MbedtlsSslContext, conf_opt: ?*const MbedtlsSslConfig) callconv(.c) c_int {
    const slot = getSlot(ssl_opt) orelse return -1;
    const conf = conf_opt orelse return -1;
    slot.verify_mode = switch (conf.authmode) {
        k_verify_none => .none,
        k_verify_optional => .optional,
        else => .required,
    };
    slot.trust_store = .{};
    slot.has_trust_store = false;
    if (conf.ca_crt) |crt| {
        if (crt.raw.p != null and crt.raw.len > 0) {
            slot.trust_store.addDer(crt.opaque_bytes[0..crt.raw.len]) catch return -1;
            slot.has_trust_store = true;
        }
    }
    const sname: ?[]const u8 = if (slot.hostname_len > 0) slot.hostname_buf[0..slot.hostname_len] else null;
    slot.client = CompatClient.init(&slot.provider, .{
        .server_name = sname,
        .verify_mode = slot.verify_mode,
        .trust_store = if (slot.has_trust_store) &slot.trust_store else null,
    });
    return 0;
}

export fn mbedtls_ssl_set_hostname(ssl_opt: ?*MbedtlsSslContext, host_opt: ?[*:0]const u8) callconv(.c) c_int {
    const slot = getSlot(ssl_opt) orelse return -1;
    const host = host_opt orelse {
        slot.hostname_len = 0;
        slot.client.cfg.server_name = null;
        return 0;
    };
    const slice = std.mem.sliceTo(host, 0);
    if (slice.len > slot.hostname_buf.len) return -1;
    @memcpy(slot.hostname_buf[0..slice.len], slice);
    slot.hostname_len = slice.len;
    slot.client.cfg.server_name = slot.hostname_buf[0..slice.len];
    return 0;
}

export fn mbedtls_ssl_set_bio(
    ssl_opt: ?*MbedtlsSslContext,
    p_bio: ?*anyopaque,
    f_send: ?SendFn,
    f_recv: ?RecvFn,
    _: ?RecvTimeoutFn,
) callconv(.c) void {
    const slot = getSlot(ssl_opt) orelse return;
    slot.bio_ctx = p_bio;
    slot.send_cb = f_send;
    slot.recv_cb = f_recv;
}

export fn mbedtls_ssl_handshake(ssl_opt: ?*MbedtlsSslContext) callconv(.c) c_int {
    const slot = getSlot(ssl_opt) orelse return k_err_internal;
    const tr = slot.asTransport();
    if (slot.client.state == .init) {
        slot.client.startHandshake(tr) catch |err| switch (err) {
            error.WouldBlock => return k_err_want_write,
            else => return k_err_internal,
        };
    }
    slot.client.completeHandshake(tr) catch |err| switch (err) {
        error.WouldBlock => return k_err_want_read,
        else => return k_err_internal,
    };
    return 0;
}

export fn mbedtls_ssl_write(ssl_opt: ?*MbedtlsSslContext, buf_opt: ?[*]const u8, len: usize) callconv(.c) c_int {
    const slot = getSlot(ssl_opt) orelse return k_err_internal;
    const buf = buf_opt orelse return k_err_internal;
    const n = slot.client.send(slot.asTransport(), buf[0..len]) catch |err| switch (err) {
        error.WouldBlock => return k_err_want_write,
        else => return k_err_internal,
    };
    return @intCast(n);
}

export fn mbedtls_ssl_read(ssl_opt: ?*MbedtlsSslContext, buf_opt: ?[*]u8, len: usize) callconv(.c) c_int {
    const slot = getSlot(ssl_opt) orelse return k_err_internal;
    const buf = buf_opt orelse return k_err_internal;
    const n = slot.client.recv(slot.asTransport(), buf[0..len]) catch |err| switch (err) {
        error.WouldBlock => return k_err_want_read,
        else => return k_err_internal,
    };
    if (n == 0 and slot.client.state == .closed) return k_err_close_notify;
    return @intCast(n);
}

export fn mbedtls_ssl_get_peer_cert(ssl_opt: ?*const MbedtlsSslContext) callconv(.c) ?*const MbedtlsX509Crt {
    const slot = getSlot(ssl_opt) orelse return null;
    if (slot.client.leaf_der_len == 0) return null;
    const len = slot.client.leaf_der_len;
    @memcpy(slot.peer_crt.opaque_bytes[0..len], slot.client.leaf_der_buf[0..len]);
    slot.peer_crt.raw.p = &slot.peer_crt.opaque_bytes;
    slot.peer_crt.raw.len = len;
    return &slot.peer_crt;
}

export fn mbedtls_ssl_get_ciphersuite(ssl_opt: ?*const MbedtlsSslContext) callconv(.c) ?[*:0]const u8 {
    const slot = getSlot(ssl_opt) orelse return null;
    const suite = slot.client.cipherSuite() orelse return null;
    return switch (suite) {
        .tls_aes_128_gcm_sha256 => "TLS-AES-128-GCM-SHA256",
        .tls_aes_256_gcm_sha384 => "TLS-AES-256-GCM-SHA384",
        .tls_chacha20_poly1305_sha256 => "TLS-CHACHA20-POLY1305-SHA256",
    };
}

export fn mbedtls_ssl_get_ciphersuite_id_from_ssl(ssl_opt: ?*const MbedtlsSslContext) callconv(.c) c_int {
    const slot = getSlot(ssl_opt) orelse return 0;
    const suite = slot.client.cipherSuite() orelse return 0;
    return @intCast(@backingInt(suite));
}

export fn mbedtls_ssl_get_verify_result(ssl_opt: ?*const MbedtlsSslContext) callconv(.c) u32 {
    const slot = getSlot(ssl_opt) orelse return 1;
    if (slot.verify_mode == .none) return 0;
    return if (slot.client.cert_verified) 0 else 0x08;
}
