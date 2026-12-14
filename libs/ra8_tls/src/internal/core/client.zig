//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding bounded-buffer RFC 8446 TLS 1.3 Client state machine.
//! Zero heap allocation; explicit fixed I/O and handshake reassembly buffers;
//! compatible with `ra8_tls` C transport callbacks and `ra8_zig_tcpip`.

const std = @import("std");
const c = @import("crypto.zig");
const hs = @import("handshake.zig");
const ks = @import("key_schedule.zig");
const rec = @import("record.zig");
const x509 = @import("x509.zig");
const verify = @import("x509_verify.zig");

pub const TransportError = error{
    WouldBlock,
    Closed,
    IoError,
};

/// Non-allocating byte-stream transport abstraction.
pub const Transport = struct {
    ctx: *anyopaque,
    read_fn: *const fn (ctx: *anyopaque, out: []u8) TransportError!usize,
    write_fn: *const fn (ctx: *anyopaque, data: []const u8) TransportError!usize,

    pub fn read(self: Transport, out: []u8) TransportError!usize {
        return self.read_fn(self.ctx, out);
    }

    pub fn write(self: Transport, data: []const u8) TransportError!usize {
        return self.write_fn(self.ctx, data);
    }

    pub fn writeAll(self: Transport, data: []const u8) TransportError!void {
        var off: usize = 0;
        while (off < data.len) {
            const n = try self.write(data[off..]);
            if (n == 0) return TransportError.Closed;
            off += n;
        }
    }

    pub fn readExact(self: Transport, out: []u8) TransportError!void {
        var off: usize = 0;
        while (off < out.len) {
            const n = try self.read(out[off..]);
            if (n == 0) return TransportError.Closed;
            off += n;
        }
    }
};

/// C-ABI transport adapter matching `ra8_tls_transport_t` in `libs/ra8_tls/inc/ra8_tls.h`.
pub const Ra8TlsCTransport = extern struct {
    send: ?*const fn (?*anyopaque, ?[*]const u8, usize, ?*usize) callconv(.c) u16 = null,
    recv: ?*const fn (?*anyopaque, ?[*]u8, usize, ?*usize) callconv(.c) u16 = null,
    ctx: ?*anyopaque = null,

    pub fn asTransport(self: *Ra8TlsCTransport) Transport {
        return .{
            .ctx = self,
            .read_fn = readThunk,
            .write_fn = writeThunk,
        };
    }

    fn readThunk(raw_ctx: *anyopaque, out: []u8) TransportError!usize {
        const self: *Ra8TlsCTransport = @ptrCast(@alignCast(raw_ctx));
        const recv_cb = self.recv orelse return TransportError.IoError;
        var got: usize = 0;
        const rc = recv_cb(self.ctx, out.ptr, out.len, &got);
        if (rc == 0) return if (got == 0) TransportError.Closed else got;
        if (rc == 0x10B or rc == 0x203) return TransportError.WouldBlock;
        return TransportError.IoError;
    }

    fn writeThunk(raw_ctx: *anyopaque, data: []const u8) TransportError!usize {
        const self: *Ra8TlsCTransport = @ptrCast(@alignCast(raw_ctx));
        const send_cb = self.send orelse return TransportError.IoError;
        var sent: usize = 0;
        const rc = send_cb(self.ctx, data.ptr, data.len, &sent);
        if (rc == 0) return sent;
        if (rc == 0x10B or rc == 0x203) return TransportError.WouldBlock;
        return TransportError.IoError;
    }
};

/// Mirrors `ra8_tls_verify_mode_t`.
pub const VerifyMode = enum(u8) {
    required = 0,
    optional = 1,
    none = 2,
};

pub const BufferConfig = struct {
    /// Max plaintext + AEAD overhead buffer size (default 4096 + 261 for embedded; 16645 for RFC max).
    record_buf_size: usize = 4357,
    /// Max single reassembled handshake message (e.g. Certificate chain).
    hs_buf_size: usize = 4096,
};

pub const ClientConfig = struct {
    server_name: ?[]const u8 = null,
    verify_mode: VerifyMode = .required,
    trust_store: ?*const verify.TrustStore = null,
    now_unix: i64 = 0,
    preferred_group: hs.NamedGroup = .x25519,
    cipher_suites: []const ks.CipherSuite = &ks.default_cipher_suites,
};

pub const TlsError = c.CryptoError || rec.RecordError || hs.HandshakeError || verify.VerifyError || TransportError || error{
    InvalidState,
    AlertReceived,
    CertificateVerifyFailed,
    FinishedMismatch,
    MissingTrustStore,
    HandshakeBufferOverflow,
    SessionIdMismatch,
    KeyShareMismatch,
};

pub const State = enum(u8) {
    init,
    await_server_hello,
    await_encrypted_extensions,
    await_certificate,
    await_certificate_verify,
    await_server_finished,
    connected,
    closed,
    failed,
};

pub fn TlsClient(comptime Crypto: type, comptime buf_cfg: BufferConfig) type {
    comptime c.assertCryptoProvider(Crypto);

    return struct {
        const Self = @This();

        provider: *Crypto,
        cfg: ClientConfig,
        state: State = .init,

        suite: ?ks.CipherSuite = null,
        selected_group: hs.NamedGroup = .x25519,
        key_schedule: ?ks.KeySchedule = null,
        transcript: c.Hasher = c.Hasher.init(.sha256),
        ch_t256: c.Hasher = c.Hasher.init(.sha256),
        ch_t384: c.Hasher = c.Hasher.init(.sha384),

        read_cipher: rec.RecordCipher = .{},
        write_cipher: rec.RecordCipher = .{},

        // Ephemeral key shares offered in ClientHello (zeroized once shared secret derived).
        x25519_sk: [32]u8 = @splat(0),
        x25519_pk: [32]u8 = @splat(0),
        p256_sk: [32]u8 = @splat(0),
        p256_pk: [65]u8 = @splat(0),
        legacy_session_id: [32]u8 = @splat(0),

        // Leaf server certificate public key extracted during Certificate message.
        server_pubkey: ?x509.PublicKey = null,
        cert_verified: bool = false,
        leaf_der_buf: [1536]u8 = undefined,
        leaf_der_len: usize = 0,
        last_alert: ?rec.AlertDescription = null,

        // Fixed bounded scratch / reassembly buffers (zero heap allocation).
        tx_buf: [buf_cfg.record_buf_size]u8 = undefined,
        rx_buf: [buf_cfg.record_buf_size]u8 = undefined,
        plain_buf: [buf_cfg.record_buf_size]u8 = undefined,
        hs_buf: [buf_cfg.hs_buf_size]u8 = undefined,
        hs_len: usize = 0,

        // Buffered unread application data from the last decrypted app_data record.
        app_start: usize = 0,
        app_end: usize = 0,

        pub fn init(provider: *Crypto, cfg: ClientConfig) Self {
            return .{
                .provider = provider,
                .cfg = cfg,
            };
        }

        pub fn deinit(self: *Self) void {
            if (self.key_schedule) |*k| k.zeroize();
            self.read_cipher.reset();
            self.write_cipher.reset();
            c.secureZero(&self.x25519_sk);
            c.secureZero(&self.p256_sk);
            c.secureZero(&self.plain_buf);
            c.secureZero(&self.hs_buf);
            self.state = .closed;
        }

        pub fn cipherSuite(self: *const Self) ?ks.CipherSuite {
            return self.suite;
        }

        pub fn isConnected(self: *const Self) bool {
            return self.state == .connected;
        }

        /// Executes the complete RFC 8446 TLS 1.3 client handshake over `transport`.
        pub fn handshake(self: *Self, transport: Transport) TlsError!void {
            try self.startHandshake(transport);
            try self.completeHandshake(transport);
        }

        /// Flight 1: Generates ephemeral keys, sends ClientHello, and enters `.await_server_hello`.
        pub fn startHandshake(self: *Self, transport: Transport) TlsError!void {
            if (self.state != .init) return TlsError.InvalidState;
            errdefer self.state = .failed;

            if (self.cfg.verify_mode == .required and self.cfg.trust_store == null) {
                return TlsError.MissingTrustStore;
            }

            // Generate client_random, legacy_session_id, and ephemeral key share(s).
            var client_random: [32]u8 = undefined;
            try self.provider.fillRandom(&client_random);
            try self.provider.fillRandom(&self.legacy_session_id);

            var shares: [2]hs.KeyShareEntry = undefined;
            var share_count: usize = 0;
            if (self.cfg.preferred_group == .secp256r1) {
                try self.provider.p256Keypair(&self.p256_sk, &self.p256_pk);
                shares[0] = .{ .group = .secp256r1, .key_exchange = &self.p256_pk };
                share_count = 1;
            } else {
                try self.provider.x25519Keypair(&self.x25519_sk, &self.x25519_pk);
                shares[0] = .{ .group = .x25519, .key_exchange = &self.x25519_pk };
                share_count = 1;
            }

            var ch_msg_buf: [512]u8 = undefined;
            const ch_msg = try hs.buildClientHello(.{
                .random = client_random,
                .legacy_session_id = &self.legacy_session_id,
                .cipher_suites = self.cfg.cipher_suites,
                .server_name = self.cfg.server_name,
                .key_shares = shares[0..share_count],
            }, &ch_msg_buf);

            // Track both SHA-256 and SHA-384 transcripts until ServerHello chooses suite.
            self.ch_t256 = c.Hasher.init(.sha256);
            self.ch_t384 = c.Hasher.init(.sha384);
            self.ch_t256.update(ch_msg);
            self.ch_t384.update(ch_msg);

            const ch_rec = try rec.writePlaintextRecord(.handshake, rec.legacy_version_10, ch_msg, &self.tx_buf);
            try transport.writeAll(ch_rec);
            self.state = .await_server_hello;
        }

        /// Flight 2: Processes ServerHello..ServerFinished, verifies cert/sig/MAC, sends ClientFinished.
        pub fn completeHandshake(self: *Self, transport: Transport) TlsError!void {
            if (self.state != .await_server_hello) return TlsError.InvalidState;
            errdefer self.state = .failed;

            // 1. Read ServerHello (plaintext handshake record).
            var sh_msg_buf: [512]u8 = undefined;
            const sh_msg = try self.readNextHandshakeMsg(transport, &sh_msg_buf);
            if (sh_msg[0] != @backingInt(hs.HandshakeType.server_hello)) {
                return TlsError.UnexpectedMessage;
            }
            const sh = try hs.parseServerHello(sh_msg[4..]);
            if (!std.mem.eql(u8, sh.legacy_session_id_echo, &self.legacy_session_id)) {
                return TlsError.SessionIdMismatch;
            }
            if (sh.key_share.group != self.cfg.preferred_group) {
                return TlsError.KeyShareMismatch;
            }

            self.suite = sh.cipher_suite;
            self.selected_group = sh.key_share.group;
            self.transcript = switch (sh.cipher_suite.hashAlg()) {
                .sha256 => self.ch_t256,
                .sha384 => self.ch_t384,
            };
            self.transcript.update(sh_msg);

            // Compute ECDHE shared secret and wipe ephemeral private keys immediately.
            var shared_secret: [32]u8 = undefined;
            defer c.secureZero(&shared_secret);
            switch (sh.key_share.group) {
                .x25519 => try self.provider.x25519Shared(self.x25519_sk, sh.key_share.key_exchange[0..32].*, &shared_secret),
                .secp256r1 => try self.provider.p256Ecdh(self.p256_sk, sh.key_share.key_exchange, &shared_secret),
                else => return TlsError.UnsupportedGroup,
            }
            c.secureZero(&self.x25519_sk);
            c.secureZero(&self.p256_sk);

            // Advance TLS 1.3 Key Schedule to handshake traffic keys.
            var sched = try ks.KeySchedule.init(self.provider, sh.cipher_suite);
            try sched.advanceToHandshake(self.provider, &shared_secret);

            var th_buf: [c.Hasher.max_digest_len]u8 = undefined;
            const th_sh = self.transcript.peekDigest(&th_buf);
            try sched.deriveHandshakeTrafficSecrets(self.provider, th_sh);
            self.key_schedule = sched;

            const s_hs_keys = try ks.deriveTrafficKeys(self.provider, sh.cipher_suite, &self.key_schedule.?.server_handshake_secret);
            const c_hs_keys = try ks.deriveTrafficKeys(self.provider, sh.cipher_suite, &self.key_schedule.?.client_handshake_secret);
            self.read_cipher.setKeys(s_hs_keys);
            self.write_cipher.setKeys(c_hs_keys);
            self.state = .await_encrypted_extensions;

            // 2. Read EncryptedExtensions.
            var msg_buf: [buf_cfg.hs_buf_size]u8 = undefined;
            const ee_msg = try self.readNextHandshakeMsg(transport, &msg_buf);
            if (ee_msg[0] != @backingInt(hs.HandshakeType.encrypted_extensions)) {
                return TlsError.UnexpectedMessage;
            }
            try hs.parseEncryptedExtensions(ee_msg[4..]);
            self.transcript.update(ee_msg);
            self.state = .await_certificate;

            // 3. Read & verify Certificate chain.
            const cert_msg = try self.readNextHandshakeMsg(transport, &msg_buf);
            if (cert_msg[0] != @backingInt(hs.HandshakeType.certificate)) {
                return TlsError.UnexpectedMessage;
            }
            var chain_ders: [verify.max_chain_depth][]const u8 = undefined;
            const cert_count = try hs.parseCertificate(cert_msg[4..], &chain_ders);
            if (cert_count == 0) return TlsError.EmptyChain;
            if (chain_ders[0].len <= self.leaf_der_buf.len) {
                @memcpy(self.leaf_der_buf[0..chain_ders[0].len], chain_ders[0]);
                self.leaf_der_len = chain_ders[0].len;
            }

            switch (self.cfg.verify_mode) {
                .required => {
                    const leaf = try verify.verifyChain(
                        self.provider,
                        chain_ders[0..cert_count],
                        self.cfg.trust_store.?,
                        self.cfg.server_name,
                        self.cfg.now_unix,
                    );
                    self.server_pubkey = leaf.pubkey;
                    self.cert_verified = true;
                },
                .optional => {
                    if (self.cfg.trust_store) |store| {
                        if (verify.verifyChain(self.provider, chain_ders[0..cert_count], store, self.cfg.server_name, self.cfg.now_unix)) |leaf| {
                            self.server_pubkey = leaf.pubkey;
                            self.cert_verified = true;
                        } else |_| {
                            const leaf = x509.parseDer(chain_ders[0]) catch return TlsError.MalformedCertificate;
                            self.server_pubkey = leaf.pubkey;
                            self.cert_verified = false;
                        }
                    } else {
                        const leaf = x509.parseDer(chain_ders[0]) catch return TlsError.MalformedCertificate;
                        self.server_pubkey = leaf.pubkey;
                        self.cert_verified = false;
                    }
                },
                .none => {
                    const leaf = x509.parseDer(chain_ders[0]) catch return TlsError.MalformedCertificate;
                    self.server_pubkey = leaf.pubkey;
                    self.cert_verified = false;
                },
            }

            self.transcript.update(cert_msg);
            const th_cert = self.transcript.peekDigest(&th_buf);
            self.state = .await_certificate_verify;

            // 4. Read & verify CertificateVerify over RFC 8446 §4.4.3 transcript content.
            const cv_msg = try self.readNextHandshakeMsg(transport, &msg_buf);
            if (cv_msg[0] != @backingInt(hs.HandshakeType.certificate_verify)) {
                return TlsError.UnexpectedMessage;
            }
            const cv = try hs.parseCertificateVerify(cv_msg[4..]);
            var cv_input_buf: [147]u8 = undefined;
            const cv_input = hs.buildCertVerifyInput(true, th_cert, &cv_input_buf);
            try self.verifyServerCertVerify(cv, cv_input);

            self.transcript.update(cv_msg);
            const th_cv = self.transcript.peekDigest(&th_buf);
            self.state = .await_server_finished;

            // 5. Read & verify Server Finished.
            const sf_msg = try self.readNextHandshakeMsg(transport, &msg_buf);
            if (sf_msg[0] != @backingInt(hs.HandshakeType.finished)) {
                return TlsError.UnexpectedMessage;
            }
            const alg = sh.cipher_suite.hashAlg();
            const sf_vd = try hs.parseFinished(sf_msg[4..], alg.digestLen());

            var s_fin_key: ks.Secret = .{};
            defer s_fin_key.zeroize();
            try ks.deriveFinishedKey(self.provider, alg, &self.key_schedule.?.server_handshake_secret, &s_fin_key);

            var expected_sf: ks.Secret = .{};
            defer expected_sf.zeroize();
            try ks.computeVerifyData(self.provider, alg, &s_fin_key, th_cv, &expected_sf);
            if (!c.constantTimeEql(expected_sf.slice(), sf_vd)) {
                return TlsError.FinishedMismatch;
            }

            self.transcript.update(sf_msg);
            const th_sf = self.transcript.peekDigest(&th_buf);

            // Derive application traffic secrets (from transcript through Server Finished).
            try self.key_schedule.?.advanceToMaster(self.provider);
            try self.key_schedule.?.deriveAppTrafficSecrets(self.provider, th_sf);

            // 6. Send Client Finished (encrypted with client handshake traffic keys).
            var c_fin_key: ks.Secret = .{};
            defer c_fin_key.zeroize();
            try ks.deriveFinishedKey(self.provider, alg, &self.key_schedule.?.client_handshake_secret, &c_fin_key);

            var c_vd: ks.Secret = .{};
            defer c_vd.zeroize();
            try ks.computeVerifyData(self.provider, alg, &c_fin_key, th_sf, &c_vd);

            var cf_buf: [64]u8 = undefined;
            const cf_msg = try hs.buildFinished(c_vd.slice(), &cf_buf);
            const cf_rec = try rec.sealRecord(self.provider, &self.write_cipher, .handshake, cf_msg, &self.tx_buf);
            try transport.writeAll(cf_rec);

            // Switch both directions to application traffic keys.
            const s_app_keys = try ks.deriveTrafficKeys(self.provider, sh.cipher_suite, &self.key_schedule.?.server_app_secret);
            const c_app_keys = try ks.deriveTrafficKeys(self.provider, sh.cipher_suite, &self.key_schedule.?.client_app_secret);
            self.read_cipher.setKeys(s_app_keys);
            self.write_cipher.setKeys(c_app_keys);
            self.state = .connected;
        }

        /// Encrypts and transmits `data` as one or more TLS 1.3 application_data records.
        pub fn send(self: *Self, transport: Transport, data: []const u8) TlsError!usize {
            if (self.state != .connected) return TlsError.InvalidState;
            if (data.len == 0) return 0;

            const max_chunk = @min(rec.max_plaintext_len, buf_cfg.record_buf_size - rec.header_len - rec.aead_tag_len - 1);
            var off: usize = 0;
            while (off < data.len) {
                const chunk_len = @min(data.len - off, max_chunk);
                const sealed = try rec.sealRecord(
                    self.provider,
                    &self.write_cipher,
                    .application_data,
                    data[off .. off + chunk_len],
                    &self.tx_buf,
                );
                try transport.writeAll(sealed);
                off += chunk_len;
            }
            return off;
        }

        /// Reads decrypted application data into `out`. Returns `0` on clean peer `close_notify`.
        pub fn recv(self: *Self, transport: Transport, out: []u8) TlsError!usize {
            if (self.state == .closed) return 0;
            if (self.state != .connected) return TlsError.InvalidState;
            if (out.len == 0) return 0;

            if (self.app_start < self.app_end) {
                return self.drainAppBuf(out);
            }

            while (true) {
                const opened = try self.readNextRecord(transport);
                switch (opened.content_type) {
                    .application_data => {
                        if (opened.data.len == 0) continue;
                        self.app_start = 0;
                        self.app_end = opened.data.len;
                        return self.drainAppBuf(out);
                    },
                    .alert => {
                        if (opened.data.len != 2) return TlsError.DecodeError;
                        const desc: rec.AlertDescription = @fromBackingInt(@intCast(opened.data[1]));
                        self.last_alert = desc;
                        if (desc == .close_notify) {
                            self.state = .closed;
                            return 0;
                        }
                        self.state = .failed;
                        return TlsError.AlertReceived;
                    },
                    .handshake => {
                        try self.handlePostHandshake(transport, opened.data);
                    },
                    else => return TlsError.UnexpectedMessage,
                }
            }
        }

        /// Initiates RFC 8446 §4.6.3 KeyUpdate on the client write cipher (and optionally asks peer to update).
        pub fn initiateKeyUpdate(self: *Self, transport: Transport, request_peer_update: bool) TlsError!void {
            if (self.state != .connected) return TlsError.InvalidState;
            var ku_buf: [8]u8 = undefined;
            const ku_msg = try hs.buildKeyUpdate(request_peer_update, &ku_buf);
            const sealed = try rec.sealRecord(self.provider, &self.write_cipher, .handshake, ku_msg, &self.tx_buf);
            try transport.writeAll(sealed);
            try self.ratchetWriteKeys();
        }

        /// Sends encrypted `close_notify` alert and transitions to `.closed`.
        pub fn close(self: *Self, transport: Transport) TlsError!void {
            if (self.state == .connected) {
                const alert = [_]u8{ @backingInt(rec.AlertLevel.warning), @backingInt(rec.AlertDescription.close_notify) };
                const sealed = try rec.sealRecord(self.provider, &self.write_cipher, .alert, &alert, &self.tx_buf);
                transport.writeAll(sealed) catch {};
            }
            self.deinit();
        }

        fn drainAppBuf(self: *Self, out: []u8) usize {
            const avail = self.app_end - self.app_start;
            const n = @min(avail, out.len);
            @memcpy(out[0..n], self.plain_buf[self.app_start .. self.app_start + n]);
            self.app_start += n;
            return n;
        }

        fn verifyServerCertVerify(self: *Self, cv: hs.ParsedCertificateVerify, input: []const u8) TlsError!void {
            const pk = self.server_pubkey orelse return TlsError.CertificateVerifyFailed;
            switch (cv.scheme) {
                .ed25519 => {
                    const ed_pk = switch (pk) {
                        .ed25519 => |k| k,
                        else => return TlsError.CertificateVerifyFailed,
                    };
                    if (cv.signature.len != 64) return TlsError.CertificateVerifyFailed;
                    self.provider.ed25519Verify(ed_pk, input, cv.signature[0..64].*) catch
                        return TlsError.CertificateVerifyFailed;
                },
                .ecdsa_secp256r1_sha256 => {
                    const p256_pk = switch (pk) {
                        .ecdsa_p256 => |k| k,
                        else => return TlsError.CertificateVerifyFailed,
                    };
                    self.provider.ecdsaP256VerifyDer(&p256_pk, input, cv.signature) catch
                        return TlsError.CertificateVerifyFailed;
                },
                else => return TlsError.UnsupportedSignatureScheme,
            }
        }

        fn handlePostHandshake(self: *Self, transport: Transport, data: []const u8) TlsError!void {
            var pos: usize = 0;
            while (pos < data.len) {
                if (data.len - pos < 4) return TlsError.DecodeError;
                const msg_type: hs.HandshakeType = @fromBackingInt(@intCast(data[pos]));
                const body_len: usize = (@as(usize, data[pos + 1]) << 16) |
                    (@as(usize, data[pos + 2]) << 8) |
                    @as(usize, data[pos + 3]);
                if (4 + body_len > data.len - pos) return TlsError.DecodeError;
                const body = data[pos + 4 .. pos + 4 + body_len];
                pos += 4 + body_len;

                switch (msg_type) {
                    .new_session_ticket => {}, // Freestanding client ignores resumption tickets
                    .key_update => {
                        const req = try hs.parseKeyUpdate(body);
                        try self.ratchetReadKeys();
                        if (req) {
                            try self.initiateKeyUpdate(transport, false);
                        }
                    },
                    else => return TlsError.UnexpectedMessage,
                }
            }
        }

        fn ratchetReadKeys(self: *Self) TlsError!void {
            const suite = self.suite orelse return TlsError.InvalidState;
            const sched = &(self.key_schedule orelse return TlsError.InvalidState);
            const next = try ks.updateTrafficSecret(self.provider, suite.hashAlg(), &sched.server_app_secret);
            sched.server_app_secret.zeroize();
            sched.server_app_secret = next;
            const keys = try ks.deriveTrafficKeys(self.provider, suite, &sched.server_app_secret);
            self.read_cipher.setKeys(keys);
        }

        fn ratchetWriteKeys(self: *Self) TlsError!void {
            const suite = self.suite orelse return TlsError.InvalidState;
            const sched = &(self.key_schedule orelse return TlsError.InvalidState);
            const next = try ks.updateTrafficSecret(self.provider, suite.hashAlg(), &sched.client_app_secret);
            sched.client_app_secret.zeroize();
            sched.client_app_secret = next;
            const keys = try ks.deriveTrafficKeys(self.provider, suite, &sched.client_app_secret);
            self.write_cipher.setKeys(keys);
        }

        fn readNextRecord(self: *Self, transport: Transport) TlsError!rec.OpenedRecord {
            while (true) {
                var hdr_bytes: [rec.header_len]u8 = undefined;
                try transport.readExact(&hdr_bytes);
                const hdr = rec.RecordHeader.parse(&hdr_bytes);
                if (hdr.length > self.rx_buf.len) return TlsError.RecordOverflow;
                const payload = self.rx_buf[0..hdr.length];
                try transport.readExact(payload);

                // RFC 8446 §5: Ignore legacy middlebox ChangeCipherSpec records during handshake.
                if (hdr.content_type == .change_cipher_spec) {
                    if (payload.len != 1 or payload[0] != 1) return TlsError.UnexpectedMessage;
                    if (self.state == .connected) return TlsError.UnexpectedMessage;
                    continue;
                }

                if (!self.read_cipher.active) {
                    if (hdr.content_type == .alert) {
                        if (payload.len == 2) self.last_alert = @fromBackingInt(@intCast(payload[1]));
                        return TlsError.AlertReceived;
                    }
                    @memcpy(self.plain_buf[0..payload.len], payload);
                    return .{
                        .content_type = hdr.content_type,
                        .data = self.plain_buf[0..payload.len],
                    };
                }

                return try rec.openRecord(self.provider, &self.read_cipher, &hdr_bytes, payload, &self.plain_buf);
            }
        }

        /// Reads exactly one complete TLS handshake message (handling coalesced & fragmented records).
        fn readNextHandshakeMsg(self: *Self, transport: Transport, out: []u8) TlsError![]u8 {
            while (true) {
                if (self.hs_len >= 4) {
                    const body_len: usize = (@as(usize, self.hs_buf[1]) << 16) |
                        (@as(usize, self.hs_buf[2]) << 8) |
                        @as(usize, self.hs_buf[3]);
                    const total = 4 + body_len;
                    if (total > self.hs_buf.len or total > out.len) return TlsError.HandshakeBufferOverflow;
                    if (self.hs_len >= total) {
                        @memcpy(out[0..total], self.hs_buf[0..total]);
                        const rem = self.hs_len - total;
                        if (rem > 0) std.mem.copyForwards(u8, self.hs_buf[0..rem], self.hs_buf[total..self.hs_len]);
                        self.hs_len = rem;
                        return out[0..total];
                    }
                }

                const opened = try self.readNextRecord(transport);
                if (opened.content_type == .alert) {
                    if (opened.data.len == 2) self.last_alert = @fromBackingInt(@intCast(opened.data[1]));
                    return TlsError.AlertReceived;
                }
                if (opened.content_type != .handshake or opened.data.len == 0) {
                    return TlsError.UnexpectedMessage;
                }
                if (self.hs_len + opened.data.len > self.hs_buf.len) {
                    return TlsError.HandshakeBufferOverflow;
                }
                @memcpy(self.hs_buf[self.hs_len .. self.hs_len + opened.data.len], opened.data);
                self.hs_len += opened.data.len;
            }
        }
    };
}
