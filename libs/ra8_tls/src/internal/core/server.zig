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
const rec = @import("record.zig");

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
                if (self.w + data.len > cap) {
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
        connected: bool = false,

        tx_buf: [buf_cfg.record_buf_size]u8 = undefined,
        rx_buf: [buf_cfg.record_buf_size]u8 = undefined,
        plain_buf: [buf_cfg.record_buf_size]u8 = undefined,

        pub fn init(provider: *Crypto, cfg: ServerConfig) Self {
            return .{ .provider = provider, .cfg = cfg };
        }

        pub fn deinit(self: *Self) void {
            if (self.key_schedule) |*k| k.zeroize();
            self.read_cipher.reset();
            self.write_cipher.reset();
            self.connected = false;
        }

        pub fn sni(self: *const Self) ?[]const u8 {
            if (self.client_sni_len == 0) return null;
            return self.client_sni[0..self.client_sni_len];
        }

        /// Reads ClientHello and sends ServerHello .. Server Finished flight.
        pub fn acceptClientHello(self: *Self, transport: cli.Transport) cli.TlsError!void {
            // Read ClientHello record
            var hdr_bytes: [rec.header_len]u8 = undefined;
            try transport.readExact(&hdr_bytes);
            const hdr = rec.RecordHeader.parse(&hdr_bytes);
            if (hdr.content_type != .handshake or hdr.length > self.rx_buf.len) return cli.TlsError.UnexpectedMessage;
            const ch_msg = self.rx_buf[0..hdr.length];
            try transport.readExact(ch_msg);
            if (ch_msg.len < 4 or ch_msg[0] != @backingInt(hs.HandshakeType.client_hello)) {
                return cli.TlsError.UnexpectedMessage;
            }
            const ch = try hs.parseClientHello(ch_msg[4..]);
            if (!ch.supports_tls13 or ch.cipher_suite_count == 0 or ch.key_share_count == 0) {
                return cli.TlsError.UnsupportedVersion;
            }
            if (ch.server_name) |name| {
                const n = @min(name.len, self.client_sni.len);
                @memcpy(self.client_sni[0..n], name[0..n]);
                self.client_sni_len = n;
            }

            // Pick cipher suite
            var chosen_suite = ch.cipher_suites[0];
            if (self.cfg.preferred_suite) |pref| {
                for (ch.cipher_suites[0..ch.cipher_suite_count]) |cs| {
                    if (cs == pref) chosen_suite = pref;
                }
            }
            self.suite = chosen_suite;
            self.transcript = c.Hasher.init(chosen_suite.hashAlg());
            self.transcript.update(ch_msg);

            // Pick first supported key share and compute ECDHE
            const client_share = ch.key_shares[0];
            var server_pub_buf: [65]u8 = undefined;
            var server_pub: []const u8 = undefined;
            var shared_secret: [32]u8 = undefined;
            defer c.secureZero(&shared_secret);

            switch (client_share.group) {
                .x25519 => {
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

            // Build & send ServerHello
            var server_random: [32]u8 = undefined;
            if (self.cfg.faults.send_hrr_magic) {
                server_random = hs.hello_retry_request_random;
            } else {
                try self.provider.fillRandom(&server_random);
            }

            var sh_buf: [256]u8 = undefined;
            const sh_msg = try hs.buildServerHello(.{
                .random = server_random,
                .legacy_session_id_echo = ch.legacy_session_id,
                .cipher_suite = chosen_suite,
                .key_share = .{ .group = client_share.group, .key_exchange = server_pub },
                .selected_version = if (self.cfg.faults.downgrade_version_12) hs.tls_version_12 else hs.tls_version_13,
            }, &sh_buf);
            self.transcript.update(sh_msg);

            const sh_rec = try rec.writePlaintextRecord(.handshake, rec.legacy_version_12, sh_msg, &self.tx_buf);
            try transport.writeAll(sh_rec);

            if (self.cfg.faults.emit_middlebox_ccs) {
                const ccs = try rec.writePlaintextRecord(.change_cipher_spec, rec.legacy_version_12, &.{0x01}, &self.tx_buf);
                try transport.writeAll(ccs);
            }

            // Key schedule -> handshake traffic keys
            var sched = try ks.KeySchedule.init(self.provider, chosen_suite);
            try sched.advanceToHandshake(self.provider, &shared_secret);
            var th_buf: [c.Hasher.max_digest_len]u8 = undefined;
            try sched.deriveHandshakeTrafficSecrets(self.provider, self.transcript.peekDigest(&th_buf));
            self.key_schedule = sched;

            self.write_cipher.setKeys(try ks.deriveTrafficKeys(self.provider, chosen_suite, &self.key_schedule.?.server_handshake_secret));
            self.read_cipher.setKeys(try ks.deriveTrafficKeys(self.provider, chosen_suite, &self.key_schedule.?.client_handshake_secret));

            // Build EncryptedExtensions, Certificate, CertificateVerify, Finished
            var flight: [buf_cfg.hs_buf_size]u8 = undefined;
            var flen: usize = 0;

            const ee_msg = try hs.buildEncryptedExtensions(flight[flen..]);
            self.transcript.update(ee_msg);
            if (!self.cfg.faults.coalesce_flight) {
                try self.sendSealed(transport, .handshake, ee_msg);
            } else {
                flen += ee_msg.len;
            }

            const cert_msg = try hs.buildCertificate(self.cfg.cert_chain_ders, flight[flen..]);
            self.transcript.update(cert_msg);
            const th_cert = self.transcript.peekDigest(&th_buf);
            if (!self.cfg.faults.coalesce_flight) {
                try self.sendSealed(transport, .handshake, cert_msg);
            } else {
                flen += cert_msg.len;
            }

            // CertificateVerify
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
            if (self.cfg.faults.corrupt_cert_verify) sig_slice[0] ^= 0xFF;

            const cv_msg = try hs.buildCertificateVerify(sig_scheme, sig_slice, flight[flen..]);
            self.transcript.update(cv_msg);
            const th_cv = self.transcript.peekDigest(&th_buf);
            if (!self.cfg.faults.coalesce_flight) {
                try self.sendSealed(transport, .handshake, cv_msg);
            } else {
                flen += cv_msg.len;
            }

            // Server Finished
            const alg = chosen_suite.hashAlg();
            var s_fin_key: ks.Secret = .{};
            defer s_fin_key.zeroize();
            try ks.deriveFinishedKey(self.provider, alg, &self.key_schedule.?.server_handshake_secret, &s_fin_key);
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
            try self.key_schedule.?.advanceToMaster(self.provider);
            try self.key_schedule.?.deriveAppTrafficSecrets(self.provider, th_sf);
            self.write_cipher.setKeys(try ks.deriveTrafficKeys(self.provider, chosen_suite, &self.key_schedule.?.server_app_secret));

            if (self.cfg.faults.emit_new_session_ticket) {
                // Dummy RFC 8446 §4.6.1 NewSessionTicket handshake message
                const nst = [_]u8{ @backingInt(hs.HandshakeType.new_session_ticket), 0, 0, 13, 0, 0, 0, 60, 0, 0, 0, 1, 0, 0, 1, 0xAA, 0 };
                try self.sendSealed(transport, .handshake, &nst);
            }
        }

        /// Reads and verifies Client Finished, then switches read cipher to client application keys.
        pub fn finishHandshake(self: *Self, transport: cli.Transport) cli.TlsError!void {
            const suite = self.suite orelse return cli.TlsError.InvalidState;
            const alg = suite.hashAlg();

            var hdr_bytes: [rec.header_len]u8 = undefined;
            try transport.readExact(&hdr_bytes);
            const hdr = rec.RecordHeader.parse(&hdr_bytes);
            if (hdr.length > self.rx_buf.len) return cli.TlsError.RecordOverflow;
            const payload = self.rx_buf[0..hdr.length];
            try transport.readExact(payload);

            const opened = try rec.openRecord(self.provider, &self.read_cipher, &hdr_bytes, payload, &self.plain_buf);
            if (opened.content_type != .handshake or opened.data.len < 4 or
                opened.data[0] != @backingInt(hs.HandshakeType.finished))
            {
                return cli.TlsError.UnexpectedMessage;
            }
            const cf_vd = try hs.parseFinished(opened.data[4..], alg.digestLen());

            var th_buf: [c.Hasher.max_digest_len]u8 = undefined;
            const th_sf = self.transcript.peekDigest(&th_buf);
            var c_fin_key: ks.Secret = .{};
            defer c_fin_key.zeroize();
            try ks.deriveFinishedKey(self.provider, alg, &self.key_schedule.?.client_handshake_secret, &c_fin_key);
            var expected_cf: ks.Secret = .{};
            defer expected_cf.zeroize();
            try ks.computeVerifyData(self.provider, alg, &c_fin_key, th_sf, &expected_cf);
            if (!c.constantTimeEql(expected_cf.slice(), cf_vd)) return cli.TlsError.FinishedMismatch;

            self.read_cipher.setKeys(try ks.deriveTrafficKeys(self.provider, suite, &self.key_schedule.?.client_app_secret));
            self.connected = true;
        }

        pub fn send(self: *Self, transport: cli.Transport, data: []const u8) cli.TlsError!usize {
            if (!self.connected) return cli.TlsError.InvalidState;
            try self.sendSealed(transport, .application_data, data);
            return data.len;
        }

        pub fn recv(self: *Self, transport: cli.Transport, out: []u8) cli.TlsError!usize {
            if (!self.connected) return cli.TlsError.InvalidState;
            while (true) {
                var hdr_bytes: [rec.header_len]u8 = undefined;
                try transport.readExact(&hdr_bytes);
                const hdr = rec.RecordHeader.parse(&hdr_bytes);
                if (hdr.length > self.rx_buf.len) return cli.TlsError.RecordOverflow;
                const payload = self.rx_buf[0..hdr.length];
                try transport.readExact(payload);

                const opened = try rec.openRecord(self.provider, &self.read_cipher, &hdr_bytes, payload, &self.plain_buf);
                switch (opened.content_type) {
                    .application_data => {
                        const n = @min(opened.data.len, out.len);
                        @memcpy(out[0..n], opened.data[0..n]);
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
                        if (opened.data.len >= 5 and opened.data[0] == @backingInt(hs.HandshakeType.key_update)) {
                            const req = try hs.parseKeyUpdate(opened.data[4..5]);
                            try self.ratchetReadKeys();
                            if (req) try self.initiateKeyUpdate(transport, false);
                        }
                    },
                    else => return cli.TlsError.UnexpectedMessage,
                }
            }
        }

        pub fn initiateKeyUpdate(self: *Self, transport: cli.Transport, request_peer: bool) cli.TlsError!void {
            var ku_buf: [8]u8 = undefined;
            const ku_msg = try hs.buildKeyUpdate(request_peer, &ku_buf);
            try self.sendSealed(transport, .handshake, ku_msg);
            const suite = self.suite orelse return cli.TlsError.InvalidState;
            const sched = &(self.key_schedule orelse return cli.TlsError.InvalidState);
            const next = try ks.updateTrafficSecret(self.provider, suite.hashAlg(), &sched.server_app_secret);
            sched.server_app_secret.zeroize();
            sched.server_app_secret = next;
            self.write_cipher.setKeys(try ks.deriveTrafficKeys(self.provider, suite, &sched.server_app_secret));
        }

        pub fn close(self: *Self, transport: cli.Transport) cli.TlsError!void {
            if (self.connected) {
                const alert = [_]u8{ @backingInt(rec.AlertLevel.warning), @backingInt(rec.AlertDescription.close_notify) };
                try self.sendSealed(transport, .alert, &alert);
            }
            self.deinit();
        }

        fn ratchetReadKeys(self: *Self) cli.TlsError!void {
            const suite = self.suite orelse return cli.TlsError.InvalidState;
            const sched = &(self.key_schedule orelse return cli.TlsError.InvalidState);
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
