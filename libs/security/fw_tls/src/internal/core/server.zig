//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding bounded-buffer RFC 8446 TLS 1.3 Server + in-memory LoopbackPipe
//! for deterministic host/embedded client<->server handshake and fault-injection tests.

const std = @import("std");
const c = @import("crypto.zig");
const cli = @import("client.zig");
const hs = @import("handshake.zig");
const ks = @import("key_schedule.zig");
const mtls = @import("mtls.zig");
const rec = @import("record.zig");
const resumption = @import("resumption.zig");
const x509 = @import("x509.zig");
const verify = @import("x509_verify.zig");

pub const ServerSigner = union(enum) {
    ed25519: [32]u8,
    ecdsa_p256: [32]u8,
};

pub const FaultInjection = struct {
    corrupt_server_finished: bool = false,
    corrupt_cert_verify: bool = false,
    corrupt_record_tag: bool = false,
    downgrade_version_12: bool = false,
    send_hrr_magic: bool = false,
    emit_middlebox_ccs: bool = true,
    emit_new_session_ticket: bool = false,
    coalesce_flight: bool = true,
};

pub const ServerConfig = struct {
    cert_chain_ders: []const []const u8,
    signer: ServerSigner,
    preferred_suite: ?ks.CipherSuite = null,
    client_auth_trust_store: ?*const verify.TrustStore = null,
    require_client_cert: bool = false,
    client_auth_hostname: ?[]const u8 = null,
    now_unix: i64 = 0,
    cert_request_context: []const u8 = &.{},
    client_sig_algs: []const hs.SignatureScheme = &.{ .ed25519, .ecdsa_secp256r1_sha256 },
    alpn_protocols: []const []const u8 = &.{},
    require_alpn: bool = false,
    session_cache: ?*resumption.SessionCache = null,
    ticket_lifetime: u32 = 3600,
    require_group: ?hs.NamedGroup = null,
    hrr_cookie: ?[]const u8 = null,
    faults: FaultInjection = .{},
};

/// Fixed-capacity in-memory duplex byte pipe (zero heap allocation) for deterministic tests.
pub fn LoopbackPipe(comptime cap: usize) type {
    return struct {
        const Self = @This();

        const Half = struct {
            buf: [cap]u8 = undefined,
            r: usize = 0,
            w: usize = 0,
            closed: bool = false,

            fn write(self: *Half, data: []const u8) cli.TransportError!usize {
                if (self.closed) return cli.TransportError.Closed;
                if (data.len > cap - self.w) {
                    // Compact consumed prefix before reporting full.
                    const rem = self.w - self.r;
                    if (self.r > 0) {
                        std.mem.copyForwards(u8, self.buf[0..rem], self.buf[self.r..self.w]);
                        self.r = 0;
                        self.w = rem;
                    }
                }
                const space = cap - self.w;
                if (space == 0) return cli.TransportError.WouldBlock;
                const n = @min(space, data.len);
                @memcpy(self.buf[self.w .. self.w + n], data[0..n]);
                self.w += n;
                return n;
            }

            fn read(self: *Half, out: []u8) cli.TransportError!usize {
                const avail = self.w - self.r;
                if (avail == 0) {
                    return if (self.closed) 0 else cli.TransportError.WouldBlock;
                }
                const n = @min(avail, out.len);
                @memcpy(out[0..n], self.buf[self.r .. self.r + n]);
                self.r += n;
                if (self.r == self.w) {
                    self.r = 0;
                    self.w = 0;
                }
                return n;
            }
        };

        c2s: Half = .{},
        s2c: Half = .{},

        pub fn clientTransport(self: *Self) cli.Transport {
            return .{ .ctx = self, .read_fn = clientRead, .write_fn = clientWrite };
        }

        pub fn serverTransport(self: *Self) cli.Transport {
            return .{ .ctx = self, .read_fn = serverRead, .write_fn = serverWrite };
        }

        fn clientRead(ctx: *anyopaque, out: []u8) cli.TransportError!usize {
            const self: *Self = @ptrCast(@alignCast(ctx));
            return self.s2c.read(out);
        }
        fn clientWrite(ctx: *anyopaque, data: []const u8) cli.TransportError!usize {
            const self: *Self = @ptrCast(@alignCast(ctx));
            return self.c2s.write(data);
        }
        fn serverRead(ctx: *anyopaque, out: []u8) cli.TransportError!usize {
            const self: *Self = @ptrCast(@alignCast(ctx));
            return self.c2s.read(out);
        }
        fn serverWrite(ctx: *anyopaque, data: []const u8) cli.TransportError!usize {
            const self: *Self = @ptrCast(@alignCast(ctx));
            return self.s2c.write(data);
        }
    };
}

/// Freestanding RFC 8446 TLS 1.3 Server with step-wise methods (`acceptFlight1` + `finishHandshake`)
/// so single-threaded tests can interleave client and server cleanly without OS threads!
pub fn TlsServer(comptime Crypto: type, comptime buf_cfg: cli.BufferConfig) type {
    comptime c.assertCryptoProvider(Crypto);

    return struct {
        const Self = @This();

        provider: *Crypto,
        cfg: ServerConfig,
        suite: ?ks.CipherSuite = null,
        key_schedule: ?ks.KeySchedule = null,
        transcript: c.Hasher = c.Hasher.init(.sha256),
        read_cipher: rec.RecordCipher = .{},
        write_cipher: rec.RecordCipher = .{},
        client_sni: [256]u8 = @splat(0),
        client_sni_len: usize = 0,
        negotiated_alpn_buf: [resumption.max_alpn_len]u8 = @splat(0),
        negotiated_alpn_len: usize = 0,
        resumed: bool = false,
        sent_hrr: bool = false,
        resumption_master_secret: ks.Secret = .{},
        requested_client_cert: bool = false,
        client_cert_verified: bool = false,
        client_pubkey: ?x509.PublicKey = null,
        connected: bool = false,

        tx_buf: [buf_cfg.record_buf_size]u8 = undefined,
        rx_buf: [buf_cfg.record_buf_size]u8 = undefined,
        plain_buf: [buf_cfg.record_buf_size]u8 = undefined,
        hs_buf: [buf_cfg.hs_buf_size]u8 = undefined,
        hs_len: usize = 0,
        app_start: usize = 0,
        app_end: usize = 0,

        /// Initializes a `TlsServer` directly in place without staging an ~18.5 KiB
        /// struct temporary on the caller's stack (critical for RTOS threads).
        pub fn initInPlace(self: *Self, provider: *Crypto, cfg: ServerConfig) void {
            comptime std.debug.assert(@typeInfo(Self).@"struct".field_names.len == 25);
            self.provider = provider;
            self.cfg = cfg;
            self.suite = null;
            self.key_schedule = null;
            self.transcript = c.Hasher.init(.sha256);
            self.read_cipher = .{};
            self.write_cipher = .{};
            @memset(&self.client_sni, 0);
            self.client_sni_len = 0;
            @memset(&self.negotiated_alpn_buf, 0);
            self.negotiated_alpn_len = 0;
            self.resumed = false;
            self.sent_hrr = false;
            self.resumption_master_secret = .{};
            self.requested_client_cert = false;
            self.client_cert_verified = false;
            self.client_pubkey = null;
            self.connected = false;
            self.tx_buf = undefined;
            self.rx_buf = undefined;
            self.plain_buf = undefined;
            self.hs_buf = undefined;
            self.hs_len = 0;
            self.app_start = 0;
            self.app_end = 0;
        }

        pub fn init(provider: *Crypto, cfg: ServerConfig) Self {
            var self: Self = undefined;
            self.initInPlace(provider, cfg);
            return self;
        }

        pub fn deinit(self: *Self) void {
            if (self.key_schedule) |*k| k.zeroize();
            self.resumption_master_secret.zeroize();
            self.read_cipher.reset();
            self.write_cipher.reset();
            c.secureZero(&self.plain_buf);
            c.secureZero(&self.hs_buf);
            self.connected = false;
        }

        pub fn sni(self: *const Self) ?[]const u8 {
            if (self.client_sni_len == 0) return null;
            return self.client_sni[0..self.client_sni_len];
        }

        pub fn negotiatedAlpn(self: *const Self) ?[]const u8 {
            if (self.negotiated_alpn_len == 0) return null;
            return self.negotiated_alpn_buf[0..self.negotiated_alpn_len];
        }

        pub fn isResumed(self: *const Self) bool {
            return self.resumed;
        }

        fn readPlaintextClientHello(self: *Self, transport: cli.Transport, out: []u8) cli.TlsError![]u8 {
            while (true) {
                if (self.hs_len >= 4) {
                    const body_len: usize = (@as(usize, self.hs_buf[1]) << 16) |
                        (@as(usize, self.hs_buf[2]) << 8) |
                        @as(usize, self.hs_buf[3]);
                    const total = 4 + body_len;
                    if (total > self.hs_buf.len or total > out.len) return cli.TlsError.HandshakeBufferOverflow;
                    if (self.hs_len >= total) {
                        @memcpy(out[0..total], self.hs_buf[0..total]);
                        const rem = self.hs_len - total;
                        if (rem > 0) std.mem.copyForwards(u8, self.hs_buf[0..rem], self.hs_buf[total..self.hs_len]);
                        self.hs_len = rem;
                        return out[0..total];
                    }
                }
                var hdr_bytes: [rec.header_len]u8 = undefined;
                try transport.readExact(&hdr_bytes);
                const hdr = rec.RecordHeader.parse(&hdr_bytes);
                if (hdr.length > self.rx_buf.len) return cli.TlsError.RecordOverflow;
                const payload = self.rx_buf[0..hdr.length];
                try transport.readExact(payload);
                if (hdr.content_type == .change_cipher_spec) {
                    if (payload.len != 1 or payload[0] != 1) return cli.TlsError.UnexpectedMessage;
                    continue;
                }
                if (hdr.content_type != .handshake or payload.len == 0) return cli.TlsError.UnexpectedMessage;
                if (payload.len > self.hs_buf.len - self.hs_len) return cli.TlsError.HandshakeBufferOverflow;
                @memcpy(self.hs_buf[self.hs_len .. self.hs_len + payload.len], payload);
                self.hs_len += payload.len;
            }
        }

        fn selectSuite(self: *const Self, ch: hs.ParsedClientHello) ks.CipherSuite {
            var chosen = ch.cipher_suites[0];
            if (self.cfg.preferred_suite) |pref| {
                for (ch.cipher_suites[0..ch.cipher_suite_count]) |cs| {
                    if (cs == pref) chosen = pref;
                }
            }
            return chosen;
        }

        /// Step-wise HRR helper: reads ClientHello1, replaces transcript with synthetic `message_hash || HRR`,
        /// and sends RFC 8446 §4.1.4 HelloRetryRequest (with `require_group` and optional `hrr_cookie`).
        pub fn sendHelloRetry(self: *Self, transport: cli.Transport) cli.TlsError!void {
            const ch_buf = self.tx_buf[0..@min(buf_cfg.hs_buf_size, self.tx_buf.len)];
            const ch_msg = try self.readPlaintextClientHello(transport, ch_buf);
            if (ch_msg[0] != @backingInt(hs.HandshakeType.client_hello)) return cli.TlsError.UnexpectedMessage;
            const ch = try hs.parseClientHello(ch_msg[4..]);
            if (!ch.supports_tls13 or ch.cipher_suite_count == 0) return cli.TlsError.UnsupportedVersion;

            const chosen_suite = self.selectSuite(ch);
            const target_group = self.cfg.require_group orelse .secp256r1;
            var hrr_buf: [256]u8 = undefined;
            var sess_id_copy: [32]u8 = undefined;
            const sess_id_len = @min(ch.legacy_session_id.len, sess_id_copy.len);
            @memcpy(sess_id_copy[0..sess_id_len], ch.legacy_session_id[0..sess_id_len]);
            const hrr_msg = try hs.buildHelloRetryRequest(
                sess_id_copy[0..sess_id_len],
                chosen_suite,
                target_group,
                self.cfg.hrr_cookie,
                &hrr_buf,
            );

            var ch1_h = c.Hasher.init(chosen_suite.hashAlg());
            ch1_h.update(ch_msg);
            var d_buf: [c.Hasher.max_digest_len]u8 = undefined;
            const ch1_digest = ch1_h.peekDigest(&d_buf);
            self.transcript = ks.initHrrTranscript(chosen_suite.hashAlg(), ch1_digest, hrr_msg);
            self.suite = chosen_suite;
            self.sent_hrr = true;

            const hrr_rec = try rec.writePlaintextRecord(.handshake, rec.legacy_version_12, hrr_msg, &self.tx_buf);
            try transport.writeAll(hrr_rec);
            if (self.cfg.faults.emit_middlebox_ccs) {
                const ccs = try rec.writePlaintextRecord(.change_cipher_spec, rec.legacy_version_12, &.{0x01}, &self.tx_buf);
                try transport.writeAll(ccs);
            }
        }

        /// Reads ClientHello (or ClientHello2 after `sendHelloRetry`) and sends ServerHello .. Server Finished flight.
        pub fn acceptClientHello(self: *Self, transport: cli.Transport) cli.TlsError!void {
            // Fail closed: requiring a client certificate without a trust store is invalid.
            if (self.cfg.require_client_cert and self.cfg.client_auth_trust_store == null) {
                return cli.TlsError.MissingTrustStore;
            }
            const ch_buf = self.tx_buf[0..@min(buf_cfg.hs_buf_size, self.tx_buf.len)];
            const ch_msg = try self.readPlaintextClientHello(transport, ch_buf);
            if (ch_msg[0] != @backingInt(hs.HandshakeType.client_hello)) {
                return cli.TlsError.UnexpectedMessage;
            }
            const ch = try hs.parseClientHello(ch_msg[4..]);
            if (!ch.supports_tls13 or ch.cipher_suite_count == 0 or ch.key_share_count == 0) {
                return cli.TlsError.UnsupportedVersion;
            }
            if (self.sent_hrr) {
                if (self.cfg.hrr_cookie) |expected_ck| {
                    const got_ck = ch.cookie orelse return cli.TlsError.MissingExtension;
                    if (!c.constantTimeEql(expected_ck, got_ck)) return cli.TlsError.IllegalParameter;
                }
            }
            if (ch.server_name) |name| {
                const n = @min(name.len, self.client_sni.len);
                @memcpy(self.client_sni[0..n], name[0..n]);
                self.client_sni_len = n;
            }

            // Negotiate ALPN (RFC 7301): server preference order.
            self.negotiated_alpn_len = 0;
            if (self.cfg.alpn_protocols.len > 0 and ch.alpn_count > 0) {
                outer: for (self.cfg.alpn_protocols) |sp| {
                    for (ch.alpn_protocols[0..ch.alpn_count]) |cp| {
                        if (std.mem.eql(u8, sp, cp) and sp.len <= self.negotiated_alpn_buf.len) {
                            @memcpy(self.negotiated_alpn_buf[0..sp.len], sp);
                            self.negotiated_alpn_len = sp.len;
                            break :outer;
                        }
                    }
                }
            }
            if (self.cfg.require_alpn and self.negotiated_alpn_len == 0) {
                return cli.TlsError.IllegalParameter;
            }

            // Pick cipher suite (or reuse HRR suite).
            var chosen_suite = if (self.sent_hrr) (self.suite orelse return cli.TlsError.InvalidState) else self.selectSuite(ch);

            // Check optional PSK resumption ticket + verify RFC 8446 §4.2.11.2 binder in constant time.
            var resumed_psk: ?ks.Secret = null;
            self.resumed = false;
            if (self.cfg.session_cache) |cache| {
                if (ch.psk_dhe_ke) if (ch.psk_identity) |psk_id| if (ch.psk_binder) |psk_binder| {
                    if (cache.lookup(psk_id, self.cfg.now_unix)) |entry| {
                        var suite_offered = false;
                        for (ch.cipher_suites[0..ch.cipher_suite_count]) |cs| {
                            if (cs == entry.suite) suite_offered = true;
                        }
                        if (suite_offered and (!self.sent_hrr or entry.suite == chosen_suite)) {
                            const alg = entry.suite.hashAlg();
                            var psk_ks = try ks.KeySchedule.initWithPsk(self.provider, entry.suite, entry.psk.slice());
                            defer psk_ks.zeroize();
                            var bh = if (self.sent_hrr) self.transcript else c.Hasher.init(alg);
                            if (ch_msg.len >= 4 and ch.psk_binders_body_offset <= ch_msg.len - 4) {
                                const trunc_end = 4 + ch.psk_binders_body_offset;
                                bh.update(ch_msg[0..trunc_end]);
                                var th_b: [c.Hasher.max_digest_len]u8 = undefined;
                                var expected_b: ks.Secret = .{};
                                defer expected_b.zeroize();
                                try ks.computePskBinder(self.provider, alg, &psk_ks.early_secret, false, bh.peekDigest(&th_b), &expected_b);
                                if (c.constantTimeEql(expected_b.slice(), psk_binder)) {
                                    chosen_suite = entry.suite;
                                    resumed_psk = entry.psk;
                                    self.resumed = true;
                                }
                            }
                        }
                    }
                };
            }

            self.suite = chosen_suite;
            if (!self.sent_hrr) {
                self.transcript = c.Hasher.init(chosen_suite.hashAlg());
            }
            self.transcript.update(ch_msg);

            // Pick matching key share and compute ECDHE.
            var client_share = ch.key_shares[0];
            if (self.cfg.require_group) |req_g| {
                var found = false;
                for (ch.key_shares[0..ch.key_share_count]) |ks_entry| {
                    if (ks_entry.group == req_g) {
                        client_share = ks_entry;
                        found = true;
                        break;
                    }
                }
                if (!found) return cli.TlsError.KeyShareMismatch;
            }
            var server_pub_buf: [65]u8 = undefined;
            var server_pub: []const u8 = undefined;
            var shared_secret: [32]u8 = undefined;
            defer c.secureZero(&shared_secret);

            switch (client_share.group) {
                .x25519 => {
                    if (client_share.key_exchange.len != 32) return cli.TlsError.IllegalParameter;
                    var sk: [32]u8 = undefined;
                    defer c.secureZero(&sk);
                    var pk: [32]u8 = undefined;
                    try self.provider.x25519Keypair(&sk, &pk);
                    try self.provider.x25519Shared(sk, client_share.key_exchange[0..32].*, &shared_secret);
                    @memcpy(server_pub_buf[0..32], &pk);
                    server_pub = server_pub_buf[0..32];
                },
                .secp256r1 => {
                    var sk: [32]u8 = undefined;
                    defer c.secureZero(&sk);
                    var pk: [65]u8 = undefined;
                    try self.provider.p256Keypair(&sk, &pk);
                    try self.provider.p256Ecdh(sk, client_share.key_exchange, &shared_secret);
                    server_pub_buf = pk;
                    server_pub = &server_pub_buf;
                },
                else => return cli.TlsError.UnsupportedGroup,
            }

            var server_random: [32]u8 = undefined;
            if (self.cfg.faults.send_hrr_magic) {
                server_random = hs.hello_retry_request_random;
            } else {
                try self.provider.fillRandom(&server_random);
            }

            var sess_id_copy: [32]u8 = undefined;
            const sess_id_len = @min(ch.legacy_session_id.len, sess_id_copy.len);
            @memcpy(sess_id_copy[0..sess_id_len], ch.legacy_session_id[0..sess_id_len]);
            var sh_buf: [256]u8 = undefined;
            const sh_msg = try hs.buildServerHello(.{
                .random = server_random,
                .legacy_session_id_echo = sess_id_copy[0..sess_id_len],
                .cipher_suite = chosen_suite,
                .key_share = .{ .group = client_share.group, .key_exchange = server_pub },
                .selected_version = if (self.cfg.faults.downgrade_version_12) hs.tls_version_12 else hs.tls_version_13,
                .selected_psk_identity = if (self.resumed) 0 else null,
            }, &sh_buf);
            self.transcript.update(sh_msg);

            const sh_rec = try rec.writePlaintextRecord(.handshake, rec.legacy_version_12, sh_msg, &self.tx_buf);
            try transport.writeAll(sh_rec);

            if (self.cfg.faults.emit_middlebox_ccs and !self.sent_hrr) {
                const ccs = try rec.writePlaintextRecord(.change_cipher_spec, rec.legacy_version_12, &.{0x01}, &self.tx_buf);
                try transport.writeAll(ccs);
            }

            // Key schedule -> handshake traffic keys
            var sched = if (resumed_psk) |*psk|
                try ks.KeySchedule.initWithPsk(self.provider, chosen_suite, psk.slice())
            else
                try ks.KeySchedule.init(self.provider, chosen_suite);
            if (resumed_psk) |*psk| psk.zeroize();
            errdefer sched.zeroize();
            try sched.advanceToHandshake(self.provider, &shared_secret);
            var th_buf: [c.Hasher.max_digest_len]u8 = undefined;
            try sched.deriveHandshakeTrafficSecrets(self.provider, self.transcript.peekDigest(&th_buf));
            self.key_schedule = sched;
            const ks_ptr = if (self.key_schedule) |*s| s else return cli.TlsError.InvalidState;

            self.write_cipher.setKeys(try ks.deriveTrafficKeys(self.provider, chosen_suite, &ks_ptr.server_handshake_secret));
            self.read_cipher.setKeys(try ks.deriveTrafficKeys(self.provider, chosen_suite, &ks_ptr.client_handshake_secret));

            // EncryptedExtensions (+ ALPN if negotiated)
            const flight = self.plain_buf[0..@min(buf_cfg.hs_buf_size, self.plain_buf.len)];
            var flen: usize = 0;

            const ee_msg = try hs.buildEncryptedExtensionsWithAlpn(self.negotiatedAlpn(), flight[flen..]);
            self.transcript.update(ee_msg);
            if (!self.cfg.faults.coalesce_flight) {
                try self.sendSealed(transport, .handshake, ee_msg);
            } else {
                flen += ee_msg.len;
            }

            self.requested_client_cert = (!self.resumed) and (self.cfg.require_client_cert or (self.cfg.client_auth_trust_store != null));
            self.client_cert_verified = false;
            self.client_pubkey = null;

            if (!self.resumed) {
                if (self.requested_client_cert) {
                    const cr_msg = try hs.buildCertificateRequest(
                        self.cfg.cert_request_context,
                        self.cfg.client_sig_algs,
                        flight[flen..],
                    );
                    self.transcript.update(cr_msg);
                    if (!self.cfg.faults.coalesce_flight) {
                        try self.sendSealed(transport, .handshake, cr_msg);
                    } else {
                        flen += cr_msg.len;
                    }
                }

                const cert_msg = try hs.buildCertificate(self.cfg.cert_chain_ders, flight[flen..]);
                self.transcript.update(cert_msg);
                const th_cert = self.transcript.peekDigest(&th_buf);
                if (!self.cfg.faults.coalesce_flight) {
                    try self.sendSealed(transport, .handshake, cert_msg);
                } else {
                    flen += cert_msg.len;
                }

                var cv_in_buf: [147]u8 = undefined;
                const cv_input = hs.buildCertVerifyInput(true, th_cert, &cv_in_buf);
                var sig_buf: [72]u8 = undefined;
                var sig_scheme: hs.SignatureScheme = .ed25519;
                var sig_slice: []u8 = undefined;
                switch (self.cfg.signer) {
                    .ed25519 => |seed| {
                        var s: [64]u8 = undefined;
                        try self.provider.ed25519Sign(seed, cv_input, &s);
                        @memcpy(sig_buf[0..64], &s);
                        sig_slice = sig_buf[0..64];
                        sig_scheme = .ed25519;
                    },
                    .ecdsa_p256 => |sk| {
                        sig_slice = try self.provider.ecdsaP256SignDer(sk, cv_input, &sig_buf);
                        sig_scheme = .ecdsa_secp256r1_sha256;
                    },
                }
                if (self.cfg.faults.corrupt_cert_verify and sig_slice.len > 0) sig_slice[0] ^= 0xFF;

                const cv_msg = try hs.buildCertificateVerify(sig_scheme, sig_slice, flight[flen..]);
                self.transcript.update(cv_msg);
                if (!self.cfg.faults.coalesce_flight) {
                    try self.sendSealed(transport, .handshake, cv_msg);
                } else {
                    flen += cv_msg.len;
                }
            }

            // Server Finished
            const th_cv = self.transcript.peekDigest(&th_buf);
            const alg = chosen_suite.hashAlg();
            var s_fin_key: ks.Secret = .{};
            defer s_fin_key.zeroize();
            try ks.deriveFinishedKey(self.provider, alg, &ks_ptr.server_handshake_secret, &s_fin_key);
            var sf_vd: ks.Secret = .{};
            defer sf_vd.zeroize();
            try ks.computeVerifyData(self.provider, alg, &s_fin_key, th_cv, &sf_vd);
            if (self.cfg.faults.corrupt_server_finished) sf_vd.bytes[0] ^= 0xAA;

            const sf_msg = try hs.buildFinished(sf_vd.slice(), flight[flen..]);
            self.transcript.update(sf_msg);
            if (self.cfg.faults.coalesce_flight) {
                flen += sf_msg.len;
                try self.sendSealed(transport, .handshake, flight[0..flen]);
            } else {
                try self.sendSealed(transport, .handshake, sf_msg);
            }

            // Derive application traffic secrets (from transcript through Server Finished)
            const th_sf = self.transcript.peekDigest(&th_buf);
            try ks_ptr.advanceToMaster(self.provider);
            try ks_ptr.deriveAppTrafficSecrets(self.provider, th_sf);
            self.write_cipher.setKeys(try ks.deriveTrafficKeys(self.provider, chosen_suite, &ks_ptr.server_app_secret));

            if (self.cfg.faults.emit_new_session_ticket) {
                const nst = [_]u8{ @backingInt(hs.HandshakeType.new_session_ticket), 0, 0, 14, 0, 0, 0, 60, 0, 0, 0, 1, 0, 0, 1, 0xAA, 0, 0 };
                try self.sendSealed(transport, .handshake, &nst);
            }
        }

        fn readNextHandshakeMsg(self: *Self, transport: cli.Transport, out: []u8) cli.TlsError![]u8 {
            while (true) {
                if (self.hs_len >= 4) {
                    const body_len: usize = (@as(usize, self.hs_buf[1]) << 16) |
                        (@as(usize, self.hs_buf[2]) << 8) |
                        @as(usize, self.hs_buf[3]);
                    const total = 4 + body_len;
                    if (total > self.hs_buf.len or total > out.len) return cli.TlsError.HandshakeBufferOverflow;
                    if (self.hs_len >= total) {
                        @memcpy(out[0..total], self.hs_buf[0..total]);
                        const rem = self.hs_len - total;
                        if (rem > 0) std.mem.copyForwards(u8, self.hs_buf[0..rem], self.hs_buf[total..self.hs_len]);
                        self.hs_len = rem;
                        return out[0..total];
                    }
                }
                var hdr_bytes: [rec.header_len]u8 = undefined;
                try transport.readExact(&hdr_bytes);
                const hdr = rec.RecordHeader.parse(&hdr_bytes);
                if (hdr.length > self.rx_buf.len) return cli.TlsError.RecordOverflow;
                const payload = self.rx_buf[0..hdr.length];
                try transport.readExact(payload);

                if (hdr.content_type == .change_cipher_spec) {
                    if (payload.len != 1 or payload[0] != 1) return cli.TlsError.UnexpectedMessage;
                    continue;
                }
                const opened = try rec.openRecord(self.provider, &self.read_cipher, &hdr_bytes, payload, &self.plain_buf);
                if (opened.content_type == .alert) return cli.TlsError.AlertReceived;
                if (opened.content_type != .handshake or opened.data.len == 0) return cli.TlsError.UnexpectedMessage;
                if (opened.data.len > self.hs_buf.len - self.hs_len) return cli.TlsError.HandshakeBufferOverflow;
                @memcpy(self.hs_buf[self.hs_len .. self.hs_len + opened.data.len], opened.data);
                self.hs_len += opened.data.len;
            }
        }

        /// Reads optional mTLS Client Certificate/CertificateVerify and Client Finished,
        /// then switches read cipher to client application traffic keys.
        pub fn finishHandshake(self: *Self, transport: cli.Transport) cli.TlsError!void {
            const suite = self.suite orelse return cli.TlsError.InvalidState;
            const ks_ptr = if (self.key_schedule) |*s| s else return cli.TlsError.InvalidState;
            const alg = suite.hashAlg();
            const msg_buf = self.tx_buf[0..@min(buf_cfg.hs_buf_size, self.tx_buf.len)];
            var th_buf: [c.Hasher.max_digest_len]u8 = undefined;

            if (self.requested_client_cert) {
                const cc_msg = try self.readNextHandshakeMsg(transport, msg_buf);
                if (cc_msg[0] != @backingInt(hs.HandshakeType.certificate)) {
                    return cli.TlsError.UnexpectedMessage;
                }
                var chain_ders: [verify.max_chain_depth][]const u8 = undefined;
                var req_ctx: []const u8 = &.{};
                const count = try hs.parseCertificateWithContext(cc_msg[4..], &chain_ders, &req_ctx);
                if (!std.mem.eql(u8, req_ctx, self.cfg.cert_request_context)) {
                    return cli.TlsError.IllegalParameter;
                }
                self.transcript.update(cc_msg);

                if (count == 0) {
                    if (self.cfg.require_client_cert) return cli.TlsError.EmptyChain;
                } else {
                    if (self.cfg.require_client_cert and self.cfg.client_auth_trust_store == null) {
                        return cli.TlsError.MissingTrustStore;
                    }
                    const leaf = if (self.cfg.client_auth_trust_store) |store|
                        try verify.verifyChainWithPurpose(
                            self.provider,
                            chain_ders[0..count],
                            store,
                            self.cfg.client_auth_hostname,
                            self.cfg.now_unix,
                            .client_auth,
                        )
                    else
                        x509.parseDer(chain_ders[0]) catch return cli.TlsError.MalformedCertificate;

                    const th_cc = self.transcript.peekDigest(&th_buf);
                    const cv_msg = try self.readNextHandshakeMsg(transport, msg_buf);
                    if (cv_msg[0] != @backingInt(hs.HandshakeType.certificate_verify)) {
                        return cli.TlsError.UnexpectedMessage;
                    }
                    const cv = try hs.parseCertificateVerify(cv_msg[4..]);
                    var cv_in_buf: [147]u8 = undefined;
                    const cv_in = hs.buildCertVerifyInput(false, th_cc, &cv_in_buf);
                    if (!mtls.verifyPeerCertVerify(self.provider, leaf.pubkey, cv, cv_in)) {
                        return cli.TlsError.CertificateVerifyFailed;
                    }
                    self.transcript.update(cv_msg);
                    self.client_pubkey = leaf.pubkey;
                    self.client_cert_verified = (self.cfg.client_auth_trust_store != null);
                }
            }

            const cf_msg = try self.readNextHandshakeMsg(transport, msg_buf);
            if (cf_msg[0] != @backingInt(hs.HandshakeType.finished)) {
                return cli.TlsError.UnexpectedMessage;
            }
            const cf_vd = try hs.parseFinished(cf_msg[4..], alg.digestLen());

            const th_before_cf = self.transcript.peekDigest(&th_buf);
            var c_fin_key: ks.Secret = .{};
            defer c_fin_key.zeroize();
            try ks.deriveFinishedKey(self.provider, alg, &ks_ptr.client_handshake_secret, &c_fin_key);
            var expected_cf: ks.Secret = .{};
            defer expected_cf.zeroize();
            try ks.computeVerifyData(self.provider, alg, &c_fin_key, th_before_cf, &expected_cf);
            if (!c.constantTimeEql(expected_cf.slice(), cf_vd)) return cli.TlsError.FinishedMismatch;

            self.transcript.update(cf_msg);
            const th_cf = self.transcript.peekDigest(&th_buf);
            try ks.deriveResumptionMasterSecret(
                self.provider,
                alg,
                &ks_ptr.master_secret,
                th_cf,
                &self.resumption_master_secret,
            );
            self.read_cipher.setKeys(try ks.deriveTrafficKeys(self.provider, suite, &ks_ptr.client_app_secret));
            self.connected = true;

            if (self.cfg.session_cache != null) {
                try self.sendNewSessionTicket(transport);
            }
        }

        /// Issues and sends an RFC 8446 §4.6.1 NewSessionTicket backed by `cfg.session_cache`.
        pub fn sendNewSessionTicket(self: *Self, transport: cli.Transport) cli.TlsError!void {
            if (!self.connected) return cli.TlsError.InvalidState;
            const cache = self.cfg.session_cache orelse return cli.TlsError.InvalidState;
            const suite = self.suite orelse return cli.TlsError.InvalidState;
            var nst_buf: [128]u8 = undefined;
            const nst = try cache.issue(
                self.provider,
                suite,
                &self.resumption_master_secret,
                self.cfg.now_unix,
                self.cfg.ticket_lifetime,
                self.negotiatedAlpn(),
                &nst_buf,
            );
            try self.sendSealed(transport, .handshake, nst);
        }

        pub fn send(self: *Self, transport: cli.Transport, data: []const u8) cli.TlsError!usize {
            if (!self.connected) return cli.TlsError.InvalidState;
            try self.sendSealed(transport, .application_data, data);
            return data.len;
        }

        pub fn recv(self: *Self, transport: cli.Transport, out: []u8) cli.TlsError!usize {
            if (!self.connected) return cli.TlsError.InvalidState;
            if (self.app_start < self.app_end) {
                const n = @min(self.app_end - self.app_start, out.len);
                @memcpy(out[0..n], self.plain_buf[self.app_start .. self.app_start + n]);
                self.app_start += n;
                return n;
            }
            while (true) {
                var hdr_bytes: [rec.header_len]u8 = undefined;
                try transport.readExact(&hdr_bytes);
                const hdr = rec.RecordHeader.parse(&hdr_bytes);
                if (hdr.length > self.rx_buf.len) return cli.TlsError.RecordOverflow;
                const payload = self.rx_buf[0..hdr.length];
                try transport.readExact(payload);

                const opened = rec.openRecord(self.provider, &self.read_cipher, &hdr_bytes, payload, &self.plain_buf) catch |err| {
                    if (err != cli.TlsError.WouldBlock) self.connected = false;
                    return err;
                };
                switch (opened.content_type) {
                    .application_data => {
                        if (opened.data.len == 0) continue;
                        self.app_start = 0;
                        self.app_end = opened.data.len;
                        const n = @min(self.app_end, out.len);
                        @memcpy(out[0..n], self.plain_buf[0..n]);
                        self.app_start = n;
                        return n;
                    },
                    .alert => {
                        if (opened.data.len == 2 and opened.data[1] == @backingInt(rec.AlertDescription.close_notify)) {
                            self.connected = false;
                            return 0;
                        }
                        return cli.TlsError.AlertReceived;
                    },
                    .handshake => {
                        if (opened.data.len > self.hs_buf.len - self.hs_len) return cli.TlsError.HandshakeBufferOverflow;
                        @memcpy(self.hs_buf[self.hs_len .. self.hs_len + opened.data.len], opened.data);
                        self.hs_len += opened.data.len;
                        while (self.hs_len >= 4) {
                            const mtype: hs.HandshakeType = @fromBackingInt(@intCast(self.hs_buf[0]));
                            const blen: usize = (@as(usize, self.hs_buf[1]) << 16) |
                                (@as(usize, self.hs_buf[2]) << 8) |
                                @as(usize, self.hs_buf[3]);
                            const total = 4 + blen;
                            if (total > self.hs_buf.len) return cli.TlsError.HandshakeBufferOverflow;
                            if (self.hs_len < total) break;
                            var bcopy: [16]u8 = undefined;
                            if (blen > bcopy.len) return cli.TlsError.DecodeError;
                            @memcpy(bcopy[0..blen], self.hs_buf[4..total]);
                            const rem = self.hs_len - total;
                            if (rem > 0) std.mem.copyForwards(u8, self.hs_buf[0..rem], self.hs_buf[total..self.hs_len]);
                            self.hs_len = rem;
                            if (mtype != .key_update) return cli.TlsError.UnexpectedMessage;
                            const req = try hs.parseKeyUpdate(bcopy[0..blen]);
                            try self.ratchetReadKeys();
                            if (req) try self.initiateKeyUpdate(transport, false);
                        }
                    },
                    else => return cli.TlsError.UnexpectedMessage,
                }
            }
        }

        pub fn initiateKeyUpdate(self: *Self, transport: cli.Transport, request_peer: bool) cli.TlsError!void {
            if (!self.connected) return cli.TlsError.InvalidState;
            const suite = self.suite orelse return cli.TlsError.InvalidState;
            const sched = if (self.key_schedule) |*s| s else return cli.TlsError.InvalidState;
            var ku_buf: [8]u8 = undefined;
            const ku_msg = try hs.buildKeyUpdate(request_peer, &ku_buf);
            try self.sendSealed(transport, .handshake, ku_msg);
            const next = try ks.updateTrafficSecret(self.provider, suite.hashAlg(), &sched.server_app_secret);
            sched.server_app_secret.zeroize();
            sched.server_app_secret = next;
            self.write_cipher.setKeys(try ks.deriveTrafficKeys(self.provider, suite, &sched.server_app_secret));
        }

        pub fn close(self: *Self, transport: cli.Transport) cli.TlsError!void {
            defer self.deinit();
            if (self.connected) {
                const alert = [_]u8{ @backingInt(rec.AlertLevel.warning), @backingInt(rec.AlertDescription.close_notify) };
                try self.sendSealed(transport, .alert, &alert);
            }
        }

        fn ratchetReadKeys(self: *Self) cli.TlsError!void {
            const suite = self.suite orelse return cli.TlsError.InvalidState;
            const sched = if (self.key_schedule) |*s| s else return cli.TlsError.InvalidState;
            const next = try ks.updateTrafficSecret(self.provider, suite.hashAlg(), &sched.client_app_secret);
            sched.client_app_secret.zeroize();
            sched.client_app_secret = next;
            self.read_cipher.setKeys(try ks.deriveTrafficKeys(self.provider, suite, &sched.client_app_secret));
        }

        fn sendSealed(self: *Self, transport: cli.Transport, ct: rec.ContentType, data: []const u8) cli.TlsError!void {
            const sealed = try rec.sealRecord(self.provider, &self.write_cipher, ct, data, &self.tx_buf);
            if (self.cfg.faults.corrupt_record_tag and sealed.len > 5) {
                sealed[sealed.len - 1] ^= 0xFF;
            }
            try transport.writeAll(sealed);
        }
    };
}

test {
    _ = hrr_frag_tests;
}

const hrr_frag_tests = struct {
    const asn1 = @import("asn1.zig");
    const crypto = @import("crypto.zig");
    const res = @import("resumption.zig");
    const srv = @import("server.zig");

    const TestBufCfg: cli.BufferConfig = .{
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

        var exts_in: [256]u8 = undefined;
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
            var san_in: [96]u8 = undefined;
            var wsan = asn1.DerWriter.init(&san_in);
            try wsan.writeTlv(asn1.Tag.ctx_primitive_2, subject_cn);
            var san_seq: [112]u8 = undefined;
            var wsans = asn1.DerWriter.init(&san_seq);
            try wsans.writeTlv(asn1.Tag.sequence, wsan.written());
            var ext_b: [128]u8 = undefined;
            var wex = asn1.DerWriter.init(&ext_b);
            try wex.writeOid(&asn1.Oid.ext_subject_alt_name);
            try wex.writeTlv(asn1.Tag.octet_string, wsans.written());
            try we.writeTlv(asn1.Tag.sequence, wex.written());
        }
        var exts_seq: [288]u8 = undefined;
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

    /// Transport wrapper that drips at most `max_chunk` bytes per read/write to stress
    /// partial record header / payload reassembly and framing boundaries.
    const DripTransport = struct {
        inner: cli.Transport,
        max_chunk: usize,

        fn asTransport(self: *DripTransport) cli.Transport {
            return .{ .ctx = self, .read_fn = readFn, .write_fn = writeFn };
        }

        fn readFn(raw: *anyopaque, out: []u8) cli.TransportError!usize {
            const self: *DripTransport = @ptrCast(@alignCast(raw));
            const lim = @min(out.len, self.max_chunk);
            return self.inner.read(out[0..lim]);
        }

        fn writeFn(raw: *anyopaque, data: []const u8) cli.TransportError!usize {
            const self: *DripTransport = @ptrCast(@alignCast(raw));
            const lim = @min(data.len, self.max_chunk);
            return self.inner.write(data[0..lim]);
        }
    };

    test "RA8FW-1723: HelloRetryRequest with group switch (X25519 -> P-256), cookie, and PSK resumption" {
        var c_rng = crypto.DeterministicRng.init(@splat(0x51));
        var s_rng = crypto.DeterministicRng.init(@splat(0x52));
        var c_prov = crypto.SoftwareProvider.init(&c_rng);
        var s_prov = crypto.SoftwareProvider.init(&s_rng);
        const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);

        var ca_sk: [32]u8 = undefined;
        var ca_pk: [32]u8 = undefined;
        var srv_sk: [32]u8 = undefined;
        var srv_pk: [32]u8 = undefined;
        try s_prov.ed25519Keypair(&ca_sk, &ca_pk);
        try s_prov.ed25519Keypair(&srv_sk, &srv_pk);
        var ca_b: [1280]u8 = undefined;
        var srv_b: [1280]u8 = undefined;
        const ca_der = try makeEdCert(&s_prov, 1, "HRR Root CA", "HRR Root CA", true, ca_pk, ca_sk, &ca_b);
        const srv_der = try makeEdCert(&s_prov, 2, "hrr.example.com", "HRR Root CA", false, srv_pk, ca_sk, &srv_b);
        var store: verify.TrustStore = .{};
        try store.addDer(ca_der);
        var cache: res.SessionCache = .{};
        defer cache.zeroizeAll();
        const srv_chain = [_][]const u8{srv_der};

        // 1. Full HRR handshake: client offers X25519 -> server sends HRR requiring P-256 + cookie -> succeeds & issues ticket.
        var ticket: res.SessionTicket = undefined;
        {
            var pipe: srv.LoopbackPipe(16384) = .{};
            var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
                .server_name = "hrr.example.com",
                .verify_mode = .required,
                .trust_store = &store,
                .now_unix = now,
                .preferred_group = .x25519,
            });
            defer client.deinit();
            var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
                .cert_chain_ders = &srv_chain,
                .signer = .{ .ed25519 = srv_sk },
                .require_group = .secp256r1,
                .hrr_cookie = "ra8-hrr-cookie-42",
                .session_cache = &cache,
                .now_unix = now,
            });
            defer server.deinit();

            try client.startHandshake(pipe.clientTransport());
            try server.sendHelloRetry(pipe.serverTransport());
            try client.processHelloRetry(pipe.clientTransport());
            try server.acceptClientHello(pipe.serverTransport());
            try client.completeHandshake(pipe.clientTransport());
            try server.finishHandshake(pipe.serverTransport());

            try std.testing.expect(client.received_hrr);
            try std.testing.expectEqual(hs.NamedGroup.secp256r1, client.selected_group);

            _ = try server.send(pipe.serverTransport(), "post-hrr-ok");
            var rx: [64]u8 = undefined;
            const n = try client.recv(pipe.clientTransport(), &rx);
            try std.testing.expectEqualStrings("post-hrr-ok", rx[0..n]);
            ticket = client.lastSessionTicket().?.*;
        }
        defer ticket.zeroize();

        // 2. HRR + PSK resumption combined (recomputes binder over message_hash || HRR || truncated CH2).
        {
            var pipe: srv.LoopbackPipe(16384) = .{};
            var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
                .server_name = "hrr.example.com",
                .verify_mode = .required,
                .trust_store = &store,
                .now_unix = now + 10,
                .preferred_group = .x25519,
                .resumption_ticket = &ticket,
            });
            defer client.deinit();
            var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
                .cert_chain_ders = &srv_chain,
                .signer = .{ .ed25519 = srv_sk },
                .require_group = .secp256r1,
                .hrr_cookie = "ra8-hrr-psk-cookie",
                .session_cache = &cache,
                .now_unix = now + 10,
            });
            defer server.deinit();

            try client.startHandshake(pipe.clientTransport());
            try server.sendHelloRetry(pipe.serverTransport());
            try client.processHelloRetry(pipe.clientTransport());
            try server.acceptClientHello(pipe.serverTransport());
            try client.completeHandshake(pipe.clientTransport());
            try server.finishHandshake(pipe.serverTransport());

            try std.testing.expect(client.received_hrr);
            try std.testing.expect(client.isResumed());
            try std.testing.expect(server.isResumed());
        }

        // 3. Double HRR MUST be rejected (RFC 8446 §4.1.4), and allow_hello_retry = false rejects HRR.
        {
            var pipe: srv.LoopbackPipe(16384) = .{};
            var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
                .server_name = "hrr.example.com",
                .verify_mode = .required,
                .trust_store = &store,
                .now_unix = now,
                .allow_hello_retry = false,
            });
            defer client.deinit();
            var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
                .cert_chain_ders = &srv_chain,
                .signer = .{ .ed25519 = srv_sk },
                .require_group = .secp256r1,
            });
            defer server.deinit();

            try client.startHandshake(pipe.clientTransport());
            try server.sendHelloRetry(pipe.serverTransport());
            try std.testing.expectError(cli.TlsError.HelloRetryNotSupported, client.processHelloRetry(pipe.clientTransport()));
        }
        {
            var pipe: srv.LoopbackPipe(16384) = .{};
            var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
                .server_name = "hrr.example.com",
                .verify_mode = .required,
                .trust_store = &store,
                .now_unix = now,
            });
            defer client.deinit();
            var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
                .cert_chain_ders = &srv_chain,
                .signer = .{ .ed25519 = srv_sk },
                .require_group = .secp256r1,
            });
            defer server.deinit();

            try client.startHandshake(pipe.clientTransport());
            try server.sendHelloRetry(pipe.serverTransport());
            try client.processHelloRetry(pipe.clientTransport());
            // Server illegally sends a SECOND HRR.
            try server.sendHelloRetry(pipe.serverTransport());
            try std.testing.expectError(cli.TlsError.UnexpectedMessage, client.completeHandshake(pipe.clientTransport()));
        }
    }

    test "RA8FW-1723: multi-round KeyUpdate, 1-byte drip transport, and fragmented KeyUpdate / records" {
        var c_rng = crypto.DeterministicRng.init(@splat(0x55));
        var s_rng = crypto.DeterministicRng.init(@splat(0x56));
        var c_prov = crypto.SoftwareProvider.init(&c_rng);
        var s_prov = crypto.SoftwareProvider.init(&s_rng);
        const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);

        var ca_sk: [32]u8 = undefined;
        var ca_pk: [32]u8 = undefined;
        var srv_sk: [32]u8 = undefined;
        var srv_pk: [32]u8 = undefined;
        try s_prov.ed25519Keypair(&ca_sk, &ca_pk);
        try s_prov.ed25519Keypair(&srv_sk, &srv_pk);
        var ca_b: [1280]u8 = undefined;
        var srv_b: [1280]u8 = undefined;
        const ca_der = try makeEdCert(&s_prov, 1, "Frag CA", "Frag CA", true, ca_pk, ca_sk, &ca_b);
        const srv_der = try makeEdCert(&s_prov, 2, "frag.example.com", "Frag CA", false, srv_pk, ca_sk, &srv_b);
        var store: verify.TrustStore = .{};
        try store.addDer(ca_der);
        const srv_chain = [_][]const u8{srv_der};

        // 1-byte drip transport stresses every single header/body read boundary.
        var pipe: srv.LoopbackPipe(32768) = .{};
        var c_drip = DripTransport{ .inner = pipe.clientTransport(), .max_chunk = 1 };
        var s_drip = DripTransport{ .inner = pipe.serverTransport(), .max_chunk = 1 };

        var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
            .server_name = "frag.example.com",
            .verify_mode = .required,
            .trust_store = &store,
            .now_unix = now,
        });
        defer client.deinit();
        var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
            .cert_chain_ders = &srv_chain,
            .signer = .{ .ed25519 = srv_sk },
            .faults = .{ .coalesce_flight = false, .emit_middlebox_ccs = true },
        });
        defer server.deinit();

        try client.startHandshake(c_drip.asTransport());
        try server.acceptClientHello(s_drip.asTransport());
        try client.completeHandshake(c_drip.asTransport());
        try server.finishHandshake(s_drip.asTransport());

        // 5 alternating KeyUpdate ratchets (both update_requested=true and false, both directions).
        var rx: [64]u8 = undefined;
        for (0..5) |round| {
            const req = (round % 2) == 0;
            if (round % 2 == 0) {
                try client.initiateKeyUpdate(c_drip.asTransport(), req);
                _ = try client.send(c_drip.asTransport(), "c2s-ku");
                const n1 = try server.recv(s_drip.asTransport(), &rx);
                try std.testing.expectEqualStrings("c2s-ku", rx[0..n1]);
                _ = try server.send(s_drip.asTransport(), "s2c-ku");
                const n2 = try client.recv(c_drip.asTransport(), &rx);
                try std.testing.expectEqualStrings("s2c-ku", rx[0..n2]);
            } else {
                try server.initiateKeyUpdate(s_drip.asTransport(), req);
                _ = try server.send(s_drip.asTransport(), "s2c-ku2");
                const n1 = try client.recv(c_drip.asTransport(), &rx);
                try std.testing.expectEqualStrings("s2c-ku2", rx[0..n1]);
                _ = try client.send(c_drip.asTransport(), "c2s-ku2");
                const n2 = try server.recv(s_drip.asTransport(), &rx);
                try std.testing.expectEqualStrings("c2s-ku2", rx[0..n2]);
            }
        }

        // Fragmented post-handshake KeyUpdate split across 2 separate TLS records (2 bytes + 3 bytes).
        var ku_raw: [8]u8 = undefined;
        const ku_msg = try hs.buildKeyUpdate(false, &ku_raw);
        try std.testing.expectEqual(@as(usize, 5), ku_msg.len);
        var rec_buf: [128]u8 = undefined;
        const frag1 = try rec.sealRecord(&s_prov, &server.write_cipher, .handshake, ku_msg[0..2], &rec_buf);
        try pipe.serverTransport().writeAll(frag1);
        const frag2 = try rec.sealRecord(&s_prov, &server.write_cipher, .handshake, ku_msg[2..5], &rec_buf);
        try pipe.serverTransport().writeAll(frag2);
        // Ratchet server write keys to match the fragmented KeyUpdate we just emitted!
        const next_s = try ks.updateTrafficSecret(&s_prov, server.suite.?.hashAlg(), &server.key_schedule.?.server_app_secret);
        server.key_schedule.?.server_app_secret = next_s;
        server.write_cipher.setKeys(try ks.deriveTrafficKeys(&s_prov, server.suite.?, &server.key_schedule.?.server_app_secret));

        _ = try server.send(pipe.serverTransport(), "after-frag-ku");
        const nf = try client.recv(pipe.clientTransport(), &rx);
        try std.testing.expectEqualStrings("after-frag-ku", rx[0..nf]);

        // Invalid KeyUpdate request value (> 1) rejected.
        try std.testing.expectError(hs.HandshakeError.IllegalParameter, hs.parseKeyUpdate(&.{2}));

        // Post-handshake ChangeCipherSpec MUST be rejected (RFC 8446 §5).
        var ccs_buf: [16]u8 = undefined;
        const bad_ccs = try rec.writePlaintextRecord(.change_cipher_spec, rec.legacy_version_12, &.{1}, &ccs_buf);
        try pipe.serverTransport().writeAll(bad_ccs);
        try std.testing.expectError(cli.TlsError.UnexpectedMessage, client.recv(pipe.clientTransport(), &rx));
    }

    test "RA8FW-1723: record overflow and padded TLSCiphertext edge cases" {
        var prov = crypto.SoftwareProvider.init(null);
        var tk = ks.TrafficKeys{ .aead = .aes_128_gcm, .key_len = 16, .iv = @splat(0x22) };
        @memset(tk.key[0..16], 0x33);

        var rx: rec.RecordCipher = .{};
        rx.setKeys(tk);

        // Oversized ciphertext record (> 16384 + 256) rejected with RecordOverflow.
        const big_hdr = (rec.RecordHeader{
            .content_type = .application_data,
            .legacy_version = rec.legacy_version_12,
            .length = @intCast(rec.max_ciphertext_len + 1),
        }).encode();
        var big_payload: [rec.max_ciphertext_len + 1]u8 = @splat(0);
        var out_plain: [64]u8 = undefined;
        try std.testing.expectError(rec.RecordError.RecordOverflow, rec.openRecord(&prov, &rx, &big_hdr, &big_payload, &out_plain));

        // Zero-padded inner plaintext (64 trailing zero pad bytes) opens cleanly.
        const pt = "padded-app-data";
        const pad_len: usize = 64;
        const inner_len = pt.len + 1 + pad_len;
        var inner: [inner_len]u8 = @splat(0);
        @memcpy(inner[0..pt.len], pt);
        inner[pt.len] = @backingInt(rec.ContentType.application_data);

        const hdr = (rec.RecordHeader{
            .content_type = .application_data,
            .legacy_version = rec.legacy_version_12,
            .length = @intCast(inner_len + rec.aead_tag_len),
        }).encode();
        var ct_and_tag: [inner_len + rec.aead_tag_len]u8 = undefined;
        var tag: [16]u8 = undefined;
        try prov.aes128GcmEncrypt(tk.key[0..16].*, rec.computeNonce(tk.iv, 0), &hdr, &inner, ct_and_tag[0..inner_len], &tag);
        @memcpy(ct_and_tag[inner_len..], &tag);

        var plain_out: [256]u8 = undefined;
        const opened = try rec.openRecord(&prov, &rx, &hdr, &ct_and_tag, &plain_out);
        try std.testing.expectEqual(rec.ContentType.application_data, opened.content_type);
        try std.testing.expectEqualStrings(pt, opened.data);
    }

    test "TlsServer.initInPlace matches init() and overwrites dirty storage cleanly" {
        const SmallCfg: cli.BufferConfig = .{ .record_buf_size = 512, .hs_buf_size = 512 };
        const Server = srv.TlsServer(crypto.SoftwareProvider, SmallCfg);

        var rng = crypto.DeterministicRng.init(@splat(0x47));
        var prov = crypto.SoftwareProvider.init(&rng);
        const cfg: srv.ServerConfig = .{
            .cert_chain_ders = &.{},
            .signer = .{ .ed25519 = @splat(0x11) },
            .alpn_protocols = &.{"http/1.1"},
            .ticket_lifetime = 7200,
        };

        var in_place: Server = undefined;
        @memset(std.mem.asBytes(&in_place), 0x5A);
        in_place.initInPlace(&prov, cfg);
        defer in_place.deinit();

        var by_val = Server.init(&prov, cfg);
        defer by_val.deinit();

        try std.testing.expectEqual(by_val.provider, in_place.provider);
        try std.testing.expectEqual(by_val.cfg.ticket_lifetime, in_place.cfg.ticket_lifetime);
        try std.testing.expectEqual(by_val.cfg.alpn_protocols.len, in_place.cfg.alpn_protocols.len);
        try std.testing.expectEqual(by_val.suite, in_place.suite);
        try std.testing.expect(in_place.key_schedule == null);
        try std.testing.expect(by_val.key_schedule == null);

        var d_a: [c.Hasher.max_digest_len]u8 = undefined;
        var d_b: [c.Hasher.max_digest_len]u8 = undefined;
        try std.testing.expectEqualSlices(u8, by_val.transcript.peekDigest(&d_a), in_place.transcript.peekDigest(&d_b));

        try std.testing.expectEqual(by_val.read_cipher, in_place.read_cipher);
        try std.testing.expectEqual(by_val.write_cipher, in_place.write_cipher);
        try std.testing.expectEqualSlices(u8, &by_val.client_sni, &in_place.client_sni);
        try std.testing.expectEqual(by_val.client_sni_len, in_place.client_sni_len);
        try std.testing.expectEqualSlices(u8, &by_val.negotiated_alpn_buf, &in_place.negotiated_alpn_buf);
        try std.testing.expectEqual(by_val.negotiated_alpn_len, in_place.negotiated_alpn_len);
        try std.testing.expectEqual(by_val.resumed, in_place.resumed);
        try std.testing.expectEqual(by_val.sent_hrr, in_place.sent_hrr);
        try std.testing.expectEqual(by_val.resumption_master_secret, in_place.resumption_master_secret);
        try std.testing.expectEqual(by_val.requested_client_cert, in_place.requested_client_cert);
        try std.testing.expectEqual(by_val.client_cert_verified, in_place.client_cert_verified);
        try std.testing.expect(in_place.client_pubkey == null);
        try std.testing.expectEqual(by_val.connected, in_place.connected);
        try std.testing.expectEqual(by_val.hs_len, in_place.hs_len);
        try std.testing.expectEqual(by_val.app_start, in_place.app_start);
        try std.testing.expectEqual(by_val.app_end, in_place.app_end);
        try std.testing.expect(in_place.sni() == null);
        try std.testing.expect(in_place.negotiatedAlpn() == null);
        try std.testing.expect(!in_place.isResumed());
    }

    test "TlsServer fails closed when require_client_cert=true with null trust store and TlsClient resumes handshake across WouldBlock" {
        const t = std.testing;
        var c_rng = crypto.DeterministicRng.init(@splat(0x55));
        var s_rng = crypto.DeterministicRng.init(@splat(0x11));
        var c_prov = crypto.SoftwareProvider.init(&c_rng);
        var s_prov = crypto.SoftwareProvider.init(&s_rng);
        const now: i64 = try asn1.civilToUnix(2026, 6, 15, 12, 0, 0);

        var ca_sk: [32]u8 = undefined;
        var ca_pk: [32]u8 = undefined;
        var srv_sk: [32]u8 = undefined;
        var srv_pk: [32]u8 = undefined;
        try s_prov.ed25519Keypair(&ca_sk, &ca_pk);
        try s_prov.ed25519Keypair(&srv_sk, &srv_pk);
        var ca_b: [1280]u8 = undefined;
        var srv_b: [1280]u8 = undefined;
        const ca_der = try makeEdCert(&s_prov, 1, "WB Root CA", "WB Root CA", true, ca_pk, ca_sk, &ca_b);
        const srv_der = try makeEdCert(&s_prov, 2, "ra8.local", "WB Root CA", false, srv_pk, ca_sk, &srv_b);
        const srv_chain = [_][]const u8{srv_der};

        // 1. TlsServer with require_client_cert=true and client_auth_trust_store=null fails closed.
        {
            var pipe = LoopbackPipe(8192){};
            var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
                .cert_chain_ders = &srv_chain,
                .signer = .{ .ed25519 = srv_sk },
                .require_client_cert = true,
                .client_auth_trust_store = null,
            });
            defer server.deinit();
            try t.expectError(cli.TlsError.MissingTrustStore, server.acceptClientHello(pipe.serverTransport()));
        }

        // 2. TlsClient preserves resumable handshake state across repeated WouldBlock returns (including mid-record).
        {
            var pipe = LoopbackPipe(8192){};
            const TrickleCtx = struct {
                inner: cli.Transport,
                calls: usize = 0,
                max_bytes_per_read: usize = 7,

                fn readFn(raw: *anyopaque, out: []u8) cli.TransportError!usize {
                    const self: *@This() = @ptrCast(@alignCast(raw));
                    self.calls += 1;
                    if ((self.calls & 1) == 1) return cli.TransportError.WouldBlock;
                    const cap = @min(out.len, self.max_bytes_per_read);
                    return self.inner.read(out[0..cap]);
                }
                fn writeFn(raw: *anyopaque, data: []const u8) cli.TransportError!usize {
                    const self: *@This() = @ptrCast(@alignCast(raw));
                    return self.inner.write(data);
                }
                fn transport(self: *@This()) cli.Transport {
                    return .{ .ctx = self, .read_fn = readFn, .write_fn = writeFn };
                }
            };

            var trust: verify.TrustStore = .{};
            try trust.addDer(ca_der);

            var client = cli.TlsClient(crypto.SoftwareProvider, TestBufCfg).init(&c_prov, .{
                .server_name = "ra8.local",
                .verify_mode = .required,
                .trust_store = &trust,
                .now_unix = now,
            });
            defer client.deinit();

            var server = srv.TlsServer(crypto.SoftwareProvider, TestBufCfg).init(&s_prov, .{
                .cert_chain_ders = &srv_chain,
                .signer = .{ .ed25519 = srv_sk },
                .faults = .{ .coalesce_flight = false },
            });
            defer server.deinit();

            var trickle = TrickleCtx{ .inner = pipe.clientTransport() };
            try client.startHandshake(trickle.transport());
            try t.expectEqual(cli.State.await_server_hello, client.state);

            // Before server responds, completeHandshake returns WouldBlock and keeps .await_server_hello.
            try t.expectError(cli.TlsError.WouldBlock, client.completeHandshake(trickle.transport()));
            try t.expectEqual(cli.State.await_server_hello, client.state);

            try server.acceptClientHello(pipe.serverTransport());

            var would_blocks: usize = 0;
            var iters: usize = 0;
            while (client.state != .connected) : (iters += 1) {
                try t.expect(iters < 4096);
                client.completeHandshake(trickle.transport()) catch |err| switch (err) {
                    cli.TlsError.WouldBlock => {
                        would_blocks += 1;
                        try t.expect(client.state != .failed);
                        continue;
                    },
                    else => return err,
                };
            }
            try t.expect(would_blocks > 5);
            try server.finishHandshake(pipe.serverTransport());
            try t.expect(server.connected);
        }
    }
};
