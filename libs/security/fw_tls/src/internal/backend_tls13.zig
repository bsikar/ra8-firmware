//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig on-target (`!off_target`) TLS backend for `fw_tls` backed
//! directly by the consolidated RFC 8446 TLS 1.3 stack and X.509 v3 verifier.

const builtin = @import("builtin");
const std = @import("std");
const zclient = @import("core/client.zig");
const zcrypto = @import("core/crypto.zig");
const crypto_api = @import("core/crypto_api.zig");
const zx509 = @import("core/x509.zig");
const zverify = @import("core/x509_verify.zig");
const cfg = @import("cfg.zig");
const vocab = @import("vocab.zig");

const Err = vocab.Err;
const Session = cfg.Session;

/// Pure-Zig TLS 1.3 crypto provider backed by `std.crypto` primitives and
/// hardware TRNG on freestanding targets (`std.crypto.random` on host targets).
pub const TlsProvider = struct {
    sw: zcrypto.SoftwareProvider = .{},

    pub fn backendFor(self: *const TlsProvider, op: zcrypto.OpKind) zcrypto.BackendKind {
        return self.sw.backendFor(op);
    }

    pub fn fillRandom(_: *TlsProvider, out: []u8) zcrypto.CryptoError!void {
        if (crypto_api.fillRandomBytes(out) != crypto_api.psa_success) {
            zcrypto.secureZero(out);
            return zcrypto.CryptoError.EntropyUnavailable;
        }
    }

    pub fn sha256(self: *TlsProvider, data: []const u8, out: *[32]u8) zcrypto.CryptoError!void {
        return self.sw.sha256(data, out);
    }
    pub fn sha384(self: *TlsProvider, data: []const u8, out: *[48]u8) zcrypto.CryptoError!void {
        return self.sw.sha384(data, out);
    }
    pub fn hmacSha256(self: *TlsProvider, key: []const u8, data: []const u8, out: *[32]u8) zcrypto.CryptoError!void {
        return self.sw.hmacSha256(key, data, out);
    }
    pub fn hmacSha384(self: *TlsProvider, key: []const u8, data: []const u8, out: *[48]u8) zcrypto.CryptoError!void {
        return self.sw.hmacSha384(key, data, out);
    }
    pub fn hkdfExtractSha256(self: *TlsProvider, salt: []const u8, ikm: []const u8, out: *[32]u8) zcrypto.CryptoError!void {
        return self.sw.hkdfExtractSha256(salt, ikm, out);
    }
    pub fn hkdfExpandSha256(self: *TlsProvider, prk: [32]u8, info: []const u8, out: []u8) zcrypto.CryptoError!void {
        return self.sw.hkdfExpandSha256(prk, info, out);
    }
    pub fn hkdfExtractSha384(self: *TlsProvider, salt: []const u8, ikm: []const u8, out: *[48]u8) zcrypto.CryptoError!void {
        return self.sw.hkdfExtractSha384(salt, ikm, out);
    }
    pub fn hkdfExpandSha384(self: *TlsProvider, prk: [48]u8, info: []const u8, out: []u8) zcrypto.CryptoError!void {
        return self.sw.hkdfExpandSha384(prk, info, out);
    }
    pub fn aes128GcmEncrypt(self: *TlsProvider, key: [16]u8, nonce: [12]u8, aad: []const u8, pt: []const u8, ct: []u8, tag: *[16]u8) zcrypto.CryptoError!void {
        return self.sw.aes128GcmEncrypt(key, nonce, aad, pt, ct, tag);
    }
    pub fn aes128GcmDecrypt(self: *TlsProvider, key: [16]u8, nonce: [12]u8, aad: []const u8, ct: []const u8, tag: [16]u8, pt: []u8) zcrypto.CryptoError!void {
        return self.sw.aes128GcmDecrypt(key, nonce, aad, ct, tag, pt);
    }
    pub fn aes256GcmEncrypt(self: *TlsProvider, key: [32]u8, nonce: [12]u8, aad: []const u8, pt: []const u8, ct: []u8, tag: *[16]u8) zcrypto.CryptoError!void {
        return self.sw.aes256GcmEncrypt(key, nonce, aad, pt, ct, tag);
    }
    pub fn aes256GcmDecrypt(self: *TlsProvider, key: [32]u8, nonce: [12]u8, aad: []const u8, ct: []const u8, tag: [16]u8, pt: []u8) zcrypto.CryptoError!void {
        return self.sw.aes256GcmDecrypt(key, nonce, aad, ct, tag, pt);
    }
    pub fn chacha20Poly1305Encrypt(self: *TlsProvider, key: [32]u8, nonce: [12]u8, aad: []const u8, pt: []const u8, ct: []u8, tag: *[16]u8) zcrypto.CryptoError!void {
        return self.sw.chacha20Poly1305Encrypt(key, nonce, aad, pt, ct, tag);
    }
    pub fn chacha20Poly1305Decrypt(self: *TlsProvider, key: [32]u8, nonce: [12]u8, aad: []const u8, ct: []const u8, tag: [16]u8, pt: []u8) zcrypto.CryptoError!void {
        return self.sw.chacha20Poly1305Decrypt(key, nonce, aad, ct, tag, pt);
    }
    pub fn aes128Ctr(self: *TlsProvider, key: [16]u8, iv: [16]u8, input: []const u8, out: []u8) zcrypto.CryptoError!void {
        return self.sw.aes128Ctr(key, iv, input, out);
    }
    pub fn x25519Keypair(self: *TlsProvider, out_sk: *[32]u8, out_pk: *[32]u8) zcrypto.CryptoError!void {
        var seed: [32]u8 = undefined;
        defer zcrypto.secureZero(&seed);
        try self.fillRandom(&seed);
        const kp = std.crypto.dh.X25519.KeyPair.generateDeterministic(seed);
        out_sk.* = kp.secret_key;
        out_pk.* = kp.public_key;
    }
    pub fn x25519Shared(self: *TlsProvider, sk: [32]u8, peer_pk: [32]u8, out: *[32]u8) zcrypto.CryptoError!void {
        return self.sw.x25519Shared(sk, peer_pk, out);
    }
    pub fn p256Keypair(self: *TlsProvider, out_sk: *[32]u8, out_pk_sec1: *[65]u8) zcrypto.CryptoError!void {
        var seed: [32]u8 = undefined;
        defer zcrypto.secureZero(&seed);
        try self.fillRandom(&seed);
        const kp = std.crypto.sign.ecdsa.EcdsaP256Sha256.KeyPair.generateDeterministic(seed) catch
            return zcrypto.CryptoError.InvalidKey;
        out_sk.* = kp.secret_key.toBytes();
        out_pk_sec1.* = kp.public_key.toUncompressedSec1();
    }
    pub fn p256Ecdh(self: *TlsProvider, sk: [32]u8, peer_pk_sec1: []const u8, out_x: *[32]u8) zcrypto.CryptoError!void {
        return self.sw.p256Ecdh(sk, peer_pk_sec1, out_x);
    }
    pub fn ecdsaP256Sign(self: *TlsProvider, sk: [32]u8, msg: []const u8, out_raw_sig: *[64]u8) zcrypto.CryptoError!void {
        return self.sw.ecdsaP256Sign(sk, msg, out_raw_sig);
    }
    pub fn ecdsaP256SignDer(self: *TlsProvider, sk: [32]u8, msg: []const u8, out_buf: *[72]u8) zcrypto.CryptoError![]u8 {
        return self.sw.ecdsaP256SignDer(sk, msg, out_buf);
    }
    pub fn ecdsaP256Verify(self: *TlsProvider, pk: []const u8, msg: []const u8, raw_sig: [64]u8) zcrypto.CryptoError!void {
        return self.sw.ecdsaP256Verify(pk, msg, raw_sig);
    }
    pub fn ecdsaP256VerifyPrehashed(self: *TlsProvider, pk: []const u8, digest: [32]u8, sig: [64]u8) zcrypto.CryptoError!void {
        return self.sw.ecdsaP256VerifyPrehashed(pk, digest, sig);
    }
    pub fn ecdsaP256VerifyDer(self: *TlsProvider, pk: []const u8, msg: []const u8, der: []const u8) zcrypto.CryptoError!void {
        return self.sw.ecdsaP256VerifyDer(pk, msg, der);
    }
    pub fn ed25519Keypair(self: *TlsProvider, out_seed: *[32]u8, out_pk: *[32]u8) zcrypto.CryptoError!void {
        try self.fillRandom(out_seed);
        const kp = std.crypto.sign.Ed25519.KeyPair.generateDeterministic(out_seed.*) catch
            return zcrypto.CryptoError.InvalidKey;
        out_pk.* = kp.public_key.toBytes();
    }
    pub fn ed25519Sign(self: *TlsProvider, seed: [32]u8, msg: []const u8, out_sig: *[64]u8) zcrypto.CryptoError!void {
        return self.sw.ed25519Sign(seed, msg, out_sig);
    }
    pub fn ed25519Verify(self: *TlsProvider, pk: [32]u8, msg: []const u8, sig: [64]u8) zcrypto.CryptoError!void {
        return self.sw.ed25519Verify(pk, msg, sig);
    }
};

const TlsClient = zclient.TlsClient(TlsProvider, .{});

pub const ClockFn = *const fn () i64;
var s_clock_fn: ?ClockFn = null;

/// Install a Unix epoch clock callback used for X.509 validity checks and ticket expiry.
pub fn setClockFn(cb: ?ClockFn) void {
    @atomicStore(?ClockFn, &s_clock_fn, cb, .release);
}

/// Wire a `ra8_rsip_trng_read`-compatible hardware TRNG callback into TLS 1.3 sessions.
pub fn setTrngReadHook(hook: ?crypto_api.TrngReadFn) void {
    crypto_api.setTrngReadHook(hook);
}

/// Wire a PSA external random callback into TLS 1.3 sessions.
pub fn setExternalRandom(hook: ?crypto_api.ExternalRandomFn) void {
    crypto_api.setExternalRandom(hook);
}

fn currentNowUnix() i64 {
    const cb = @atomicLoad(?ClockFn, &s_clock_fn, .acquire) orelse return 0;
    return cb();
}

/// Bridges `cfg.Transport` callbacks into pure-Zig `zclient.Transport`.
const CTransportBridge = struct {
    transport: cfg.Transport = .{},

    pub fn asTransport(self: *CTransportBridge) zclient.Transport {
        return .{
            .ctx = self,
            .read_fn = readThunk,
            .write_fn = writeThunk,
        };
    }

    fn readThunk(raw_ctx: *anyopaque, out: []u8) zclient.TransportError!usize {
        const self: *CTransportBridge = @ptrCast(@alignCast(raw_ctx));
        const recv_cb = self.transport.recv orelse return zclient.TransportError.IoError;
        var got: usize = 0;
        const rc = recv_cb(self.transport.ctx, out.ptr, out.len, &got);
        if (rc == 0) {
            if (got > out.len) return zclient.TransportError.IoError;
            return if (got == 0) zclient.TransportError.Closed else got;
        }
        if (rc == 0x10B or rc == 0x203) return zclient.TransportError.WouldBlock;
        return zclient.TransportError.IoError;
    }

    fn writeThunk(raw_ctx: *anyopaque, data: []const u8) zclient.TransportError!usize {
        const self: *CTransportBridge = @ptrCast(@alignCast(raw_ctx));
        const send_cb = self.transport.send orelse return zclient.TransportError.IoError;
        var sent: usize = 0;
        const rc = send_cb(self.transport.ctx, data.ptr, data.len, &sent);
        if (rc == 0) {
            if (sent > data.len) return zclient.TransportError.IoError;
            return sent;
        }
        if (rc == 0x10B or rc == 0x203) return zclient.TransportError.WouldBlock;
        return zclient.TransportError.IoError;
    }
};

/// Per-session TLS 1.3 state living inside the facade's static pool.
pub const SlotState = struct {
    provider: TlsProvider = .{},
    trust_store: zverify.TrustStore = .{},
    has_trust_store: bool = false,
    ca_der_buf: [2048]u8 = @splat(0),
    server_name_buf: [256]u8 = @splat(0),
    server_name_len: usize = 0,
    c_transport: CTransportBridge = .{},
    verify_mode: zclient.VerifyMode = .required,
    client: TlsClient = undefined,
    active: bool = false,
    /// Optional wall-clock override used by deterministic tests (0 = query clock callback).
    now_unix: i64 = 0,

    pub fn resetInPlace(self: *SlotState) void {
        self.provider = .{};
        self.trust_store.resetInPlace();
        self.has_trust_store = false;
        @memset(&self.ca_der_buf, 0);
        @memset(&self.server_name_buf, 0);
        self.server_name_len = 0;
        self.c_transport = .{};
        self.verify_mode = .required;
        self.client = undefined;
        self.active = false;
        self.now_unix = 0;
    }
};

pub fn globalInit() u16 {
    return Err.ok;
}

fn mapVerifyMode(mode: vocab.VerifyMode) zclient.VerifyMode {
    return switch (mode) {
        .none => .none,
        .optional => .optional,
        else => .required,
    };
}

fn loadCaTrustStore(state: *SlotState, session: *const cfg.Session) void {
    state.trust_store.resetInPlace();
    state.has_trust_store = false;
    const raw_pem = session.caPem() orelse return;
    if (raw_pem.len == 0) return;
    const trimmed = if (raw_pem[raw_pem.len - 1] == 0) raw_pem[0 .. raw_pem.len - 1] else raw_pem;
    if (trimmed.len == 0) return;

    const der = if (std.mem.indexOf(u8, trimmed, "-----BEGIN CERTIFICATE-----") != null)
        zx509.decodePemCert(trimmed, &state.ca_der_buf) catch return
    else blk: {
        if (trimmed.len > state.ca_der_buf.len) return;
        @memcpy(state.ca_der_buf[0..trimmed.len], trimmed);
        break :blk state.ca_der_buf[0..trimmed.len];
    };
    state.trust_store.addDer(der) catch return;
    state.has_trust_store = true;
}

pub fn sessionSetup(state: *SlotState, session: *const cfg.Session) u16 {
    state.server_name_len = 0;
    const sname: ?[]const u8 = if (session.server_name) |sn| blk: {
        const span = std.mem.span(sn);
        if (span.len > state.server_name_buf.len) return Err.invalid_arg;
        @memcpy(state.server_name_buf[0..span.len], span);
        state.server_name_len = span.len;
        break :blk state.server_name_buf[0..span.len];
    } else null;
    state.provider = .{};
    state.verify_mode = mapVerifyMode(session.verify_mode);
    loadCaTrustStore(state, session);
    state.c_transport = .{ .transport = session.transport };
    const effective_now = if (state.now_unix > 0) state.now_unix else currentNowUnix();
    state.now_unix = effective_now;
    state.client.initInPlace(&state.provider, .{
        .server_name = sname,
        .verify_mode = state.verify_mode,
        .trust_store = if (state.has_trust_store) &state.trust_store else null,
        .now_unix = effective_now,
    });
    state.active = true;
    return Err.ok;
}

pub fn sessionFree(state: *SlotState) void {
    if (state.active) {
        state.client.deinit();
        state.active = false;
    }
    zcrypto.secureZero(&state.ca_der_buf);
    zcrypto.secureZero(&state.server_name_buf);
    state.server_name_len = 0;
    state.now_unix = 0;
    state.has_trust_store = false;
    state.trust_store.resetInPlace();
}

fn bindSessionPointers(state: *SlotState, session: *const cfg.Session) zclient.Transport {
    state.client.provider = &state.provider;
    state.client.cfg.trust_store = if (state.has_trust_store) &state.trust_store else null;
    state.client.cfg.server_name = if (state.server_name_len > 0) state.server_name_buf[0..state.server_name_len] else null;
    if (state.client.cfg.now_unix <= 0) {
        const now = currentNowUnix();
        state.now_unix = now;
        state.client.cfg.now_unix = now;
    }
    state.c_transport.transport = session.transport;
    return state.c_transport.asTransport();
}

pub fn handshake(state: *SlotState, session: *const cfg.Session) u16 {
    if (!state.active) return Err.invalid_arg;
    if (state.client.state == .connected) return Err.ok;
    const tr = bindSessionPointers(state, session);
    if (state.client.state == .init) {
        state.client.startHandshake(tr) catch |err| switch (err) {
            error.WouldBlock => return Err.would_block,
            else => return Err.comm_error,
        };
    }
    state.client.completeHandshake(tr) catch |err| switch (err) {
        error.WouldBlock => return Err.would_block,
        else => return Err.comm_error,
    };
    return Err.ok;
}

pub fn send(state: *SlotState, session: *const cfg.Session, buf: []const u8, out_sent: *usize) u16 {
    out_sent.* = 0;
    if (!state.active) return Err.invalid_arg;
    const tr = bindSessionPointers(state, session);
    const n = state.client.send(tr, buf) catch |err| switch (err) {
        error.WouldBlock => return Err.would_block,
        else => return Err.comm_error,
    };
    out_sent.* = n;
    return Err.ok;
}

pub fn recv(state: *SlotState, session: *const cfg.Session, buf: []u8, out_received: *usize) u16 {
    out_received.* = 0;
    if (!state.active) return Err.invalid_arg;
    const tr = bindSessionPointers(state, session);
    const n = state.client.recv(tr, buf) catch |err| switch (err) {
        error.WouldBlock => return Err.would_block,
        else => return Err.comm_error,
    };
    out_received.* = n;
    return Err.ok;
}

pub fn cipherSuite(state: *const SlotState, out_id: *u16, out_name: *[]const u8) void {
    if (!state.active) return;
    const cs = state.client.cipherSuite() orelse return;
    out_id.* = @backingInt(cs);
    out_name.* = cs.name();
}

pub fn verifyResult(state: *const SlotState) u32 {
    if (!state.active) return 1;
    if (state.verify_mode == .none) return 0;
    return if (state.client.cert_verified) 0 else 1;
}

test "backend_tls13 end-to-end TLS 1.3 handshake, send/recv, cipherSuite, and verifyResult" {
    const asn1 = @import("core/asn1.zig");
    const srv = @import("core/server.zig");
    const Pipe = srv.LoopbackPipe(24576);

    const Harness = struct {
        pipe: Pipe = .{},
        server: srv.TlsServer(zcrypto.SoftwareProvider, .{ .record_buf_size = 4357, .hs_buf_size = 4096 }),
        client_hello_done: bool = false,
        server_finished_done: bool = false,

        fn pump(self: *@This()) void {
            if (!self.client_hello_done and self.pipe.c2s.w > self.pipe.c2s.r) {
                self.server.acceptClientHello(self.pipe.serverTransport()) catch return;
                self.client_hello_done = true;
                return;
            }
            if (self.client_hello_done and !self.server_finished_done and self.pipe.c2s.w > self.pipe.c2s.r) {
                self.server.finishHandshake(self.pipe.serverTransport()) catch return;
                self.server_finished_done = true;
            }
        }

        fn sendCb(ctx: ?*anyopaque, buf: ?[*]const u8, len: usize, out_sent: ?*usize) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            const n = self.pipe.clientTransport().write(buf.?[0..len]) catch return Err.comm_error;
            out_sent.?.* = n;
            self.pump();
            return Err.ok;
        }

        fn recvCb(ctx: ?*anyopaque, buf: ?[*]u8, len: usize, out_recv: ?*usize) u16 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            self.pump();
            const n = self.pipe.clientTransport().read(buf.?[0..len]) catch |err| {
                return if (err == error.WouldBlock) Err.would_block else Err.comm_error;
            };
            out_recv.?.* = n;
            return Err.ok;
        }
    };

    var s_rng = zcrypto.DeterministicRng.init(@splat(0x55));
    var s_prov = zcrypto.SoftwareProvider.init(&s_rng);

    var root_sk: [32]u8 = undefined;
    var root_pk: [32]u8 = undefined;
    try s_prov.ed25519Keypair(&root_sk, &root_pk);
    var leaf_sk: [32]u8 = undefined;
    var leaf_pk: [32]u8 = undefined;
    try s_prov.ed25519Keypair(&leaf_sk, &leaf_pk);

    // Build minimal self-signed leaf/root DER cert for .optional / .none verify test.
    var alg_in: [24]u8 = undefined;
    var wai = asn1.DerWriter.init(&alg_in);
    try wai.writeOid(&asn1.Oid.ed25519);
    var alg_buf: [32]u8 = undefined;
    var wa = asn1.DerWriter.init(&alg_buf);
    try wa.writeTlv(asn1.Tag.sequence, wai.written());
    const alg_der = wa.written();

    var nm_in1: [64]u8 = undefined;
    var wn1 = asn1.DerWriter.init(&nm_in1);
    try wn1.writeOid(&asn1.Oid.common_name);
    try wn1.writeTlv(asn1.Tag.utf8_string, "tls13.local");
    var nm_in2: [80]u8 = undefined;
    var wn2 = asn1.DerWriter.init(&nm_in2);
    try wn2.writeTlv(asn1.Tag.sequence, wn1.written());
    var nm_in3: [96]u8 = undefined;
    var wn3 = asn1.DerWriter.init(&nm_in3);
    try wn3.writeTlv(asn1.Tag.set, wn2.written());
    var nm_buf: [112]u8 = undefined;
    var wn = asn1.DerWriter.init(&nm_buf);
    try wn.writeTlv(asn1.Tag.sequence, wn3.written());
    const name_der = wn.written();

    var tbs_in: [512]u8 = undefined;
    var wt = asn1.DerWriter.init(&tbs_in);
    var vb: [8]u8 = undefined;
    var wv = asn1.DerWriter.init(&vb);
    try wv.writeSmallInt(2);
    try wt.writeTlv(asn1.Tag.ctx_constructed_0, wv.written());
    try wt.writeSmallInt(1);
    try wt.writeRaw(alg_der);
    try wt.writeRaw(name_der);
    var val_b: [48]u8 = undefined;
    var wval = asn1.DerWriter.init(&val_b);
    try wval.writeTlv(asn1.Tag.utc_time, "260101000000Z");
    try wval.writeTlv(asn1.Tag.utc_time, "301231235959Z");
    try wt.writeTlv(asn1.Tag.sequence, wval.written());
    try wt.writeRaw(name_der);

    var spki_in: [80]u8 = undefined;
    var ws = asn1.DerWriter.init(&spki_in);
    try ws.writeRaw(alg_der);
    try ws.writeBitString(&leaf_pk);
    try wt.writeTlv(asn1.Tag.sequence, ws.written());

    var tbs_buf: [600]u8 = undefined;
    var wt_out = asn1.DerWriter.init(&tbs_buf);
    try wt_out.writeTlv(asn1.Tag.sequence, wt.written());
    const tbs_der = wt_out.written();

    var sig: [64]u8 = undefined;
    try s_prov.ed25519Sign(leaf_sk, tbs_der, &sig);

    var cert_in: [768]u8 = undefined;
    var wc = asn1.DerWriter.init(&cert_in);
    try wc.writeRaw(tbs_der);
    try wc.writeRaw(alg_der);
    try wc.writeBitString(&sig);
    var cert_buf: [800]u8 = undefined;
    var w_cert = asn1.DerWriter.init(&cert_buf);
    try w_cert.writeTlv(asn1.Tag.sequence, wc.written());
    const leaf_der = w_cert.written();

    const chain = [_][]const u8{leaf_der};
    var h = Harness{
        .server = srv.TlsServer(zcrypto.SoftwareProvider, .{ .record_buf_size = 4357, .hs_buf_size = 4096 }).init(&s_prov, .{
            .cert_chain_ders = &chain,
            .signer = .{ .ed25519 = leaf_sk },
        }),
    };
    defer h.server.deinit();

    try std.testing.expectEqual(Err.ok, globalInit());

    const sess = cfg.Session{
        .transport = .{
            .send = Harness.sendCb,
            .recv = Harness.recvCb,
            .ctx = &h,
        },
        .server_name = "tls13.local",
        .verify_mode = .required,
        .ca_pem = leaf_der.ptr,
        .ca_pem_len = leaf_der.len,
    };

    var slot: SlotState = .{
        .now_unix = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0),
    };
    try std.testing.expectEqual(Err.ok, sessionSetup(&slot, &sess));
    defer sessionFree(&slot);
    try std.testing.expect(slot.has_trust_store);

    try std.testing.expectEqual(Err.ok, handshake(&slot, &sess));
    try std.testing.expectEqual(@as(u32, 0), verifyResult(&slot));

    var cs_id: u16 = 0;
    var cs_name: []const u8 = &.{};
    cipherSuite(&slot, &cs_id, &cs_name);
    try std.testing.expectEqual(@as(u16, 0x1301), cs_id);
    try std.testing.expectEqualStrings("TLS_AES_128_GCM_SHA256", cs_name);

    var sent: usize = 0;
    try std.testing.expectEqual(Err.ok, send(&slot, &sess, "hello-tls13", &sent));
    try std.testing.expectEqual(@as(usize, 11), sent);

    var srv_rx: [32]u8 = undefined;
    const srv_n = try h.server.recv(h.pipe.serverTransport(), &srv_rx);
    try std.testing.expectEqualStrings("hello-tls13", srv_rx[0..srv_n]);

    _ = try h.server.send(h.pipe.serverTransport(), "ack-tls13");
    var cli_rx: [32]u8 = undefined;
    var got: usize = 0;
    try std.testing.expectEqual(Err.ok, recv(&slot, &sess, &cli_rx, &got));
    try std.testing.expectEqualStrings("ack-tls13", cli_rx[0..got]);
}

fn noopSend(_: ?*anyopaque, _: ?[*]const u8, _: usize, _: ?*usize) u16 {
    return Err.ok;
}

fn noopRecv(_: ?*anyopaque, _: ?[*]u8, _: usize, _: ?*usize) u16 {
    return Err.ok;
}

test "globalInit succeeds and inactive slot rejects handshake/send/recv cleanly" {
    try std.testing.expectEqual(Err.ok, globalInit());
    var slot: SlotState = .{};
    const sess = Session{
        .transport = .{ .send = noopSend, .recv = noopRecv, .ctx = null },
    };
    try std.testing.expectEqual(@as(u32, 1), verifyResult(&slot));
    try std.testing.expectEqual(Err.invalid_arg, handshake(&slot, &sess));
    var moved: usize = 0;
    try std.testing.expectEqual(Err.invalid_arg, send(&slot, &sess, "abc", &moved));
    var rx: [8]u8 = undefined;
    try std.testing.expectEqual(Err.invalid_arg, recv(&slot, &sess, &rx, &moved));

    var cs_id: u16 = 99;
    var cs_name: []const u8 = "unchanged";
    cipherSuite(&slot, &cs_id, &cs_name);
    try std.testing.expectEqual(@as(u16, 99), cs_id);
    try std.testing.expectEqualStrings("unchanged", cs_name);
}

test "sessionSetup handles invalid CA PEM fail-closed and sessionFree resets state" {
    var slot: SlotState = .{};
    const bad_pem = "not-a-valid-pem";
    const sess = Session{
        .transport = .{ .send = noopSend, .recv = noopRecv, .ctx = null },
        .server_name = "example.com",
        .verify_mode = .required,
        .ca_pem = bad_pem.ptr,
        .ca_pem_len = bad_pem.len,
    };
    try std.testing.expectEqual(Err.ok, sessionSetup(&slot, &sess));
    try std.testing.expect(slot.active);
    try std.testing.expect(!slot.has_trust_store);
    try std.testing.expectEqual(Err.comm_error, handshake(&slot, &sess));
    sessionFree(&slot);
    try std.testing.expect(!slot.active);
}

test "sessionSetup accepts verify_mode .none and reports verified flags as 0" {
    var slot: SlotState = .{};
    const sess = Session{
        .transport = .{ .send = noopSend, .recv = noopRecv, .ctx = null },
        .verify_mode = .none,
    };
    try std.testing.expectEqual(Err.ok, sessionSetup(&slot, &sess));
    defer sessionFree(&slot);
    try std.testing.expectEqual(@as(u32, 0), verifyResult(&slot));
}

test "TlsServer rejects out-of-order finishHandshake and initiateKeyUpdate without panicking" {
    const srv = @import("core/server.zig");
    var rng = zcrypto.DeterministicRng.init(@splat(0x33));
    var prov = zcrypto.SoftwareProvider.init(&rng);
    var pipe = srv.LoopbackPipe(512){};
    var server = srv.TlsServer(zcrypto.SoftwareProvider, .{ .record_buf_size = 512, .hs_buf_size = 512 }).init(&prov, .{
        .cert_chain_ders = &.{},
        .signer = .{ .ed25519 = @splat(1) },
    });
    defer server.deinit();
    server.suite = .tls_aes_128_gcm_sha256;
    try std.testing.expectError(error.InvalidState, server.finishHandshake(pipe.serverTransport()));
    try std.testing.expectError(error.InvalidState, server.initiateKeyUpdate(pipe.serverTransport(), false));
}

test "SlotState.resetInPlace and sessionSetup initialize cleanly from dirty memory" {
    var slot: SlotState = undefined;
    @memset(std.mem.asBytes(&slot), 0xA5);
    slot.resetInPlace();
    try std.testing.expect(!slot.active);
    try std.testing.expect(!slot.has_trust_store);
    try std.testing.expectEqual(@as(usize, 0), slot.server_name_len);
    try std.testing.expectEqual(@as(usize, 0), slot.trust_store.count);
    try std.testing.expectEqual(@as(i64, 0), slot.now_unix);

    const sess = Session{
        .transport = .{ .send = noopSend, .recv = noopRecv, .ctx = null },
        .server_name = "dirty.local",
        .verify_mode = .none,
    };
    try std.testing.expectEqual(Err.ok, sessionSetup(&slot, &sess));
    defer sessionFree(&slot);
    try std.testing.expect(slot.active);
    try std.testing.expectEqual(zclient.State.init, slot.client.state);
    try std.testing.expectEqualStrings("dirty.local", slot.client.cfg.server_name.?);
    try std.testing.expectEqual(@as(u32, 0), verifyResult(&slot));
}

test "TlsProvider.fillRandom routes through TRNG hook and fails closed on entropy error" {
    const Hooks = struct {
        fn okTrng(buf_opt: ?[*]u8, len: u32) u16 {
            const buf = buf_opt orelse return 0x504;
            if (len == 0 or (len & 3) != 0) return 0x103;
            for (0..len) |i| buf[i] = @truncate(0xB0 + i);
            return 0;
        }
        fn failTrng(_: ?[*]u8, _: u32) u16 {
            return 0x107;
        }
    };

    defer setTrngReadHook(null);
    var prov = TlsProvider{};
    var out: [16]u8 = @splat(0x55);

    setTrngReadHook(Hooks.okTrng);
    try prov.fillRandom(&out);
    try std.testing.expectEqual(@as(u8, 0xB0), out[0]);
    try std.testing.expectEqual(@as(u8, 0xBF), out[15]);

    setTrngReadHook(Hooks.failTrng);
    @memset(&out, 0x55);
    try std.testing.expectError(zcrypto.CryptoError.EntropyUnavailable, prov.fillRandom(&out));
    for (out) |b| try std.testing.expectEqual(@as(u8, 0), b);
}
