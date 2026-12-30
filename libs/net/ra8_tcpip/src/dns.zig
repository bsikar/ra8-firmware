//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RFC 1035 freestanding DNS stub resolver: wire-format label encoding,
//! bounded loop-safe name decompression, A/CNAME response parsing, static
//! positive TTL cache, and bounded pending query table with retries.

const std = @import("std");
const types = @import("types.zig");
const ipv6 = @import("ipv6.zig");

pub const dns_port: u16 = 53;
pub const header_len: usize = 12;
pub const max_name_len: usize = 253;
pub const max_wire_name_len: usize = 255;
pub const max_label_len: usize = 63;
pub const max_compression_jumps: usize = 16;

pub const QType = enum(u16) {
    a = 1,
    cname = 5,
    aaaa = 28,
    _,
};

pub const class_in: u16 = 1;

pub const Header = struct {
    id: u16,
    flags: u16,
    qdcount: u16,
    ancount: u16,
    nscount: u16,
    arcount: u16,

    pub fn isResponse(self: Header) bool {
        return (self.flags & 0x8000) != 0;
    }

    pub fn rcode(self: Header) u4 {
        return @truncate(self.flags & 0x000f);
    }
};

pub const ParsedResponse = struct {
    id: u16,
    rcode: u4,
    addr_count: usize,
    min_ttl_s: u32,
};

/// Encode a dotted DNS hostname into RFC 1035 length-prefixed wire format.
pub fn encodeName(out: []u8, name: []const u8) types.Error!usize {
    if (name.len == 0) return error.MalformedPacket;
    const trimmed = if (name[name.len - 1] == '.') name[0 .. name.len - 1] else name;
    if (trimmed.len == 0 or trimmed.len > max_name_len) return error.NameTooLong;

    var out_pos: usize = 0;
    var start: usize = 0;
    while (start < trimmed.len) {
        var end = start;
        while (end < trimmed.len and trimmed[end] != '.') : (end += 1) {}
        const label_len = end - start;
        if (label_len == 0 or label_len > max_label_len) return error.MalformedPacket;
        if (out_pos + 1 + label_len + 1 > out.len or out_pos + 1 + label_len + 1 > max_wire_name_len) {
            return error.BufferTooSmall;
        }
        out[out_pos] = @intCast(label_len);
        out_pos += 1;
        @memcpy(out[out_pos .. out_pos + label_len], trimmed[start..end]);
        out_pos += label_len;

        if (end == trimmed.len) break;
        start = end + 1;
        if (start == trimmed.len) return error.MalformedPacket;
    }

    if (out_pos >= out.len) return error.BufferTooSmall;
    out[out_pos] = 0;
    return out_pos + 1;
}

pub const DecodedName = struct {
    name_len: usize,
    next_offset: usize,
};

/// Decode an RFC 1035 domain name starting at `start_offset` in `packet`.
/// Follows compression pointers safely with a strict hop cap and offset bounds
/// so crafted circular pointers always return `error.CompressionLoop`.
pub fn decodeName(packet: []const u8, start_offset: usize, out_name: ?[]u8) types.Error!DecodedName {
    if (start_offset >= packet.len) return error.MalformedPacket;

    var pos: usize = start_offset;
    var next_offset: usize = start_offset;
    var jumped = false;
    var jumps: usize = 0;
    var out_pos: usize = 0;
    var total_wire_bytes: usize = 0;

    while (true) {
        if (pos >= packet.len) return error.MalformedPacket;
        const len_byte = packet[pos];

        if (len_byte == 0) {
            if (!jumped) next_offset = pos + 1;
            break;
        }

        if ((len_byte & 0xc0) == 0xc0) {
            if (pos + 1 >= packet.len) return error.MalformedPacket;
            const ptr: usize = (@as(usize, len_byte & 0x3f) << 8) | @as(usize, packet[pos + 1]);
            if (ptr >= packet.len) return error.MalformedPacket;
            if (!jumped) {
                next_offset = pos + 2;
                jumped = true;
            }
            jumps += 1;
            if (jumps > max_compression_jumps) return error.CompressionLoop;
            pos = ptr;
            continue;
        }

        if ((len_byte & 0xc0) != 0) return error.MalformedPacket;

        const label_len: usize = len_byte;
        if (label_len > max_label_len) return error.MalformedPacket;
        pos += 1;
        if (pos + label_len > packet.len) return error.MalformedPacket;

        total_wire_bytes += 1 + label_len;
        if (total_wire_bytes >= max_wire_name_len) return error.NameTooLong;

        if (out_name) |dst| {
            const need_dot: usize = if (out_pos > 0) 1 else 0;
            if (out_pos + need_dot + label_len > dst.len) return error.BufferTooSmall;
            if (need_dot == 1) {
                dst[out_pos] = '.';
                out_pos += 1;
            }
            @memcpy(dst[out_pos .. out_pos + label_len], packet[pos .. pos + label_len]);
            out_pos += label_len;
        } else {
            out_pos += (if (out_pos > 0) @as(usize, 1) else 0) + label_len;
        }

        pos += label_len;
    }

    return .{
        .name_len = out_pos,
        .next_offset = next_offset,
    };
}

/// Build a standard recursive DNS query (`RD=1`, `QDCOUNT=1`) for `hostname`.
pub fn buildQuery(out: []u8, id: u16, hostname: []const u8, qtype: QType) types.Error!usize {
    if (out.len < header_len + 6) return error.BufferTooSmall;
    std.mem.writeInt(u16, out[0..2], id, .big);
    std.mem.writeInt(u16, out[2..4], 0x0100, .big);
    std.mem.writeInt(u16, out[4..6], 1, .big);
    std.mem.writeInt(u16, out[6..8], 0, .big);
    std.mem.writeInt(u16, out[8..10], 0, .big);
    std.mem.writeInt(u16, out[10..12], 0, .big);

    const qname_len = try encodeName(out[header_len..], hostname);
    const tail = header_len + qname_len;
    if (tail + 4 > out.len) return error.BufferTooSmall;
    std.mem.writeInt(u16, out[tail..][0..2], @backingInt(qtype), .big);
    std.mem.writeInt(u16, out[tail + 2 ..][0..2], class_in, .big);
    return tail + 4;
}

/// Build a DNS A-record response packet (for host virtual-net mock DNS server).
pub fn buildResponseA(
    out: []u8,
    id: u16,
    hostname: []const u8,
    addr: types.Ipv4Addr,
    ttl_s: u32,
) types.Error!usize {
    if (out.len < header_len + 24) return error.BufferTooSmall;
    std.mem.writeInt(u16, out[0..2], id, .big);
    std.mem.writeInt(u16, out[2..4], 0x8180, .big);
    std.mem.writeInt(u16, out[4..6], 1, .big);
    std.mem.writeInt(u16, out[6..8], 1, .big);
    std.mem.writeInt(u16, out[8..10], 0, .big);
    std.mem.writeInt(u16, out[10..12], 0, .big);

    const qname_len = try encodeName(out[header_len..], hostname);
    var pos = header_len + qname_len;
    if (pos + 4 + 16 > out.len) return error.BufferTooSmall;
    std.mem.writeInt(u16, out[pos..][0..2], @backingInt(QType.a), .big);
    std.mem.writeInt(u16, out[pos + 2 ..][0..2], class_in, .big);
    pos += 4;

    std.mem.writeInt(u16, out[pos..][0..2], 0xc00c, .big);
    std.mem.writeInt(u16, out[pos + 2 ..][0..2], @backingInt(QType.a), .big);
    std.mem.writeInt(u16, out[pos + 4 ..][0..2], class_in, .big);
    std.mem.writeInt(u32, out[pos + 6 ..][0..4], ttl_s, .big);
    std.mem.writeInt(u16, out[pos + 10 ..][0..2], 4, .big);
    @memcpy(out[pos + 12 .. pos + 16], &addr.octets);
    return pos + 16;
}

/// Build a minimal single-answer `AAAA` DNS response packet (RFC 3596).
pub fn buildSingleAaaaResponse(
    out: []u8,
    id: u16,
    hostname: []const u8,
    addr: ipv6.Ipv6Addr,
    ttl_s: u32,
) types.Error!usize {
    if (out.len < header_len + 36) return error.BufferTooSmall;
    std.mem.writeInt(u16, out[0..2], id, .big);
    std.mem.writeInt(u16, out[2..4], 0x8180, .big);
    std.mem.writeInt(u16, out[4..6], 1, .big);
    std.mem.writeInt(u16, out[6..8], 1, .big);
    std.mem.writeInt(u16, out[8..10], 0, .big);
    std.mem.writeInt(u16, out[10..12], 0, .big);

    const qname_len = try encodeName(out[header_len..], hostname);
    var pos = header_len + qname_len;
    if (pos + 4 + 28 > out.len) return error.BufferTooSmall;
    std.mem.writeInt(u16, out[pos..][0..2], @backingInt(QType.aaaa), .big);
    std.mem.writeInt(u16, out[pos + 2 ..][0..2], class_in, .big);
    pos += 4;

    std.mem.writeInt(u16, out[pos..][0..2], 0xc00c, .big);
    std.mem.writeInt(u16, out[pos + 2 ..][0..2], @backingInt(QType.aaaa), .big);
    std.mem.writeInt(u16, out[pos + 4 ..][0..2], class_in, .big);
    std.mem.writeInt(u32, out[pos + 6 ..][0..4], ttl_s, .big);
    std.mem.writeInt(u16, out[pos + 10 ..][0..2], 16, .big);
    @memcpy(out[pos + 12 .. pos + 28], &addr.bytes);
    return pos + 28;
}

/// Parse a DNS response header and extract IPv4 `A` records into `out_addrs`.
pub fn parseResponse(
    packet: []const u8,
    expected_id: ?u16,
    out_addrs: []types.Ipv4Addr,
) types.Error!ParsedResponse {
    if (packet.len < header_len) return error.MalformedPacket;
    const hdr: Header = .{
        .id = std.mem.readInt(u16, packet[0..2], .big),
        .flags = std.mem.readInt(u16, packet[2..4], .big),
        .qdcount = std.mem.readInt(u16, packet[4..6], .big),
        .ancount = std.mem.readInt(u16, packet[6..8], .big),
        .nscount = std.mem.readInt(u16, packet[8..10], .big),
        .arcount = std.mem.readInt(u16, packet[10..12], .big),
    };

    if (!hdr.isResponse()) return error.MalformedPacket;
    if (expected_id) |want| {
        if (hdr.id != want) return error.MalformedPacket;
    }

    var pos: usize = header_len;
    if (hdr.qdcount > 16) return error.MalformedPacket;
    for (0..hdr.qdcount) |_| {
        const dec = try decodeName(packet, pos, null);
        pos = dec.next_offset;
        if (pos + 4 > packet.len) return error.MalformedPacket;
        pos += 4;
    }

    var addr_count: usize = 0;
    var min_ttl: u32 = std.math.maxInt(u32);
    const max_answers = @min(@as(usize, hdr.ancount), 64);
    for (0..max_answers) |_| {
        if (pos >= packet.len) return error.MalformedPacket;
        const dec = try decodeName(packet, pos, null);
        pos = dec.next_offset;
        if (pos + 10 > packet.len) return error.MalformedPacket;
        const rtype: QType = @fromBackingInt(@intCast(std.mem.readInt(u16, packet[pos..][0..2], .big)));
        const rclass = std.mem.readInt(u16, packet[pos + 2 ..][0..2], .big);
        const ttl = std.mem.readInt(u32, packet[pos + 4 ..][0..4], .big);
        const rdlength = std.mem.readInt(u16, packet[pos + 8 ..][0..2], .big);
        pos += 10;
        if (pos + rdlength > packet.len) return error.MalformedPacket;

        if (rtype == .a and rclass == class_in and rdlength == 4) {
            if (addr_count < out_addrs.len) {
                out_addrs[addr_count] = types.Ipv4Addr.fromBytes(packet[pos..][0..4].*);
                addr_count += 1;
            }
            if (ttl < min_ttl) min_ttl = ttl;
        } else if (rtype == .cname and rclass == class_in) {
            const cname_dec = try decodeName(packet, pos, null);
            if (cname_dec.next_offset != pos + rdlength) return error.MalformedPacket;
        }
        pos += rdlength;
    }

    return .{
        .id = hdr.id,
        .rcode = hdr.rcode(),
        .addr_count = addr_count,
        .min_ttl_s = if (addr_count > 0) min_ttl else 0,
    };
}

/// Parse a DNS response header and extract IPv6 `AAAA` records (RFC 3596).
pub fn parseResponseV6(
    packet: []const u8,
    expected_id: ?u16,
    out_addrs: []ipv6.Ipv6Addr,
) types.Error!ParsedResponse {
    if (packet.len < header_len) return error.MalformedPacket;
    const hdr: Header = .{
        .id = std.mem.readInt(u16, packet[0..2], .big),
        .flags = std.mem.readInt(u16, packet[2..4], .big),
        .qdcount = std.mem.readInt(u16, packet[4..6], .big),
        .ancount = std.mem.readInt(u16, packet[6..8], .big),
        .nscount = std.mem.readInt(u16, packet[8..10], .big),
        .arcount = std.mem.readInt(u16, packet[10..12], .big),
    };
    if (!hdr.isResponse()) return error.MalformedPacket;
    if (expected_id) |want| {
        if (hdr.id != want) return error.MalformedPacket;
    }

    var pos: usize = header_len;
    if (hdr.qdcount > 16) return error.MalformedPacket;
    for (0..hdr.qdcount) |_| {
        const dec = try decodeName(packet, pos, null);
        pos = dec.next_offset;
        if (pos + 4 > packet.len) return error.MalformedPacket;
        pos += 4;
    }

    var addr_count: usize = 0;
    var min_ttl: u32 = std.math.maxInt(u32);
    const max_answers = @min(@as(usize, hdr.ancount), 64);
    for (0..max_answers) |_| {
        if (pos >= packet.len) return error.MalformedPacket;
        const dec = try decodeName(packet, pos, null);
        pos = dec.next_offset;
        if (pos + 10 > packet.len) return error.MalformedPacket;
        const rtype: QType = @fromBackingInt(@intCast(std.mem.readInt(u16, packet[pos..][0..2], .big)));
        const rclass = std.mem.readInt(u16, packet[pos + 2 ..][0..2], .big);
        const ttl = std.mem.readInt(u32, packet[pos + 4 ..][0..4], .big);
        const rdlength = std.mem.readInt(u16, packet[pos + 8 ..][0..2], .big);
        pos += 10;
        if (pos + rdlength > packet.len) return error.MalformedPacket;

        if (rtype == .aaaa and rclass == class_in and rdlength == 16) {
            if (addr_count < out_addrs.len) {
                out_addrs[addr_count] = ipv6.Ipv6Addr.fromBytes(packet[pos..][0..16].*);
                addr_count += 1;
            }
            if (ttl < min_ttl) min_ttl = ttl;
        } else if (rtype == .cname and rclass == class_in) {
            const cname_dec = try decodeName(packet, pos, null);
            if (cname_dec.next_offset != pos + rdlength) return error.MalformedPacket;
        }
        pos += rdlength;
    }

    return .{
        .id = hdr.id,
        .rcode = hdr.rcode(),
        .addr_count = addr_count,
        .min_ttl_s = if (addr_count > 0) min_ttl else 0,
    };
}

pub const QueryStatusV6 = union(enum) {
    pending,
    resolved: ipv6.Ipv6Addr,
    failed: types.Error,
};

pub const QueryHandle = struct {
    index: u8,
    id: u16,
};

pub const QueryStatus = union(enum) {
    pending,
    resolved: types.Ipv4Addr,
    failed: types.Error,
};

pub const QueryTx = struct {
    len: usize,
};

/// Bounded static DNS stub resolver with retry pacing and positive TTL cache.
pub const DnsResolver = struct {
    pub const max_pending: usize = 4;
    pub const cache_size: usize = 8;
    pub const retry_interval_ms: u64 = 2_000;
    pub const max_retries: u8 = 3;

    const PendingQuery = struct {
        active: bool = false,
        done: bool = false,
        qtype: QType = .a,
        id: u16 = 0,
        name_len: u8 = 0,
        name: [max_name_len]u8 = @splat(0),
        sent_count: u8 = 0,
        last_tx_ms: u64 = 0,
        result_ip: ?types.Ipv4Addr = null,
        result_ip6: ?ipv6.Ipv6Addr = null,
        err: ?types.Error = null,
    };

    const CacheEntry = struct {
        valid: bool = false,
        name_len: u8 = 0,
        name: [max_name_len]u8 = @splat(0),
        ip: types.Ipv4Addr = types.Ipv4Addr.unspecified,
        expires_at_ms: u64 = 0,
    };

    const CacheEntryV6 = struct {
        valid: bool = false,
        name_len: u8 = 0,
        name: [max_name_len]u8 = @splat(0),
        ip: ipv6.Ipv6Addr = ipv6.Ipv6Addr.unspecified,
        expires_at_ms: u64 = 0,
    };

    /// Optional CSPRNG / TRNG fill hook used to randomize RFC 5452 DNS TXIDs.
    pub const EntropyFn = *const fn (ctx: ?*anyopaque, out: []u8) bool;

    pending: [max_pending]PendingQuery = @splat(.{}),
    cache: [cache_size]CacheEntry = @splat(.{}),
    cache_v6: [cache_size]CacheEntryV6 = @splat(.{}),
    next_id: u16 = 0,
    txid_secret: [16]u8 = @splat(0),
    txid_secret_ready: bool = false,
    txid_counter: u32 = 0,
    entropy_fn: ?EntropyFn = null,
    entropy_ctx: ?*anyopaque = null,
    next_cache_evict: usize = 0,
    next_cache_v6_evict: usize = 0,

    fn sipHash64(key: *const [16]u8, data: []const u8) u64 {
        var h = std.crypto.auth.siphash.SipHash64(2, 4).init(key);
        h.update(data);
        return h.finalInt();
    }

    fn deriveTxidKey(seed_id: u16) [16]u8 {
        var base: [16]u8 = @splat(0);
        std.mem.writeInt(u16, base[0..2], seed_id, .little);
        std.mem.writeInt(u16, base[2..4], ~seed_id, .little);
        std.mem.writeInt(u32, base[4..8], @as(u32, seed_id) *% 2654435761 ^ 0x5452_4E47, .little);
        const k0 = sipHash64(&base, "ra8_dns_txid_k0");
        const k1 = sipHash64(&base, "ra8_dns_txid_k1");
        var out: [16]u8 = undefined;
        std.mem.writeInt(u64, out[0..8], k0, .little);
        std.mem.writeInt(u64, out[8..16], k1, .little);
        return out;
    }

    pub fn init(seed_id: u16) DnsResolver {
        return .{
            .next_id = seed_id,
            .txid_secret = deriveTxidKey(seed_id),
            .txid_secret_ready = true,
        };
    }

    /// Install a CSPRNG / TRNG hook for RFC 5452 DNS query transaction IDs.
    pub fn setEntropyHook(self: *DnsResolver, cb: ?EntropyFn, ctx: ?*anyopaque) void {
        self.entropy_fn = cb;
        self.entropy_ctx = ctx;
        if (cb) |f| {
            var key: [16]u8 = @splat(0);
            if (f(ctx, &key)) {
                self.txid_secret = key;
                self.txid_secret_ready = true;
            }
        }
    }

    /// Install an explicit 128-bit SipHash-2-4 key for DNS TXID generation.
    pub fn setTxidSecret(self: *DnsResolver, secret: [16]u8) void {
        self.txid_secret = secret;
        self.txid_secret_ready = true;
    }

    fn isTxidActive(self: *const DnsResolver, id: u16) bool {
        for (&self.pending) |*p| {
            if (p.active and p.id == id) return true;
        }
        return false;
    }

    fn generateTxid(self: *DnsResolver, hostname: []const u8, qtype: QType, now_ms: u64) u16 {
        if (!self.txid_secret_ready) {
            self.txid_secret = deriveTxidKey(self.next_id);
            self.txid_secret_ready = true;
        }
        var attempt: usize = 0;
        while (attempt < max_pending + 8) : (attempt += 1) {
            self.txid_counter +%= 1;
            var candidate: u16 = 0;
            if (self.entropy_fn) |f| {
                var raw: [2]u8 = @splat(0);
                if (f(self.entropy_ctx, &raw)) {
                    candidate = std.mem.readInt(u16, &raw, .little);
                }
            }
            if (candidate == 0 or self.isTxidActive(candidate)) {
                var h = std.crypto.auth.siphash.SipHash64(2, 4).init(&self.txid_secret);
                var meta: [16]u8 = undefined;
                std.mem.writeInt(u16, meta[0..2], self.next_id, .little);
                std.mem.writeInt(u16, meta[2..4], @backingInt(qtype), .little);
                std.mem.writeInt(u32, meta[4..8], self.txid_counter, .little);
                std.mem.writeInt(u64, meta[8..16], now_ms, .little);
                h.update(&meta);
                h.update(hostname);
                const digest = h.finalInt();
                candidate = @truncate(digest ^ (digest >> 16) ^ (digest >> 32));
            }
            if (candidate == 0) candidate = 1;
            if (!self.isTxidActive(candidate)) {
                self.next_id = candidate;
                return candidate;
            }
        }
        self.txid_counter +%= 1;
        var fallback: u16 = @truncate(self.txid_counter ^ 0xA55A);
        if (fallback == 0) fallback = 1;
        while (self.isTxidActive(fallback)) {
            fallback +%= 1;
            if (fallback == 0) fallback = 1;
        }
        self.next_id = fallback;
        return fallback;
    }

    pub fn lookupCache(self: *const DnsResolver, hostname: []const u8, now_ms: u64) ?types.Ipv4Addr {
        for (&self.cache) |*entry| {
            if (!entry.valid) continue;
            if (now_ms >= entry.expires_at_ms) continue;
            if (asciiEqlIgnoreCase(entry.name[0..entry.name_len], hostname)) {
                return entry.ip;
            }
        }
        return null;
    }

    pub fn lookupCacheV6(self: *const DnsResolver, hostname: []const u8, now_ms: u64) ?ipv6.Ipv6Addr {
        for (&self.cache_v6) |*entry| {
            if (!entry.valid) continue;
            if (now_ms >= entry.expires_at_ms) continue;
            if (asciiEqlIgnoreCase(entry.name[0..entry.name_len], hostname)) {
                return entry.ip;
            }
        }
        return null;
    }

    pub fn startQuery(self: *DnsResolver, hostname: []const u8, now_ms: u64) types.Error!QueryHandle {
        return self.startQueryTyped(hostname, .a, now_ms);
    }

    pub fn startQueryAaaa(self: *DnsResolver, hostname: []const u8, now_ms: u64) types.Error!QueryHandle {
        return self.startQueryTyped(hostname, .aaaa, now_ms);
    }

    fn startQueryTyped(self: *DnsResolver, hostname: []const u8, qtype: QType, now_ms: u64) types.Error!QueryHandle {
        if (hostname.len == 0 or hostname.len > max_name_len) return error.NameTooLong;
        var probe_wire: [max_wire_name_len]u8 = undefined;
        _ = try encodeName(&probe_wire, hostname);

        for (&self.pending, 0..) |*slot, i| {
            if (!slot.active) {
                const id = self.generateTxid(hostname, qtype, now_ms);

                slot.* = .{
                    .active = true,
                    .done = false,
                    .qtype = qtype,
                    .id = id,
                    .name_len = @intCast(hostname.len),
                    .sent_count = 0,
                    .last_tx_ms = now_ms,
                };
                @memcpy(slot.name[0..hostname.len], hostname);

                if (qtype == .a) {
                    if (self.lookupCache(hostname, now_ms)) |cached_ip| {
                        slot.done = true;
                        slot.result_ip = cached_ip;
                    }
                } else if (qtype == .aaaa) {
                    if (self.lookupCacheV6(hostname, now_ms)) |cached_ip6| {
                        slot.done = true;
                        slot.result_ip6 = cached_ip6;
                    }
                }
                return .{ .index = @intCast(i), .id = id };
            }
        }
        return error.SocketLimitReached;
    }

    pub fn queryStatus(self: *const DnsResolver, handle: QueryHandle) types.Error!QueryStatus {
        const slot = try self.getSlotConst(handle);
        if (!slot.done) return .pending;
        if (slot.result_ip) |ip| return .{ .resolved = ip };
        return .{ .failed = slot.err orelse error.NoAnswer };
    }

    pub fn queryStatusV6(self: *const DnsResolver, handle: QueryHandle) types.Error!QueryStatusV6 {
        const slot = try self.getSlotConst(handle);
        if (!slot.done) return .pending;
        if (slot.result_ip6) |ip6| return .{ .resolved = ip6 };
        return .{ .failed = slot.err orelse error.NoAnswer };
    }

    pub fn releaseQuery(self: *DnsResolver, handle: QueryHandle) types.Error!void {
        const slot = try self.getSlotMut(handle);
        slot.active = false;
        slot.done = false;
    }

    /// Maximum TTL cached from any DNS response (24 hours) to prevent cache pinning.
    pub const max_cache_ttl_s: u32 = 86_400;

    fn responseMatchesQuestion(packet: []const u8, expected_name: []const u8, expected_qtype: QType) bool {
        if (packet.len < header_len) return false;
        const qdcount = std.mem.readInt(u16, packet[4..6], .big);
        if (qdcount != 1) return false;
        var qname_buf: [max_name_len]u8 = undefined;
        const dec = decodeName(packet, header_len, &qname_buf) catch return false;
        if (dec.next_offset + 4 > packet.len) return false;
        const qtype = std.mem.readInt(u16, packet[dec.next_offset..][0..2], .big);
        const qclass = std.mem.readInt(u16, packet[dec.next_offset + 2 ..][0..2], .big);
        if (qtype != @backingInt(expected_qtype) or qclass != class_in) return false;
        return asciiEqlIgnoreCase(qname_buf[0..dec.name_len], expected_name);
    }

    fn verifyAnswerOwners(packet: []const u8, expected_name: []const u8, expected_qtype: QType) bool {
        if (packet.len < header_len) return false;
        const qdcount = std.mem.readInt(u16, packet[4..6], .big);
        const ancount = std.mem.readInt(u16, packet[6..8], .big);
        var pos: usize = header_len;
        if (qdcount != 1) return false;
        const qdec = decodeName(packet, pos, null) catch return false;
        pos = qdec.next_offset + 4;
        if (pos > packet.len) return false;

        var target_buf: [max_name_len]u8 = undefined;
        if (expected_name.len > target_buf.len) return false;
        @memcpy(target_buf[0..expected_name.len], expected_name);
        var target_len: usize = expected_name.len;

        var matched_answer = false;
        const max_answers = @min(@as(usize, ancount), 64);
        for (0..max_answers) |_| {
            if (pos >= packet.len) return false;
            var owner_buf: [max_name_len]u8 = undefined;
            const odec = decodeName(packet, pos, &owner_buf) catch return false;
            pos = odec.next_offset;
            if (pos + 10 > packet.len) return false;
            const rtype = std.mem.readInt(u16, packet[pos..][0..2], .big);
            const rclass = std.mem.readInt(u16, packet[pos + 2 ..][0..2], .big);
            const rdlength = std.mem.readInt(u16, packet[pos + 8 ..][0..2], .big);
            pos += 10;
            if (pos + rdlength > packet.len) return false;

            const owner = owner_buf[0..odec.name_len];
            if (rclass == class_in and asciiEqlIgnoreCase(owner, target_buf[0..target_len])) {
                if (rtype == @backingInt(QType.cname)) {
                    var cname_buf: [max_name_len]u8 = undefined;
                    const cdec = decodeName(packet, pos, &cname_buf) catch return false;
                    if (cdec.next_offset != pos + rdlength) return false;
                    @memcpy(target_buf[0..cdec.name_len], cname_buf[0..cdec.name_len]);
                    target_len = cdec.name_len;
                } else if (rtype == @backingInt(expected_qtype)) {
                    matched_answer = true;
                }
            }
            pos += rdlength;
        }
        return matched_answer;
    }

    pub fn handleResponse(self: *DnsResolver, payload: []const u8, now_ms: u64) types.Error!bool {
        if (payload.len < header_len) return error.MalformedPacket;
        const resp_id = std.mem.readInt(u16, payload[0..2], .big);

        for (&self.pending) |*slot| {
            if (!slot.active or slot.done or slot.id != resp_id) continue;
            const qname = slot.name[0..slot.name_len];
            // RFC 5452: reject responses whose question section does not match the pending query.
            if (!responseMatchesQuestion(payload, qname, slot.qtype)) continue;

            if (slot.qtype == .aaaa) {
                var addrs6: [4]ipv6.Ipv6Addr = undefined;
                const parsed = try parseResponseV6(payload, resp_id, &addrs6);
                if (parsed.rcode == 0 and parsed.addr_count > 0 and !verifyAnswerOwners(payload, qname, .aaaa)) {
                    continue;
                }
                slot.done = true;
                if (parsed.rcode != 0 or parsed.addr_count == 0) {
                    slot.err = error.NoAnswer;
                    return true;
                }
                slot.result_ip6 = addrs6[0];
                if (parsed.min_ttl_s > 0) {
                    const capped_ttl_s = @min(parsed.min_ttl_s, max_cache_ttl_s);
                    const ttl_ms: u64 = @as(u64, capped_ttl_s) * 1_000;
                    self.insertCacheV6(qname, addrs6[0], now_ms +| ttl_ms);
                }
                return true;
            }
            var addrs: [4]types.Ipv4Addr = undefined;
            const parsed = try parseResponse(payload, resp_id, &addrs);
            if (parsed.rcode == 0 and parsed.addr_count > 0 and !verifyAnswerOwners(payload, qname, .a)) {
                continue;
            }
            slot.done = true;
            if (parsed.rcode != 0 or parsed.addr_count == 0) {
                slot.err = error.NoAnswer;
                return true;
            }
            slot.result_ip = addrs[0];
            if (parsed.min_ttl_s > 0) {
                const capped_ttl_s = @min(parsed.min_ttl_s, max_cache_ttl_s);
                const ttl_ms: u64 = @as(u64, capped_ttl_s) * 1_000;
                self.insertCache(qname, addrs[0], now_ms +| ttl_ms);
            }
            return true;
        }
        return false;
    }

    pub fn poll(self: *DnsResolver, out_payload: []u8, now_ms: u64) types.Error!?QueryTx {
        for (&self.pending) |*slot| {
            if (!slot.active or slot.done) continue;
            const due = (slot.sent_count == 0) or
                (now_ms >= slot.last_tx_ms and (now_ms - slot.last_tx_ms) >= retry_interval_ms);
            if (!due) continue;

            if (slot.sent_count >= max_retries) {
                slot.done = true;
                slot.err = error.Timeout;
                continue;
            }
            const len = try buildQuery(out_payload, slot.id, slot.name[0..slot.name_len], slot.qtype);
            slot.sent_count += 1;
            slot.last_tx_ms = now_ms;
            return .{ .len = len };
        }
        return null;
    }

    fn insertCacheV6(self: *DnsResolver, name: []const u8, ip: ipv6.Ipv6Addr, expires_at_ms: u64) void {
        if (name.len > max_name_len) return;
        for (&self.cache_v6) |*entry| {
            if (entry.valid and asciiEqlIgnoreCase(entry.name[0..entry.name_len], name)) {
                entry.ip = ip;
                entry.expires_at_ms = expires_at_ms;
                return;
            }
        }
        for (&self.cache_v6) |*entry| {
            if (!entry.valid) {
                entry.valid = true;
                entry.name_len = @intCast(name.len);
                @memcpy(entry.name[0..name.len], name);
                entry.ip = ip;
                entry.expires_at_ms = expires_at_ms;
                return;
            }
        }
        const victim = &self.cache_v6[self.next_cache_v6_evict];
        self.next_cache_v6_evict = (self.next_cache_v6_evict + 1) % cache_size;
        victim.valid = true;
        victim.name_len = @intCast(name.len);
        @memcpy(victim.name[0..name.len], name);
        victim.ip = ip;
        victim.expires_at_ms = expires_at_ms;
    }

    fn insertCache(self: *DnsResolver, name: []const u8, ip: types.Ipv4Addr, expires_at_ms: u64) void {
        if (name.len > max_name_len) return;
        for (&self.cache) |*entry| {
            if (entry.valid and asciiEqlIgnoreCase(entry.name[0..entry.name_len], name)) {
                entry.ip = ip;
                entry.expires_at_ms = expires_at_ms;
                return;
            }
        }
        for (&self.cache) |*entry| {
            if (!entry.valid) {
                entry.valid = true;
                entry.name_len = @intCast(name.len);
                @memcpy(entry.name[0..name.len], name);
                entry.ip = ip;
                entry.expires_at_ms = expires_at_ms;
                return;
            }
        }
        const victim = &self.cache[self.next_cache_evict];
        self.next_cache_evict = (self.next_cache_evict + 1) % cache_size;
        victim.valid = true;
        victim.name_len = @intCast(name.len);
        @memcpy(victim.name[0..name.len], name);
        victim.ip = ip;
        victim.expires_at_ms = expires_at_ms;
    }

    fn getSlotConst(self: *const DnsResolver, handle: QueryHandle) types.Error!*const PendingQuery {
        if (handle.index >= max_pending) return error.InvalidHandle;
        const slot = &self.pending[handle.index];
        if (!slot.active or slot.id != handle.id) return error.InvalidHandle;
        return slot;
    }

    fn getSlotMut(self: *DnsResolver, handle: QueryHandle) types.Error!*PendingQuery {
        if (handle.index >= max_pending) return error.InvalidHandle;
        const slot = &self.pending[handle.index];
        if (!slot.active or slot.id != handle.id) return error.InvalidHandle;
        return slot;
    }
};

fn asciiEqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la = if (ca >= 'A' and ca <= 'Z') ca + 32 else ca;
        const lb = if (cb >= 'A' and cb <= 'Z') cb + 32 else cb;
        if (la != lb) return false;
    }
    return true;
}

const testing = std.testing;

test "DNS AAAA query build, response parse, resolver state, and v6 TTL cache" {
    var resolver = DnsResolver.init(0x4200);
    const q = try resolver.startQueryAaaa("ipv6.example.org", 100);
    var qbuf: [256]u8 = undefined;
    const tx = (try resolver.poll(&qbuf, 100)).?;
    try testing.expect(tx.len > header_len);

    const want_ip6 = try ipv6.Ipv6Addr.parse("2001:db8:dead:beef::1");
    var rbuf: [256]u8 = undefined;
    const rlen = try buildSingleAaaaResponse(&rbuf, q.id, "ipv6.example.org", want_ip6, 120);
    try testing.expect(try resolver.handleResponse(rbuf[0..rlen], 150));

    switch (try resolver.queryStatusV6(q)) {
        .resolved => |got| try testing.expect(got.eql(want_ip6)),
        else => return error.TestUnexpectedResult,
    }
    try resolver.releaseQuery(q);

    // Second query within TTL hits v6 cache immediately.
    const q2 = try resolver.startQueryAaaa("IPV6.EXAMPLE.ORG", 5000);
    switch (try resolver.queryStatusV6(q2)) {
        .resolved => |got| try testing.expect(got.eql(want_ip6)),
        else => return error.TestUnexpectedResult,
    }
}

test "DNS TXID uses CSPRNG / SipHash hook instead of sequential 0x1000++" {
    const MockEntropy = struct {
        val: u16 = 0x71A3,
        calls: u32 = 0,
        fn fill(ctx_opt: ?*anyopaque, out: []u8) bool {
            const self: *@This() = @ptrCast(@alignCast(ctx_opt.?));
            self.calls += 1;
            for (out) |*b| {
                self.val = self.val *% 25173 +% 13849;
                b.* = @truncate(self.val >> 8);
            }
            return true;
        }
    };

    var resolver = DnsResolver.init(0);
    const q1 = try resolver.startQuery("a.example.org", 10);
    const q2 = try resolver.startQuery("b.example.org", 10);
    const q3 = try resolver.startQuery("c.example.org", 10);
    try testing.expect(q1.id != 0x1000);
    try testing.expect(q2.id != q1.id +% 1);
    try testing.expect(q3.id != q2.id +% 1);
    try testing.expect(q1.id != q2.id and q2.id != q3.id and q1.id != q3.id);
    try resolver.releaseQuery(q1);
    try resolver.releaseQuery(q2);
    try resolver.releaseQuery(q3);

    var ent = MockEntropy{};
    resolver.setEntropyHook(MockEntropy.fill, &ent);
    const qe = try resolver.startQuery("ent.example.org", 20);
    try testing.expect(ent.calls >= 2);
    try testing.expect(qe.id != 0);
    try resolver.releaseQuery(qe);
}

test "DNS handleResponse rejects mismatched QNAME/QTYPE/owner and caps cached TTL" {
    var resolver = DnsResolver.init(0x7700);
    const q = try resolver.startQuery("api.example.org", 100);
    var qbuf: [256]u8 = undefined;
    _ = try resolver.poll(&qbuf, 100);

    // 1. Response with matching TXID but wrong QNAME must be ignored (slot stays pending).
    var bad_buf: [256]u8 = undefined;
    const bad_len = try buildResponseA(&bad_buf, q.id, "evil.example.org", types.Ipv4Addr.init(1, 2, 3, 4), 300);
    try testing.expect(!(try resolver.handleResponse(bad_buf[0..bad_len], 120)));
    switch (try resolver.queryStatus(q)) {
        .pending => {},
        else => return error.TestUnexpectedResult,
    }

    // 2. Matching response with excessive TTL (u32 max) is accepted and TTL is capped at max_cache_ttl_s.
    var good_buf: [256]u8 = undefined;
    const want_ip = types.Ipv4Addr.init(93, 184, 216, 34);
    const good_len = try buildResponseA(&good_buf, q.id, "api.example.org", want_ip, std.math.maxInt(u32));
    try testing.expect(try resolver.handleResponse(good_buf[0..good_len], 1000));
    switch (try resolver.queryStatus(q)) {
        .resolved => |ip| try testing.expect(ip.eql(want_ip)),
        else => return error.TestUnexpectedResult,
    }
    try resolver.releaseQuery(q);

    // Cache hit at t = 1000 + max_cache_ttl_s*1000 - 1, expired at t = 1000 + max_cache_ttl_s*1000 + 1.
    const cap_ms: u64 = @as(u64, DnsResolver.max_cache_ttl_s) * 1_000;
    try testing.expect(resolver.lookupCache("api.example.org", 1000 + cap_ms - 1) != null);
    try testing.expect(resolver.lookupCache("api.example.org", 1000 + cap_ms + 1) == null);
}
