//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding bounded-buffer RFC 8446 TLS 1.3 Client state machine.
//! Zero heap allocation; explicit fixed I/O and handshake reassembly buffers;
//! compatible with `fw_tls` C transport callbacks and `ra8_tcpip`.

const std = @import("std");
const c = @import("crypto.zig");
const hs = @import("handshake.zig");
const ks = @import("key_schedule.zig");
const rec = @import("record.zig");
const resumption = @import("resumption.zig");
const x509 = @import("x509.zig");
const mtls = @import("mtls.zig");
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
            if (n > data.len - off) return TransportError.IoError;
            off += n;
        }
    }

    pub fn readExact(self: Transport, out: []u8) TransportError!void {
        var off: usize = 0;
        while (off < out.len) {
            const n = try self.read(out[off..]);
            if (n == 0) return TransportError.Closed;
            if (n > out.len - off) return TransportError.IoError;
            off += n;
        }
    }
};

/// C-ABI transport adapter matching `fw_tls_transport_t`.
pub const Ra8TlsCTransport = extern struct {
    send: ?*const fn (?*anyopaque, ?[*]const u8, usize, ?*usize) u16 = null,
    recv: ?*const fn (?*anyopaque, ?[*]u8, usize, ?*usize) u16 = null,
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
        if (rc == 0) {
            if (got > out.len) return TransportError.IoError;
            return if (got == 0) TransportError.Closed else got;
        }
        if (rc == 0x10B or rc == 0x203) return TransportError.WouldBlock;
        return TransportError.IoError;
    }

    fn writeThunk(raw_ctx: *anyopaque, data: []const u8) TransportError!usize {
        const self: *Ra8TlsCTransport = @ptrCast(@alignCast(raw_ctx));
        const send_cb = self.send orelse return TransportError.IoError;
        var sent: usize = 0;
        const rc = send_cb(self.ctx, data.ptr, data.len, &sent);
        if (rc == 0) {
            if (sent > data.len) return TransportError.IoError;
            return sent;
        }
        if (rc == 0x10B or rc == 0x203) return TransportError.WouldBlock;
        return TransportError.IoError;
    }
};

/// Mirrors `fw_tls_verify_mode_t`.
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
    client_auth: ?mtls.ClientIdentity = null,
    alpn_protocols: []const []const u8 = &.{},
    resumption_ticket: ?*const resumption.SessionTicket = null,
    allow_hello_retry: bool = true,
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
        client_random: [32]u8 = @splat(0),
        legacy_session_id: [32]u8 = @splat(0),
        active_group: hs.NamedGroup = .x25519,
        received_hrr: bool = false,

        // ALPN & PSK resumption state.
        negotiated_alpn_buf: [resumption.max_alpn_len]u8 = @splat(0),
        negotiated_alpn_len: usize = 0,
        offered_psk: bool = false,
        resumed: bool = false,
        resumption_master_secret: ks.Secret = .{},
        received_ticket: ?resumption.SessionTicket = null,

        // Leaf server certificate public key extracted during Certificate message.
        server_pubkey: ?x509.PublicKey = null,
        cert_verified: bool = false,
        server_requested_client_cert: bool = false,
        sent_client_cert: bool = false,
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
        rx_hdr_buf: [rec.header_len]u8 = @splat(0),
        rx_hdr_got: usize = 0,
        rx_payload_got: usize = 0,
        cert_req_ctx_buf: [64]u8 = @splat(0),
        cert_req_ctx_len: usize = 0,
        cert_req_algs: [8]hs.SignatureScheme = @splat(.ed25519),
        cert_req_alg_count: usize = 0,

        /// Initializes a `TlsClient` directly in place without staging a ~20 KiB
        /// struct temporary on the caller's stack (critical for RTOS threads).
        pub fn initInPlace(self: *Self, provider: *Crypto, cfg: ClientConfig) void {
            comptime std.debug.assert(@typeInfo(Self).@"struct".field_names.len == 46);
            self.provider = provider;
            self.cfg = cfg;
            self.state = .init;
            self.suite = null;
            self.selected_group = .x25519;
            self.key_schedule = null;
            self.transcript = c.Hasher.init(.sha256);
            self.ch_t256 = c.Hasher.init(.sha256);
            self.ch_t384 = c.Hasher.init(.sha384);
            self.read_cipher = .{};
            self.write_cipher = .{};
            @memset(&self.x25519_sk, 0);
            @memset(&self.x25519_pk, 0);
            @memset(&self.p256_sk, 0);
            @memset(&self.p256_pk, 0);
            @memset(&self.client_random, 0);
            @memset(&self.legacy_session_id, 0);
            self.active_group = .x25519;
            self.received_hrr = false;
            @memset(&self.negotiated_alpn_buf, 0);
            self.negotiated_alpn_len = 0;
            self.offered_psk = false;
            self.resumed = false;
            self.resumption_master_secret = .{};
            self.received_ticket = null;
            self.server_pubkey = null;
            self.cert_verified = false;
            self.server_requested_client_cert = false;
            self.sent_client_cert = false;
            self.leaf_der_buf = undefined;
            self.leaf_der_len = 0;
            self.last_alert = null;
            self.tx_buf = undefined;
            self.rx_buf = undefined;
            self.plain_buf = undefined;
            self.hs_buf = undefined;
            self.hs_len = 0;
            self.app_start = 0;
            self.app_end = 0;
            @memset(&self.rx_hdr_buf, 0);
            self.rx_hdr_got = 0;
            self.rx_payload_got = 0;
            @memset(&self.cert_req_ctx_buf, 0);
            self.cert_req_ctx_len = 0;
            self.cert_req_algs = @splat(.ed25519);
            self.cert_req_alg_count = 0;
        }

        pub fn init(provider: *Crypto, cfg: ClientConfig) Self {
            var self: Self = undefined;
            self.initInPlace(provider, cfg);
            return self;
        }

        pub fn deinit(self: *Self) void {
            if (self.key_schedule) |*k| k.zeroize();
            self.resumption_master_secret.zeroize();
            if (self.received_ticket) |*t| t.zeroize();
            self.received_ticket = null;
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

        pub fn isResumed(self: *const Self) bool {
            return self.resumed;
        }

        pub fn negotiatedAlpn(self: *const Self) ?[]const u8 {
            if (self.negotiated_alpn_len == 0) return null;
            return self.negotiated_alpn_buf[0..self.negotiated_alpn_len];
        }

        pub fn lastSessionTicket(self: *const Self) ?*const resumption.SessionTicket {
            if (self.received_ticket) |*t| return t;
            return null;
        }

        /// Executes the complete RFC 8446 TLS 1.3 client handshake over `transport`.
        pub fn handshake(self: *Self, transport: Transport) TlsError!void {
            try self.startHandshake(transport);
            try self.completeHandshake(transport);
        }

        /// Flight 1: Generates ephemeral keys, sends ClientHello, and enters `.await_server_hello`.
        pub fn startHandshake(self: *Self, transport: Transport) TlsError!void {
            if (self.state != .init) return TlsError.InvalidState;
            self.startHandshakeInner(transport) catch |err| {
                if (err != TlsError.WouldBlock) self.state = .failed;
                return err;
            };
        }

        fn startHandshakeInner(self: *Self, transport: Transport) TlsError!void {
            if (self.cfg.verify_mode == .required and self.cfg.trust_store == null) {
                return TlsError.MissingTrustStore;
            }

            // Generate client_random, legacy_session_id, and ephemeral key share.
            try self.provider.fillRandom(&self.client_random);
            try self.provider.fillRandom(&self.legacy_session_id);
            self.active_group = self.cfg.preferred_group;
            self.received_hrr = false;
            self.negotiated_alpn_len = 0;
            self.resumed = false;
            self.offered_psk = false;

            self.ch_t256 = c.Hasher.init(.sha256);
            self.ch_t384 = c.Hasher.init(.sha384);
            try self.sendClientHelloFlight(transport, null, false);
            self.state = .await_server_hello;
        }

        fn sendClientHelloFlight(self: *Self, transport: Transport, cookie: ?[]const u8, is_retry: bool) TlsError!void {
            var shares: [1]hs.KeyShareEntry = undefined;
            if (self.active_group == .secp256r1) {
                try self.provider.p256Keypair(&self.p256_sk, &self.p256_pk);
                shares[0] = .{ .group = .secp256r1, .key_exchange = &self.p256_pk };
            } else {
                try self.provider.x25519Keypair(&self.x25519_sk, &self.x25519_pk);
                shares[0] = .{ .group = .x25519, .key_exchange = &self.x25519_pk };
            }

            var psk_offer: ?hs.PskOffer = null;
            if (self.cfg.resumption_ticket) |t| {
                if (!t.isExpired(self.cfg.now_unix)) {
                    psk_offer = .{
                        .identity = t.ticketSlice(),
                        .obfuscated_ticket_age = t.obfuscatedAge(self.cfg.now_unix),
                        .binder_len = t.suite.hashAlg().digestLen(),
                    };
                    self.offered_psk = true;
                }
            }

            const ch_msg_buf = self.hs_buf[0..];
            var binders_off: usize = 0;
            const ch_msg = try hs.buildClientHelloWithBinder(.{
                .random = self.client_random,
                .legacy_session_id = &self.legacy_session_id,
                .cipher_suites = self.cfg.cipher_suites,
                .server_name = self.cfg.server_name,
                .key_shares = &shares,
                .alpn_protocols = self.cfg.alpn_protocols,
                .cookie = cookie,
                .psk_offer = psk_offer,
            }, ch_msg_buf, &binders_off);

            // Patch RFC 8446 Sec. 4.2.11.2 PSK binder over truncated ClientHello (or message_hash || HRR || truncated CH2).
            if (if (psk_offer != null) self.cfg.resumption_ticket else null) |t| {
                const alg = t.suite.hashAlg();
                var psk_ks = try ks.KeySchedule.initWithPsk(self.provider, t.suite, t.psk.slice());
                defer psk_ks.zeroize();
                var h = if (is_retry) self.transcript else c.Hasher.init(alg);
                if (binders_off > ch_msg.len) return TlsError.IllegalParameter;
                h.update(ch_msg[0..binders_off]);
                var th_b: [c.Hasher.max_digest_len]u8 = undefined;
                const trunc_hash = h.peekDigest(&th_b);
                var binder: ks.Secret = .{};
                defer binder.zeroize();
                try ks.computePskBinder(self.provider, alg, &psk_ks.early_secret, false, trunc_hash, &binder);
                const dlen = alg.digestLen();
                if (ch_msg.len - binders_off < 3 + dlen) return TlsError.IllegalParameter;
                @memcpy(ch_msg[binders_off + 3 .. binders_off + 3 + dlen], binder.slice());
            }

            if (is_retry) {
                self.transcript.update(ch_msg);
            } else {
                self.ch_t256.update(ch_msg);
                self.ch_t384.update(ch_msg);
            }

            const ch_rec = try rec.writePlaintextRecord(.handshake, rec.legacy_version_10, ch_msg, &self.tx_buf);
            try transport.writeAll(ch_rec);
        }

        fn applyHrrAndSendRetry(self: *Self, transport: Transport, hrr_msg: []const u8, sh: hs.ParsedServerHello) TlsError!void {
            if (!self.cfg.allow_hello_retry) return TlsError.HelloRetryNotSupported;
            if (self.received_hrr) return TlsError.UnexpectedMessage;
            if (!std.mem.eql(u8, sh.legacy_session_id_echo, &self.legacy_session_id)) {
                return TlsError.SessionIdMismatch;
            }
            if (sh.hrr_selected_group) |grp| {
                if (grp != .x25519 and grp != .secp256r1) return TlsError.UnsupportedGroup;
                self.active_group = grp;
            }
            // Replace transcript with RFC 8446 Sec. 4.4.1 synthetic message_hash || HRR.
            const alg = sh.cipher_suite.hashAlg();
            const ch1_hasher = switch (alg) {
                .sha256 => &self.ch_t256,
                .sha384 => &self.ch_t384,
            };
            var ch1_digest_buf: [c.Hasher.max_digest_len]u8 = undefined;
            const ch1_digest = ch1_hasher.peekDigest(&ch1_digest_buf);
            self.transcript = ks.initHrrTranscript(alg, ch1_digest, hrr_msg);
            self.suite = sh.cipher_suite;
            self.received_hrr = true;
            const hrr_cookie: ?[]const u8 = if (sh.hrr_cookie) |ck| blk: {
                if (ck.len > self.rx_buf.len) return TlsError.HandshakeBufferOverflow;
                @memcpy(self.rx_buf[0..ck.len], ck);
                break :blk self.rx_buf[0..ck.len];
            } else null;
            try self.sendClientHelloFlight(transport, hrr_cookie, true);
        }

        /// Step-wise helper for single-threaded tests: reads HelloRetryRequest and sends ClientHello2.
        pub fn processHelloRetry(self: *Self, transport: Transport) TlsError!void {
            if (self.state != .await_server_hello) return TlsError.InvalidState;
            self.processHelloRetryInner(transport) catch |err| {
                if (err != TlsError.WouldBlock) self.state = .failed;
                return err;
            };
        }

        fn processHelloRetryInner(self: *Self, transport: Transport) TlsError!void {
            var sh_msg_buf: [512]u8 = undefined;
            const sh_msg = try self.readNextHandshakeMsg(transport, &sh_msg_buf);
            if (sh_msg[0] != @backingInt(hs.HandshakeType.server_hello)) return TlsError.UnexpectedMessage;
            const sh = try hs.parseServerHelloOrHrr(sh_msg[4..]);
            if (!sh.is_hello_retry_request) return TlsError.UnexpectedMessage;
            try self.applyHrrAndSendRetry(transport, sh_msg, sh);
        }

        /// Flight 2: Processes ServerHello..ServerFinished, verifies cert/sig/MAC, sends ClientFinished.
        /// Preserves resumable handshake state across transient `error.WouldBlock` returns.
        pub fn completeHandshake(self: *Self, transport: Transport) TlsError!void {
            switch (self.state) {
                .await_server_hello,
                .await_encrypted_extensions,
                .await_certificate,
                .await_certificate_verify,
                .await_server_finished,
                => {},
                else => return TlsError.InvalidState,
            }
            self.completeHandshakeInner(transport) catch |err| {
                if (err != TlsError.WouldBlock) self.state = .failed;
                return err;
            };
        }

        fn completeHandshakeInner(self: *Self, transport: Transport) TlsError!void {
            var th_buf: [c.Hasher.max_digest_len]u8 = undefined;
            const msg_buf = self.tx_buf[0..@min(buf_cfg.hs_buf_size, self.tx_buf.len)];

            while (self.state != .connected) {
                switch (self.state) {
                    .await_server_hello => {
                        // 1. Read ServerHello (handling optional RFC 8446 Sec. 4.1.4 HelloRetryRequest).
                        const sh_msg_buf = self.tx_buf[0..@min(512, self.tx_buf.len)];
                        const sh_msg = try self.readNextHandshakeMsg(transport, sh_msg_buf);
                        if (sh_msg[0] != @backingInt(hs.HandshakeType.server_hello)) {
                            return TlsError.UnexpectedMessage;
                        }
                        const sh = try hs.parseServerHelloOrHrr(sh_msg[4..]);
                        if (sh.is_hello_retry_request) {
                            if (self.received_hrr) return TlsError.UnexpectedMessage;
                            try self.applyHrrAndSendRetry(transport, sh_msg, sh);
                            continue;
                        }
                        if (!std.mem.eql(u8, sh.legacy_session_id_echo, &self.legacy_session_id)) {
                            return TlsError.SessionIdMismatch;
                        }
                        if (sh.key_share.group != self.active_group) {
                            return TlsError.KeyShareMismatch;
                        }
                        if (self.received_hrr) {
                            if (self.suite) |prev_suite| {
                                if (sh.cipher_suite != prev_suite) return TlsError.IllegalParameter;
                            }
                        } else {
                            self.transcript = switch (sh.cipher_suite.hashAlg()) {
                                .sha256 => self.ch_t256,
                                .sha384 => self.ch_t384,
                            };
                        }
                        self.suite = sh.cipher_suite;
                        self.selected_group = sh.key_share.group;
                        self.transcript.update(sh_msg);

                        // Compute ECDHE shared secret and wipe ephemeral private keys immediately.
                        var shared_secret: [32]u8 = undefined;
                        defer c.secureZero(&shared_secret);
                        switch (sh.key_share.group) {
                            .x25519 => {
                                if (sh.key_share.key_exchange.len != 32) return TlsError.IllegalParameter;
                                try self.provider.x25519Shared(self.x25519_sk, sh.key_share.key_exchange[0..32].*, &shared_secret);
                            },
                            .secp256r1 => try self.provider.p256Ecdh(self.p256_sk, sh.key_share.key_exchange, &shared_secret),
                            else => return TlsError.UnsupportedGroup,
                        }
                        c.secureZero(&self.x25519_sk);
                        c.secureZero(&self.p256_sk);

                        // Advance TLS 1.3 Key Schedule (with PSK if server accepted resumption).
                        var sched: ks.KeySchedule = undefined;
                        if (sh.selected_psk_identity) |psk_id| {
                            if (!self.offered_psk or psk_id != 0) return TlsError.IllegalParameter;
                            const t = self.cfg.resumption_ticket orelse return TlsError.IllegalParameter;
                            if (t.suite.hashAlg() != sh.cipher_suite.hashAlg()) return TlsError.IllegalParameter;
                            sched = try ks.KeySchedule.initWithPsk(self.provider, sh.cipher_suite, t.psk.slice());
                            self.resumed = true;
                        } else {
                            sched = try ks.KeySchedule.init(self.provider, sh.cipher_suite);
                            self.resumed = false;
                        }
                        errdefer sched.zeroize();
                        try sched.advanceToHandshake(self.provider, &shared_secret);

                        const th_sh = self.transcript.peekDigest(&th_buf);
                        try sched.deriveHandshakeTrafficSecrets(self.provider, th_sh);
                        self.key_schedule = sched;
                        const ks_ptr = if (self.key_schedule) |*s| s else return TlsError.InvalidState;

                        const s_hs_keys = try ks.deriveTrafficKeys(self.provider, sh.cipher_suite, &ks_ptr.server_handshake_secret);
                        const c_hs_keys = try ks.deriveTrafficKeys(self.provider, sh.cipher_suite, &ks_ptr.client_handshake_secret);
                        self.read_cipher.setKeys(s_hs_keys);
                        self.write_cipher.setKeys(c_hs_keys);
                        self.state = .await_encrypted_extensions;
                    },

                    .await_encrypted_extensions => {
                        // 2. Read EncryptedExtensions (including ALPN validation per RFC 7301 Sec. 3.1).
                        const ee_msg = try self.readNextHandshakeMsg(transport, msg_buf);
                        if (ee_msg[0] != @backingInt(hs.HandshakeType.encrypted_extensions)) {
                            return TlsError.UnexpectedMessage;
                        }
                        const ee_info = try hs.parseEncryptedExtensionsInfo(ee_msg[4..]);
                        if (ee_info.alpn) |proto| {
                            var offered = false;
                            for (self.cfg.alpn_protocols) |p| {
                                if (std.mem.eql(u8, p, proto)) {
                                    offered = true;
                                    break;
                                }
                            }
                            if (!offered or proto.len > self.negotiated_alpn_buf.len) return TlsError.IllegalParameter;
                            @memcpy(self.negotiated_alpn_buf[0..proto.len], proto);
                            self.negotiated_alpn_len = proto.len;
                        }
                        self.transcript.update(ee_msg);
                        self.server_requested_client_cert = false;
                        self.sent_client_cert = false;
                        self.cert_req_ctx_len = 0;
                        self.cert_req_alg_count = 0;
                        self.state = if (self.resumed) .await_server_finished else .await_certificate;
                    },

                    .await_certificate => {
                        // 3. Optional CertificateRequest (mTLS) + Certificate.
                        const cert_msg = try self.readNextHandshakeMsg(transport, msg_buf);
                        if (cert_msg[0] == @backingInt(hs.HandshakeType.certificate_request) and !self.server_requested_client_cert) {
                            const cr = try hs.parseCertificateRequest(cert_msg[4..]);
                            if (cr.context.len > self.cert_req_ctx_buf.len) return TlsError.HandshakeBufferOverflow;
                            @memcpy(self.cert_req_ctx_buf[0..cr.context.len], cr.context);
                            self.cert_req_ctx_len = cr.context.len;
                            self.cert_req_algs = cr.sig_algs;
                            self.cert_req_alg_count = cr.sig_alg_count;
                            self.server_requested_client_cert = true;
                            self.transcript.update(cert_msg);
                            continue;
                        }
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
                                const store = self.cfg.trust_store orelse return TlsError.MissingTrustStore;
                                const leaf = try verify.verifyChain(
                                    self.provider,
                                    chain_ders[0..cert_count],
                                    store,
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
                        self.state = .await_certificate_verify;
                    },

                    .await_certificate_verify => {
                        // 4. Read & verify CertificateVerify over RFC 8446 Sec. 4.4.3 transcript content.
                        const th_cert = self.transcript.peekDigest(&th_buf);
                        const cv_msg = try self.readNextHandshakeMsg(transport, msg_buf);
                        if (cv_msg[0] != @backingInt(hs.HandshakeType.certificate_verify)) {
                            return TlsError.UnexpectedMessage;
                        }
                        const cv = try hs.parseCertificateVerify(cv_msg[4..]);
                        var cv_input_buf: [147]u8 = undefined;
                        const cv_input = hs.buildCertVerifyInput(true, th_cert, &cv_input_buf);
                        try self.verifyServerCertVerify(cv, cv_input);

                        self.transcript.update(cv_msg);
                        self.state = .await_server_finished;
                    },

                    .await_server_finished => {
                        const suite = self.suite orelse return TlsError.InvalidState;
                        const ks_ptr = if (self.key_schedule) |*s| s else return TlsError.InvalidState;
                        const th_cv = self.transcript.peekDigest(&th_buf);

                        // 5. Read & verify Server Finished.
                        const sf_msg = try self.readNextHandshakeMsg(transport, msg_buf);
                        if (sf_msg[0] != @backingInt(hs.HandshakeType.finished)) {
                            return TlsError.UnexpectedMessage;
                        }
                        const alg = suite.hashAlg();
                        const sf_vd = try hs.parseFinished(sf_msg[4..], alg.digestLen());

                        var s_fin_key: ks.Secret = .{};
                        defer s_fin_key.zeroize();
                        try ks.deriveFinishedKey(self.provider, alg, &ks_ptr.server_handshake_secret, &s_fin_key);

                        var expected_sf: ks.Secret = .{};
                        defer expected_sf.zeroize();
                        try ks.computeVerifyData(self.provider, alg, &s_fin_key, th_cv, &expected_sf);
                        if (!c.constantTimeEql(expected_sf.slice(), sf_vd)) {
                            return TlsError.FinishedMismatch;
                        }

                        self.transcript.update(sf_msg);
                        const th_sf = self.transcript.peekDigest(&th_buf);

                        // Derive Master Secret + Application Traffic Secrets.
                        try ks_ptr.advanceToMaster(self.provider);
                        try ks_ptr.deriveAppTrafficSecrets(self.provider, th_sf);

                        // 6. Optional mTLS Client Certificate + CertificateVerify flight.
                        if (self.server_requested_client_cert) {
                            const req_ctx = self.cert_req_ctx_buf[0..self.cert_req_ctx_len];
                            var scheme_ok = false;
                            if (self.cfg.client_auth) |id| {
                                const desired = id.signer.scheme();
                                for (self.cert_req_algs[0..self.cert_req_alg_count]) |sa| {
                                    if (sa == desired) {
                                        scheme_ok = true;
                                        break;
                                    }
                                }
                            }
                            if (if (scheme_ok) self.cfg.client_auth else null) |id| {
                                const cc_msg = try hs.buildCertificateWithContext(req_ctx, id.cert_chain_ders, self.plain_buf[0..@min(buf_cfg.hs_buf_size, self.plain_buf.len)]);
                                self.transcript.update(cc_msg);
                                const cc_rec = try rec.sealRecord(self.provider, &self.write_cipher, .handshake, cc_msg, &self.tx_buf);
                                try transport.writeAll(cc_rec);

                                const th_cc = self.transcript.peekDigest(&th_buf);
                                var c_cv_in_buf: [147]u8 = undefined;
                                const c_cv_in = hs.buildCertVerifyInput(false, th_cc, &c_cv_in_buf);
                                var sig_buf: [72]u8 = undefined;
                                const sig_bytes = try id.signer.sign(self.provider, c_cv_in, &sig_buf);
                                const c_cv_msg = try hs.buildCertificateVerify(id.signer.scheme(), sig_bytes, self.plain_buf[0..@min(buf_cfg.hs_buf_size, self.plain_buf.len)]);
                                self.transcript.update(c_cv_msg);
                                const c_cv_rec = try rec.sealRecord(self.provider, &self.write_cipher, .handshake, c_cv_msg, &self.tx_buf);
                                try transport.writeAll(c_cv_rec);
                                self.sent_client_cert = true;
                            } else {
                                const empty_cc = try hs.buildCertificateWithContext(req_ctx, &.{}, self.plain_buf[0..@min(buf_cfg.hs_buf_size, self.plain_buf.len)]);
                                self.transcript.update(empty_cc);
                                const cc_rec = try rec.sealRecord(self.provider, &self.write_cipher, .handshake, empty_cc, &self.tx_buf);
                                try transport.writeAll(cc_rec);
                            }
                        }

                        // 7. Send Client Finished (encrypted with client handshake traffic keys).
                        const th_for_cf = self.transcript.peekDigest(&th_buf);
                        var c_fin_key: ks.Secret = .{};
                        defer c_fin_key.zeroize();
                        try ks.deriveFinishedKey(self.provider, alg, &ks_ptr.client_handshake_secret, &c_fin_key);

                        var c_vd: ks.Secret = .{};
                        defer c_vd.zeroize();
                        try ks.computeVerifyData(self.provider, alg, &c_fin_key, th_for_cf, &c_vd);

                        var cf_buf: [64]u8 = undefined;
                        const cf_msg = try hs.buildFinished(c_vd.slice(), &cf_buf);
                        self.transcript.update(cf_msg);
                        const th_cf = self.transcript.peekDigest(&th_buf);
                        try ks.deriveResumptionMasterSecret(
                            self.provider,
                            alg,
                            &ks_ptr.master_secret,
                            th_cf,
                            &self.resumption_master_secret,
                        );
                        const cf_rec = try rec.sealRecord(self.provider, &self.write_cipher, .handshake, cf_msg, &self.tx_buf);
                        try transport.writeAll(cf_rec);

                        // Switch both directions to application traffic keys.
                        const s_app_keys = try ks.deriveTrafficKeys(self.provider, suite, &ks_ptr.server_app_secret);
                        const c_app_keys = try ks.deriveTrafficKeys(self.provider, suite, &ks_ptr.client_app_secret);
                        self.read_cipher.setKeys(s_app_keys);
                        self.write_cipher.setKeys(c_app_keys);
                        self.state = .connected;
                    },

                    else => return TlsError.InvalidState,
                }
            }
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
                const opened = self.readNextRecord(transport) catch |err| {
                    if (err != TlsError.WouldBlock) self.state = .failed;
                    return err;
                };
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

        /// Initiates RFC 8446 Sec. 4.6.3 KeyUpdate on the client write cipher (and optionally asks peer to update).
        pub fn initiateKeyUpdate(self: *Self, transport: Transport, request_peer_update: bool) TlsError!void {
            if (self.state != .connected) return TlsError.InvalidState;
            var ku_buf: [8]u8 = undefined;
            const ku_msg = try hs.buildKeyUpdate(request_peer_update, &ku_buf);
            const sealed = try rec.sealRecord(self.provider, &self.write_cipher, .handshake, ku_msg, &self.tx_buf);
            try transport.writeAll(sealed);
            try self.ratchetWriteKeys();
        }

        /// Sends encrypted `close_notify` alert and transitions to `.closed`.
        /// Always wipes key material and marks the session closed even if
        /// transmitting `close_notify` fails.
        pub fn close(self: *Self, transport: Transport) TlsError!void {
            defer self.deinit();
            if (self.state == .connected) {
                const alert = [_]u8{ @backingInt(rec.AlertLevel.warning), @backingInt(rec.AlertDescription.close_notify) };
                const sealed = try rec.sealRecord(self.provider, &self.write_cipher, .alert, &alert, &self.tx_buf);
                try transport.writeAll(sealed);
            }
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
            if (data.len > self.hs_buf.len - self.hs_len) return TlsError.HandshakeBufferOverflow;
            @memcpy(self.hs_buf[self.hs_len .. self.hs_len + data.len], data);
            self.hs_len += data.len;

            while (self.hs_len >= 4) {
                const msg_type: hs.HandshakeType = @fromBackingInt(@intCast(self.hs_buf[0]));
                const body_len: usize = (@as(usize, self.hs_buf[1]) << 16) |
                    (@as(usize, self.hs_buf[2]) << 8) |
                    @as(usize, self.hs_buf[3]);
                const total = 4 + body_len;
                if (total > self.hs_buf.len) return TlsError.HandshakeBufferOverflow;
                if (self.hs_len < total) break; // wait for remaining record fragments

                if (body_len > self.tx_buf.len) return TlsError.HandshakeBufferOverflow;
                const body = self.tx_buf[0..body_len];
                @memcpy(body, self.hs_buf[4..total]);

                const rem = self.hs_len - total;
                if (rem > 0) std.mem.copyForwards(u8, self.hs_buf[0..rem], self.hs_buf[total..self.hs_len]);
                self.hs_len = rem;

                switch (msg_type) {
                    .new_session_ticket => {
                        const nst = try resumption.parseNewSessionTicket(body);
                        const suite = self.suite orelse return TlsError.InvalidState;
                        if (nst.ticket.len <= resumption.max_ticket_len and self.resumption_master_secret.len > 0) {
                            var t: resumption.SessionTicket = .{
                                .suite = suite,
                                .ticket_len = nst.ticket.len,
                                .ticket_lifetime = nst.ticket_lifetime,
                                .ticket_age_add = nst.ticket_age_add,
                                .issued_unix = self.cfg.now_unix,
                                .alpn_len = self.negotiated_alpn_len,
                            };
                            @memcpy(t.ticket[0..nst.ticket.len], nst.ticket);
                            @memcpy(t.alpn[0..self.negotiated_alpn_len], self.negotiated_alpn_buf[0..self.negotiated_alpn_len]);
                            try ks.deriveResumptionPsk(
                                self.provider,
                                suite.hashAlg(),
                                &self.resumption_master_secret,
                                nst.ticket_nonce,
                                &t.psk,
                            );
                            if (self.received_ticket) |*prev| prev.zeroize();
                            self.received_ticket = t;
                        }
                    },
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
            const sched = if (self.key_schedule) |*s| s else return TlsError.InvalidState;
            const next = try ks.updateTrafficSecret(self.provider, suite.hashAlg(), &sched.server_app_secret);
            sched.server_app_secret.zeroize();
            sched.server_app_secret = next;
            const keys = try ks.deriveTrafficKeys(self.provider, suite, &sched.server_app_secret);
            self.read_cipher.setKeys(keys);
        }

        fn ratchetWriteKeys(self: *Self) TlsError!void {
            const suite = self.suite orelse return TlsError.InvalidState;
            const sched = if (self.key_schedule) |*s| s else return TlsError.InvalidState;
            const next = try ks.updateTrafficSecret(self.provider, suite.hashAlg(), &sched.client_app_secret);
            sched.client_app_secret.zeroize();
            sched.client_app_secret = next;
            const keys = try ks.deriveTrafficKeys(self.provider, suite, &sched.client_app_secret);
            self.write_cipher.setKeys(keys);
        }

        fn readNextRecord(self: *Self, transport: Transport) TlsError!rec.OpenedRecord {
            while (true) {
                while (self.rx_hdr_got < rec.header_len) {
                    const n = try transport.read(self.rx_hdr_buf[self.rx_hdr_got..]);
                    if (n == 0) return TransportError.Closed;
                    if (n > rec.header_len - self.rx_hdr_got) return TransportError.IoError;
                    self.rx_hdr_got += n;
                }
                const hdr = rec.RecordHeader.parse(&self.rx_hdr_buf);
                if (hdr.length > self.rx_buf.len) {
                    self.rx_hdr_got = 0;
                    self.rx_payload_got = 0;
                    return TlsError.RecordOverflow;
                }
                while (self.rx_payload_got < hdr.length) {
                    const n = try transport.read(self.rx_buf[self.rx_payload_got..hdr.length]);
                    if (n == 0) return TransportError.Closed;
                    if (n > hdr.length - self.rx_payload_got) return TransportError.IoError;
                    self.rx_payload_got += n;
                }
                const hdr_bytes = self.rx_hdr_buf;
                const payload = self.rx_buf[0..hdr.length];
                self.rx_hdr_got = 0;
                self.rx_payload_got = 0;

                // RFC 8446 Sec. 5: Ignore legacy middlebox ChangeCipherSpec records during handshake.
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
                if (opened.data.len > self.hs_buf.len - self.hs_len) {
                    return TlsError.HandshakeBufferOverflow;
                }
                @memcpy(self.hs_buf[self.hs_len .. self.hs_len + opened.data.len], opened.data);
                self.hs_len += opened.data.len;
            }
        }
    };
}

test {
    _ = endurance_tests;
}

const endurance_tests = struct {
    const asn1 = @import("asn1.zig");
    const cli = @import("client.zig");
    const crypto = @import("crypto.zig");
    const res = @import("resumption.zig");
    const rsip = @import("rsip_backend.zig");
    const srv = @import("server.zig");

    const EnduranceBufCfg: cli.BufferConfig = .{
        .record_buf_size = 4357,
        .hs_buf_size = 4096,
    };

    fn buildName(buf: []u8, cn: []const u8) ![]const u8 {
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

    fn makeEdCert(
        prov: anytype,
        serial: u32,
        subject_cn: []const u8,
        issuer_cn: []const u8,
        is_ca: bool,
        client_auth: bool,
        subj_pk: [32]u8,
        issuer_sk: [32]u8,
        out: []u8,
    ) ![]u8 {
        var alg_in: [16]u8 = undefined;
        var wa = asn1.DerWriter.init(&alg_in);
        try wa.writeOid(&asn1.Oid.ed25519);
        var alg_b: [24]u8 = undefined;
        var waa = asn1.DerWriter.init(&alg_b);
        try waa.writeTlv(asn1.Tag.sequence, wa.written());
        const alg_der = waa.written();

        var tbs_in: [1024]u8 = undefined;
        var wt = asn1.DerWriter.init(&tbs_in);
        var ver_b: [8]u8 = undefined;
        var wv = asn1.DerWriter.init(&ver_b);
        try wv.writeSmallInt(2);
        try wt.writeTlv(asn1.Tag.ctx_constructed_0, wv.written());
        try wt.writeSmallInt(serial);
        try wt.writeRaw(alg_der);

        var iss_b: [192]u8 = undefined;
        try wt.writeRaw(try buildName(&iss_b, issuer_cn));
        var val_in: [48]u8 = undefined;
        var wval = asn1.DerWriter.init(&val_in);
        try wval.writeTlv(asn1.Tag.utc_time, "260101000000Z");
        try wval.writeTlv(asn1.Tag.utc_time, "271231235959Z");
        try wt.writeTlv(asn1.Tag.sequence, wval.written());
        var sub_b: [192]u8 = undefined;
        try wt.writeRaw(try buildName(&sub_b, subject_cn));

        var spki_in: [64]u8 = undefined;
        var ws = asn1.DerWriter.init(&spki_in);
        try ws.writeRaw(alg_der);
        try ws.writeBitString(&subj_pk);
        try wt.writeTlv(asn1.Tag.sequence, ws.written());

        var exts_in: [320]u8 = undefined;
        var we = asn1.DerWriter.init(&exts_in);
        {
            var bc_in: [8]u8 = undefined;
            var wbc = asn1.DerWriter.init(&bc_in);
            if (is_ca) try wbc.writeTlv(asn1.Tag.boolean, &.{0xFF});
            var bc_seq: [16]u8 = undefined;
            var wbcs = asn1.DerWriter.init(&bc_seq);
            try wbcs.writeTlv(asn1.Tag.sequence, wbc.written());
            var ext_b: [40]u8 = undefined;
            var wex = asn1.DerWriter.init(&ext_b);
            try wex.writeOid(&asn1.Oid.ext_basic_constraints);
            try wex.writeTlv(asn1.Tag.boolean, &.{0xFF});
            try wex.writeTlv(asn1.Tag.octet_string, wbcs.written());
            try we.writeTlv(asn1.Tag.sequence, wex.written());
        }
        if (!is_ca) {
            var eku_in: [24]u8 = undefined;
            var wek = asn1.DerWriter.init(&eku_in);
            try wek.writeOid(if (client_auth) &asn1.Oid.eku_client_auth else &asn1.Oid.eku_server_auth);
            var eku_seq: [32]u8 = undefined;
            var weks = asn1.DerWriter.init(&eku_seq);
            try weks.writeTlv(asn1.Tag.sequence, wek.written());
            var ext_b: [48]u8 = undefined;
            var wex = asn1.DerWriter.init(&ext_b);
            try wex.writeOid(&asn1.Oid.ext_extended_key_usage);
            try wex.writeTlv(asn1.Tag.octet_string, weks.written());
            try we.writeTlv(asn1.Tag.sequence, wex.written());

            var san_in: [96]u8 = undefined;
            var wsan = asn1.DerWriter.init(&san_in);
            try wsan.writeTlv(asn1.Tag.ctx_primitive_2, subject_cn);
            var san_seq: [112]u8 = undefined;
            var wsans = asn1.DerWriter.init(&san_seq);
            try wsans.writeTlv(asn1.Tag.sequence, wsan.written());
            var ext_s: [128]u8 = undefined;
            var wexs = asn1.DerWriter.init(&ext_s);
            try wexs.writeOid(&asn1.Oid.ext_subject_alt_name);
            try wexs.writeTlv(asn1.Tag.octet_string, wsans.written());
            try we.writeTlv(asn1.Tag.sequence, wexs.written());
        }
        var exts_seq: [352]u8 = undefined;
        var wes = asn1.DerWriter.init(&exts_seq);
        try wes.writeTlv(asn1.Tag.sequence, we.written());
        try wt.writeTlv(asn1.Tag.ctx_constructed_3, wes.written());

        var tbs_tlv: [1100]u8 = undefined;
        var wtbs = asn1.DerWriter.init(&tbs_tlv);
        try wtbs.writeTlv(asn1.Tag.sequence, wt.written());
        const tbs_bytes = wtbs.written();

        var sig: [64]u8 = undefined;
        try prov.ed25519Sign(issuer_sk, tbs_bytes, &sig);

        var cert_in: [1300]u8 = undefined;
        var wc = asn1.DerWriter.init(&cert_in);
        try wc.writeRaw(tbs_bytes);
        try wc.writeRaw(alg_der);
        try wc.writeBitString(&sig);

        var wout = asn1.DerWriter.init(out);
        try wout.writeTlv(asn1.Tag.sequence, wc.written());
        return out[0..wout.pos];
    }

    test "RA8FW-1726: 1,000-session SW-emulated TLS 1.3 endurance (suites, mTLS, resumption, HRR, KeyUpdate, RSIP hooks)" {
        const HwSim = struct {
            var trng_state: u64 = 0x9E37_79B9_7F4A_7C15;

            fn getBackend(op: u8) u8 {
                return if (op == 0 or op == 1) @backingInt(crypto.BackendKind.hardware) else @backingInt(crypto.BackendKind.software);
            }
            fn trngRead(buf: ?[*]u8, len: u32) u16 {
                const p = buf orelse return rsip.RsipErr.null_ptr;
                for (0..len) |i| {
                    trng_state ^= trng_state << 13;
                    trng_state ^= trng_state >> 7;
                    trng_state ^= trng_state << 17;
                    p[i] = @truncate(trng_state);
                }
                return rsip.RsipErr.ok;
            }
            fn sha256(msg: ?[*]const u8, msg_len: u32, digest: ?[*]u8) u16 {
                const slice: []const u8 = if (msg_len == 0) "" else msg.?[0..msg_len];
                std.crypto.hash.sha2.Sha256.hash(slice, digest.?[0..32], .{});
                return rsip.RsipErr.ok;
            }
        };

        var c_rng = crypto.DeterministicRng.init(@splat(0xE1));
        var s_rng = crypto.DeterministicRng.init(@splat(0xE2));
        var c_prov = rsip.RsipHybridProvider.init(.{
            .get_backend = &HwSim.getBackend,
            .trng_read = &HwSim.trngRead,
            .sha256 = &HwSim.sha256,
        }, &c_rng, .{ .allow_software_fallback = true });
        var s_prov = crypto.SoftwareProvider.init(&s_rng);
        const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);

        var ca_sk: [32]u8 = undefined;
        var ca_pk: [32]u8 = undefined;
        var srv_sk: [32]u8 = undefined;
        var srv_pk: [32]u8 = undefined;
        var cli_sk: [32]u8 = undefined;
        var cli_pk: [32]u8 = undefined;
        try s_prov.ed25519Keypair(&ca_sk, &ca_pk);
        try s_prov.ed25519Keypair(&srv_sk, &srv_pk);
        try s_prov.ed25519Keypair(&cli_sk, &cli_pk);

        var ca_b: [1280]u8 = undefined;
        var srv_b: [1280]u8 = undefined;
        var cli_b: [1280]u8 = undefined;
        const ca_der = try makeEdCert(&s_prov, 1, "Endurance Root CA", "Endurance Root CA", true, false, ca_pk, ca_sk, &ca_b);
        const srv_der = try makeEdCert(&s_prov, 2, "endurance.example.com", "Endurance Root CA", false, false, srv_pk, ca_sk, &srv_b);
        const cli_der = try makeEdCert(&s_prov, 3, "ra8d2-endurance.example.com", "Endurance Root CA", false, true, cli_pk, ca_sk, &cli_b);

        var store: verify.TrustStore = .{};
        try store.addDer(ca_der);
        var vault: rsip.KeyVault = .{};
        defer vault.zeroizeAll();
        const cli_handle = try vault.importKey(.ed25519_seed, rsip.KeyVault.Usage.sign, &cli_sk);

        var cache: res.SessionCache = .{};
        defer cache.zeroizeAll();

        const srv_chain = [_][]const u8{srv_der};
        const cli_chain = [_][]const u8{cli_der};
        const suites = [_]ks.CipherSuite{
            .tls_aes_128_gcm_sha256,
            .tls_chacha20_poly1305_sha256,
            .tls_aes_256_gcm_sha384,
        };

        var pipe: srv.LoopbackPipe(16384) = .{};
        var cached_tickets: [3]?res.SessionTicket = .{ null, null, null };
        defer for (&cached_tickets) |*slot| {
            if (slot.*) |*t| t.zeroize();
        };

        var resumed_count: usize = 0;
        var mtls_count: usize = 0;
        var hrr_count: usize = 0;
        var keyupdate_count: usize = 0;

        const total_sessions: usize = 1000;
        for (0..total_sessions) |i| {
            pipe = .{};
            const suite_idx = i % suites.len;
            const suite = suites[suite_idx];
            const use_p256 = (i % 10) == 1;
            const do_mtls = (i % 20) == 2;
            const do_hrr = (i % 50) == 3;
            const do_key_update = (i % 25) == 4;
            const try_resume = (!do_mtls and !do_hrr and cached_tickets[suite_idx] != null and (i % 4) == 0);

            var client = cli.TlsClient(rsip.RsipHybridProvider, EnduranceBufCfg).init(&c_prov, .{
                .server_name = "endurance.example.com",
                .verify_mode = .required,
                .trust_store = &store,
                .now_unix = now + @as(i64, @intCast(i)),
                .preferred_group = if (use_p256) .secp256r1 else .x25519,
                .alpn_protocols = &.{ "h2", "http/1.1" },
                .client_auth = if (do_mtls) .{
                    .cert_chain_ders = &cli_chain,
                    .signer = .{ .key_vault = .{ .vault = &vault, .handle = cli_handle, .scheme = .ed25519 } },
                } else null,
                .resumption_ticket = if (try_resume) &cached_tickets[suite_idx].? else null,
            });
            defer client.deinit();

            var server = srv.TlsServer(crypto.SoftwareProvider, EnduranceBufCfg).init(&s_prov, .{
                .cert_chain_ders = &srv_chain,
                .signer = .{ .ed25519 = srv_sk },
                .preferred_suite = suite,
                .alpn_protocols = &.{"h2"},
                .client_auth_trust_store = if (do_mtls) &store else null,
                .require_client_cert = do_mtls,
                .now_unix = now + @as(i64, @intCast(i)),
                .session_cache = &cache,
                .require_group = if (do_hrr) .secp256r1 else null,
                .hrr_cookie = if (do_hrr) "endurance-ck" else null,
            });
            defer server.deinit();

            try client.startHandshake(pipe.clientTransport());
            if (do_hrr) {
                try server.sendHelloRetry(pipe.serverTransport());
                try client.processHelloRetry(pipe.clientTransport());
                hrr_count += 1;
            }
            try server.acceptClientHello(pipe.serverTransport());
            try client.completeHandshake(pipe.clientTransport());
            try server.finishHandshake(pipe.serverTransport());

            if (client.isResumed()) resumed_count += 1;
            if (server.client_cert_verified) mtls_count += 1;
            try std.testing.expectEqualStrings("h2", client.negotiatedAlpn().?);

            var msg: [24]u8 = undefined;
            const msg_slice = std.fmt.bufPrint(&msg, "session-{d:0>4}", .{i}) catch unreachable;
            _ = try client.send(pipe.clientTransport(), msg_slice);

            var s_rx: [32]u8 = undefined;
            const sn = try server.recv(pipe.serverTransport(), &s_rx);
            try std.testing.expectEqualStrings(msg_slice, s_rx[0..sn]);

            if (do_key_update) {
                try client.initiateKeyUpdate(pipe.clientTransport(), true);
                _ = try client.send(pipe.clientTransport(), "ku-ok");
                const kn = try server.recv(pipe.serverTransport(), &s_rx);
                try std.testing.expectEqualStrings("ku-ok", s_rx[0..kn]);
                keyupdate_count += 1;
            }

            _ = try server.send(pipe.serverTransport(), msg_slice);
            var c_rx: [32]u8 = undefined;
            const cn = try client.recv(pipe.clientTransport(), &c_rx);
            try std.testing.expectEqualStrings(msg_slice, c_rx[0..cn]);

            if (client.lastSessionTicket()) |t| {
                if (cached_tickets[suite_idx]) |*prev| prev.zeroize();
                cached_tickets[suite_idx] = t.*;
            }

            try client.close(pipe.clientTransport());
            try std.testing.expectEqual(@as(usize, 0), try server.recv(pipe.serverTransport(), &s_rx));
        }

        try std.testing.expect(resumed_count >= 100);
        try std.testing.expectEqual(@as(usize, 50), mtls_count);
        try std.testing.expectEqual(@as(usize, 20), hrr_count);
        try std.testing.expectEqual(@as(usize, 40), keyupdate_count);
        try std.testing.expect(c_prov.stats.hw_trng_calls >= 2000);
        try std.testing.expect(c_prov.stats.hw_sha256_calls >= 1000);
    }

    test "TlsClient.initInPlace matches init() from dirty storage and handshakes with TlsServer.initInPlace" {
        const SmallCfg: cli.BufferConfig = .{ .record_buf_size = 2048, .hs_buf_size = 2048 };
        const Client = cli.TlsClient(crypto.SoftwareProvider, SmallCfg);
        const Server = srv.TlsServer(crypto.SoftwareProvider, SmallCfg);

        var c_rng = crypto.DeterministicRng.init(@splat(0x19));
        var c_prov = crypto.SoftwareProvider.init(&c_rng);
        var s_rng = crypto.DeterministicRng.init(@splat(0x2A));
        var s_prov = crypto.SoftwareProvider.init(&s_rng);

        var ca_sk: [32]u8 = undefined;
        var ca_pk: [32]u8 = undefined;
        try s_prov.ed25519Keypair(&ca_sk, &ca_pk);
        var srv_sk: [32]u8 = undefined;
        var srv_pk: [32]u8 = undefined;
        try s_prov.ed25519Keypair(&srv_sk, &srv_pk);

        var ca_b: [1280]u8 = undefined;
        var srv_b: [1280]u8 = undefined;
        const ca_der = try makeEdCert(&s_prov, 10, "InPlace CA", "InPlace CA", true, false, ca_pk, ca_sk, &ca_b);
        const srv_der = try makeEdCert(&s_prov, 11, "inplace.local", "InPlace CA", false, false, srv_pk, ca_sk, &srv_b);

        var store: verify.TrustStore = .{};
        try store.addDer(ca_der);
        const now = try asn1.civilToUnix(2026, 6, 15, 0, 0, 0);

        const cfg: cli.ClientConfig = .{
            .server_name = "inplace.local",
            .verify_mode = .required,
            .trust_store = &store,
            .now_unix = now,
            .alpn_protocols = &.{"h2"},
        };

        var in_place: Client = undefined;
        @memset(std.mem.asBytes(&in_place), 0xA5);
        in_place.initInPlace(&c_prov, cfg);
        defer in_place.deinit();

        var by_val = Client.init(&c_prov, cfg);
        defer by_val.deinit();

        try std.testing.expectEqual(by_val.provider, in_place.provider);
        try std.testing.expectEqualStrings(by_val.cfg.server_name.?, in_place.cfg.server_name.?);
        try std.testing.expectEqual(by_val.cfg.verify_mode, in_place.cfg.verify_mode);
        try std.testing.expectEqual(by_val.cfg.trust_store, in_place.cfg.trust_store);
        try std.testing.expectEqual(by_val.cfg.now_unix, in_place.cfg.now_unix);
        try std.testing.expectEqual(by_val.state, in_place.state);
        try std.testing.expectEqual(by_val.suite, in_place.suite);
        try std.testing.expectEqual(by_val.selected_group, in_place.selected_group);
        try std.testing.expect(in_place.key_schedule == null);
        try std.testing.expect(by_val.key_schedule == null);

        var d_a: [c.Hasher.max_digest_len]u8 = undefined;
        var d_b: [c.Hasher.max_digest_len]u8 = undefined;
        try std.testing.expectEqualSlices(u8, by_val.transcript.peekDigest(&d_a), in_place.transcript.peekDigest(&d_b));
        try std.testing.expectEqualSlices(u8, by_val.ch_t256.peekDigest(&d_a), in_place.ch_t256.peekDigest(&d_b));
        try std.testing.expectEqualSlices(u8, by_val.ch_t384.peekDigest(&d_a), in_place.ch_t384.peekDigest(&d_b));

        try std.testing.expectEqual(by_val.read_cipher, in_place.read_cipher);
        try std.testing.expectEqual(by_val.write_cipher, in_place.write_cipher);
        try std.testing.expectEqualSlices(u8, &by_val.x25519_sk, &in_place.x25519_sk);
        try std.testing.expectEqualSlices(u8, &by_val.x25519_pk, &in_place.x25519_pk);
        try std.testing.expectEqualSlices(u8, &by_val.p256_sk, &in_place.p256_sk);
        try std.testing.expectEqualSlices(u8, &by_val.p256_pk, &in_place.p256_pk);
        try std.testing.expectEqualSlices(u8, &by_val.client_random, &in_place.client_random);
        try std.testing.expectEqualSlices(u8, &by_val.legacy_session_id, &in_place.legacy_session_id);
        try std.testing.expectEqual(by_val.active_group, in_place.active_group);
        try std.testing.expectEqual(by_val.received_hrr, in_place.received_hrr);
        try std.testing.expectEqualSlices(u8, &by_val.negotiated_alpn_buf, &in_place.negotiated_alpn_buf);
        try std.testing.expectEqual(by_val.negotiated_alpn_len, in_place.negotiated_alpn_len);
        try std.testing.expectEqual(by_val.offered_psk, in_place.offered_psk);
        try std.testing.expectEqual(by_val.resumed, in_place.resumed);
        try std.testing.expectEqual(by_val.resumption_master_secret, in_place.resumption_master_secret);
        try std.testing.expect(in_place.received_ticket == null);
        try std.testing.expect(in_place.server_pubkey == null);
        try std.testing.expectEqual(by_val.cert_verified, in_place.cert_verified);
        try std.testing.expectEqual(by_val.server_requested_client_cert, in_place.server_requested_client_cert);
        try std.testing.expectEqual(by_val.sent_client_cert, in_place.sent_client_cert);
        try std.testing.expectEqual(by_val.leaf_der_len, in_place.leaf_der_len);
        try std.testing.expectEqual(by_val.last_alert, in_place.last_alert);
        try std.testing.expectEqual(by_val.hs_len, in_place.hs_len);
        try std.testing.expectEqual(by_val.app_start, in_place.app_start);
        try std.testing.expectEqual(by_val.app_end, in_place.app_end);

        // End-to-end TLS 1.3 handshake + application data exchange using initInPlace on both peers.
        var server: Server = undefined;
        @memset(std.mem.asBytes(&server), 0x5A);
        server.initInPlace(&s_prov, .{
            .cert_chain_ders = &.{srv_der},
            .signer = .{ .ed25519 = srv_sk },
            .alpn_protocols = &.{"h2"},
        });
        defer server.deinit();

        var pipe: srv.LoopbackPipe(8192) = .{};
        try in_place.startHandshake(pipe.clientTransport());
        try server.acceptClientHello(pipe.serverTransport());
        try in_place.completeHandshake(pipe.clientTransport());
        try server.finishHandshake(pipe.serverTransport());

        try std.testing.expect(in_place.isConnected());
        try std.testing.expect(in_place.cert_verified);
        try std.testing.expectEqualStrings("h2", in_place.negotiatedAlpn().?);
        try std.testing.expectEqualStrings("inplace.local", server.sni().?);

        _ = try in_place.send(pipe.clientTransport(), "ping-inplace");
        var rx: [32]u8 = undefined;
        const n = try server.recv(pipe.serverTransport(), &rx);
        try std.testing.expectEqualStrings("ping-inplace", rx[0..n]);
    }
};
