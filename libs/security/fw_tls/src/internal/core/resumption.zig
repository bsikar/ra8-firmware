//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1722: Freestanding RFC 8446 §4.6.1 NewSessionTicket codec, client
//! resumption ticket state, and bounded static server SessionCache (zero heap).

const std = @import("std");
const c = @import("crypto.zig");
const hs = @import("handshake.zig");
const ks = @import("key_schedule.zig");

pub const max_ticket_len: usize = 512;
pub const max_alpn_len: usize = 64;
pub const max_cache_entries: usize = 8;

/// Client-side resumable TLS 1.3 PSK session ticket.
pub const SessionTicket = struct {
    suite: ks.CipherSuite = .tls_aes_128_gcm_sha256,
    psk: ks.Secret = .{},
    ticket: [max_ticket_len]u8 = @splat(0),
    ticket_len: usize = 0,
    ticket_lifetime: u32 = 0,
    ticket_age_add: u32 = 0,
    issued_unix: i64 = 0,
    alpn: [max_alpn_len]u8 = @splat(0),
    alpn_len: usize = 0,

    pub fn ticketSlice(self: *const SessionTicket) []const u8 {
        return self.ticket[0..self.ticket_len];
    }

    pub fn alpnSlice(self: *const SessionTicket) ?[]const u8 {
        if (self.alpn_len == 0) return null;
        return self.alpn[0..self.alpn_len];
    }

    pub fn isExpired(self: *const SessionTicket, now_unix: i64) bool {
        if (self.ticket_len == 0 or self.ticket_lifetime == 0) return true;
        if (now_unix <= 0 or self.issued_unix <= 0) return false;
        if (now_unix < self.issued_unix) return true;
        const elapsed: u64 = @intCast(now_unix - self.issued_unix);
        return elapsed > self.ticket_lifetime;
    }

    pub fn obfuscatedAge(self: *const SessionTicket, now_unix: i64) u32 {
        var age_ms: u32 = 0;
        if (now_unix > self.issued_unix and self.issued_unix > 0) {
            const diff_s: u64 = @intCast(now_unix - self.issued_unix);
            const ms: u64 = diff_s *| 1000;
            age_ms = if (ms > std.math.maxInt(u32)) std.math.maxInt(u32) else @intCast(ms);
        }
        return age_ms +% self.ticket_age_add;
    }

    pub fn zeroize(self: *SessionTicket) void {
        self.psk.zeroize();
        c.secureZero(&self.ticket);
        self.ticket_len = 0;
        self.ticket_lifetime = 0;
        self.ticket_age_add = 0;
        self.issued_unix = 0;
        c.secureZero(&self.alpn);
        self.alpn_len = 0;
    }
};

pub const ParsedNewSessionTicket = struct {
    ticket_lifetime: u32,
    ticket_age_add: u32,
    ticket_nonce: []const u8,
    ticket: []const u8,
};

/// RFC 8446 §4.6.1 NewSessionTicket handshake message builder.
pub fn buildNewSessionTicket(
    lifetime: u32,
    age_add: u32,
    nonce: []const u8,
    ticket: []const u8,
    out: []u8,
) hs.HandshakeError![]u8 {
    if (nonce.len > 255 or ticket.len == 0 or ticket.len > 0xFFFF) return hs.HandshakeError.IllegalParameter;
    var w = hs.Writer.init(out);
    try w.putU8(@backingInt(hs.HandshakeType.new_session_ticket));
    const msg_off = try w.beginLen24();

    var u32_buf: [4]u8 = undefined;
    std.mem.writeInt(u32, &u32_buf, lifetime, .big);
    try w.putSlice(&u32_buf);
    std.mem.writeInt(u32, &u32_buf, age_add, .big);
    try w.putSlice(&u32_buf);

    try w.putU8(@intCast(nonce.len));
    try w.putSlice(nonce);
    try w.putU16(@intCast(ticket.len));
    try w.putSlice(ticket);
    try w.putU16(0); // empty extensions

    try w.finishLen24(msg_off);
    return w.written();
}

/// RFC 8446 §4.6.1 NewSessionTicket handshake message body parser.
pub fn parseNewSessionTicket(body: []const u8) hs.HandshakeError!ParsedNewSessionTicket {
    var r = hs.Reader.init(body);
    const lt_bytes = try r.readSlice(4);
    const aa_bytes = try r.readSlice(4);
    const nonce = try r.readVec8();
    const ticket = try r.readVec16();
    const ext_bytes = try r.readVec16();
    try r.expectEnd();
    if (ticket.len == 0) return hs.HandshakeError.DecodeError;

    // Validate extension framing.
    var er = hs.Reader.init(ext_bytes);
    while (er.remaining() > 0) {
        _ = try er.readU16();
        _ = try er.readVec16();
    }

    return .{
        .ticket_lifetime = std.mem.readInt(u32, lt_bytes[0..4], .big),
        .ticket_age_add = std.mem.readInt(u32, aa_bytes[0..4], .big),
        .ticket_nonce = nonce,
        .ticket = ticket,
    };
}

/// Bounded static server-side PSK ticket store (zero heap allocation).
pub const SessionCache = struct {
    pub const Entry = struct {
        in_use: bool = false,
        suite: ks.CipherSuite = .tls_aes_128_gcm_sha256,
        psk: ks.Secret = .{},
        ticket: [32]u8 = @splat(0),
        ticket_lifetime: u32 = 0,
        ticket_age_add: u32 = 0,
        issued_unix: i64 = 0,
        alpn: [max_alpn_len]u8 = @splat(0),
        alpn_len: usize = 0,
    };

    entries: [max_cache_entries]Entry = @splat(.{}),
    next_slot: usize = 0,
    nonce_counter: u64 = 1,

    pub fn issue(
        self: *SessionCache,
        provider: anytype,
        suite: ks.CipherSuite,
        res_master: *const ks.Secret,
        now_unix: i64,
        lifetime: u32,
        alpn: ?[]const u8,
        out_nst: []u8,
    ) (c.CryptoError || hs.HandshakeError)![]u8 {
        var ticket_id: [32]u8 = undefined;
        try provider.fillRandom(&ticket_id);
        var age_add_bytes: [4]u8 = undefined;
        try provider.fillRandom(&age_add_bytes);
        const age_add = std.mem.readInt(u32, &age_add_bytes, .big);

        var nonce: [8]u8 = undefined;
        std.mem.writeInt(u64, &nonce, self.nonce_counter, .big);
        self.nonce_counter +%= 1;

        var psk: ks.Secret = .{};
        try ks.deriveResumptionPsk(provider, suite.hashAlg(), res_master, &nonce, &psk);

        const slot = &self.entries[self.next_slot];
        self.next_slot = (self.next_slot + 1) % max_cache_entries;
        slot.psk.zeroize();
        c.secureZero(&slot.ticket);
        slot.in_use = true;
        slot.suite = suite;
        slot.psk = psk;
        slot.ticket = ticket_id;
        slot.ticket_lifetime = lifetime;
        slot.ticket_age_add = age_add;
        slot.issued_unix = now_unix;
        slot.alpn_len = 0;
        if (alpn) |proto| {
            const n = @min(proto.len, slot.alpn.len);
            @memcpy(slot.alpn[0..n], proto[0..n]);
            slot.alpn_len = n;
        }

        return try buildNewSessionTicket(lifetime, age_add, &nonce, &ticket_id, out_nst);
    }

    pub fn lookup(self: *const SessionCache, identity: []const u8, now_unix: i64) ?*const Entry {
        if (identity.len != 32) return null;
        for (&self.entries) |*e| {
            if (!e.in_use) continue;
            if (!c.constantTimeEql(&e.ticket, identity)) continue;
            if (e.ticket_lifetime == 0) return null;
            if (now_unix > 0 and e.issued_unix > 0) {
                if (now_unix < e.issued_unix) return null;
                const elapsed: u64 = @intCast(now_unix - e.issued_unix);
                if (elapsed > e.ticket_lifetime) return null;
            }
            return e;
        }
        return null;
    }

    pub fn zeroizeAll(self: *SessionCache) void {
        for (&self.entries) |*e| {
            e.psk.zeroize();
            c.secureZero(&e.ticket);
            c.secureZero(&e.alpn);
            e.alpn_len = 0;
            e.in_use = false;
        }
    }
};
