//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig freestanding RFC 6762 Multicast DNS (mDNS) and RFC 6763 DNS-SD
//! responder & browser: PTR/SRV/TXT/A/AAAA codecs, service enumeration
//! (`_services._dns-sd._udp.local`), announcements, goodbye (TTL=0), and
//! bounded static service discovery table. Zero heap allocation.

const std = @import("std");
const types = @import("types.zig");
const dns = @import("dns.zig");
const ipv6 = @import("ipv6.zig");

pub const mdns_port: u16 = 5353;
pub const ipv4_multicast: types.Ipv4Addr = types.Ipv4Addr.init(224, 0, 0, 251);
pub const ipv6_multicast: ipv6.Ipv6Addr = ipv6.Ipv6Addr.mdns_multicast;
pub const class_in: u16 = 1;
pub const class_flush_bit: u16 = 0x8000;
pub const qu_bit: u16 = 0x8000;
pub const default_ttl_s: u32 = 120;
pub const meta_service_type = "_services._dns-sd._udp.local";

pub const RType = enum(u16) {
    a = 1,
    ptr = 12,
    txt = 16,
    aaaa = 28,
    srv = 33,
    any = 255,
    _,
};

pub const TxtPair = struct {
    key: []const u8,
    value: []const u8,
};

/// Encode RFC 6763 Section 6 TXT record (`<len><key>=<val>` entries) into `out`.
pub fn encodeTxtPairs(out: []u8, pairs: []const TxtPair) types.Error!usize {
    if (pairs.len == 0) {
        if (out.len < 1) return error.BufferTooSmall;
        out[0] = 0; // Single empty string per RFC 6763 §6.1
        return 1;
    }
    var pos: usize = 0;
    for (pairs) |p| {
        const entry_len = p.key.len + (if (p.value.len > 0) 1 + p.value.len else 0);
        if (entry_len > 255) return error.MessageTooLarge;
        if (pos + 1 + entry_len > out.len) return error.BufferTooSmall;
        out[pos] = @intCast(entry_len);
        pos += 1;
        @memcpy(out[pos .. pos + p.key.len], p.key);
        pos += p.key.len;
        if (p.value.len > 0) {
            out[pos] = '=';
            pos += 1;
            @memcpy(out[pos .. pos + p.value.len], p.value);
            pos += p.value.len;
        }
    }
    return pos;
}

/// Look up a case-insensitive key in RFC 6763 wire-format TXT RDATA.
pub fn lookupTxtValue(txt_rdata: []const u8, key: []const u8) ?[]const u8 {
    var pos: usize = 0;
    while (pos < txt_rdata.len) {
        const slen: usize = txt_rdata[pos];
        pos += 1;
        if (pos + slen > txt_rdata.len) return null;
        const entry = txt_rdata[pos .. pos + slen];
        pos += slen;
        if (slen == 0) continue;
        if (std.mem.indexOfScalar(u8, entry, '=')) |eq| {
            if (eqlIgnoreCase(entry[0..eq], key)) return entry[eq + 1 ..];
        } else if (eqlIgnoreCase(entry, key)) {
            return "";
        }
    }
    return null;
}

pub const ServiceDef = struct {
    instance_name: []const u8, // e.g. "RA8-Board._http._tcp.local"
    service_type: []const u8, // e.g. "_http._tcp.local"
    port: u16,
    priority: u16 = 0,
    weight: u16 = 0,
    txt: []const TxtPair = &.{},
};

/// Bounded static RFC 6762 / RFC 6763 mDNS + DNS-SD Responder.
pub const MdnsResponder = struct {
    pub const max_services: usize = 4;

    const StoredService = struct {
        active: bool = false,
        inst_len: u8 = 0,
        inst: [128]u8 = @splat(0),
        stype_len: u8 = 0,
        stype: [64]u8 = @splat(0),
        port: u16 = 0,
        priority: u16 = 0,
        weight: u16 = 0,
        txt_len: u16 = 0,
        txt_wire: [256]u8 = @splat(0),
    };

    host_len: u8 = 0,
    host_name: [64]u8 = @splat(0),
    ipv4: types.Ipv4Addr = types.Ipv4Addr.unspecified,
    ipv6: ?ipv6.Ipv6Addr = null,
    services: [max_services]StoredService = @splat(.{}),

    pub fn init(host_name: []const u8, ip4: types.Ipv4Addr, ip6: ?ipv6.Ipv6Addr) types.Error!MdnsResponder {
        if (host_name.len == 0 or host_name.len > 64) return error.NameTooLong;
        var self: MdnsResponder = .{ .ipv4 = ip4, .ipv6 = ip6, .host_len = @intCast(host_name.len) };
        @memcpy(self.host_name[0..host_name.len], host_name);
        return self;
    }

    pub fn registerService(self: *MdnsResponder, def: ServiceDef) types.Error!usize {
        if (def.instance_name.len == 0 or def.instance_name.len > 128) return error.NameTooLong;
        if (def.service_type.len == 0 or def.service_type.len > 64) return error.NameTooLong;
        for (&self.services, 0..) |*slot, idx| {
            if (!slot.active) {
                slot.active = true;
                slot.inst_len = @intCast(def.instance_name.len);
                @memcpy(slot.inst[0..def.instance_name.len], def.instance_name);
                slot.stype_len = @intCast(def.service_type.len);
                @memcpy(slot.stype[0..def.service_type.len], def.service_type);
                slot.port = def.port;
                slot.priority = def.priority;
                slot.weight = def.weight;
                const tlen = try encodeTxtPairs(&slot.txt_wire, def.txt);
                slot.txt_len = @intCast(tlen);
                return idx;
            }
        }
        return error.SocketLimitReached;
    }

    /// Build unsolicited announcement (or TTL=0 goodbye when `goodbye == true`).
    pub fn buildAnnouncement(self: *const MdnsResponder, out: []u8, service_idx: usize, goodbye: bool) types.Error!usize {
        if (service_idx >= max_services or !self.services[service_idx].active) return error.InvalidHandle;
        const svc = &self.services[service_idx];
        const ttl: u32 = if (goodbye) 0 else default_ttl_s;

        if (out.len < dns.header_len) return error.BufferTooSmall;
        @memset(out[0..dns.header_len], 0);
        std.mem.writeInt(u16, out[2..4], 0x8400, .big); // QR=1, AA=1

        var pos: usize = dns.header_len;
        var ancount: u16 = 0;

        pos += try writePtrRr(out[pos..], svc.stype[0..svc.stype_len], svc.inst[0..svc.inst_len], ttl, false);
        ancount += 1;
        pos += try writeSrvRr(out[pos..], svc.inst[0..svc.inst_len], self.host_name[0..self.host_len], svc.priority, svc.weight, svc.port, ttl);
        ancount += 1;
        pos += try writeTxtRr(out[pos..], svc.inst[0..svc.inst_len], svc.txt_wire[0..svc.txt_len], ttl);
        ancount += 1;
        if (!self.ipv4.isUnspecified()) {
            pos += try writeARr(out[pos..], self.host_name[0..self.host_len], self.ipv4, ttl);
            ancount += 1;
        }
        if (self.ipv6) |ip6| {
            pos += try writeAaaaRr(out[pos..], self.host_name[0..self.host_len], ip6, ttl);
            ancount += 1;
        }
        std.mem.writeInt(u16, out[6..8], ancount, .big);
        return pos;
    }

    /// Parse an incoming mDNS query and build an authoritative response if any question matches.
    pub fn handleQuery(self: *const MdnsResponder, query_pkt: []const u8, out_resp: []u8) types.Error!?usize {
        if (query_pkt.len < dns.header_len) return error.MalformedPacket;
        const flags = std.mem.readInt(u16, query_pkt[2..4], .big);
        if ((flags & 0x8000) != 0) return null; // Ignore responses
        const qdcount = std.mem.readInt(u16, query_pkt[4..6], .big);
        if (qdcount == 0 or qdcount > 16) return null;

        if (out_resp.len < dns.header_len) return error.BufferTooSmall;
        @memset(out_resp[0..dns.header_len], 0);
        std.mem.writeInt(u16, out_resp[2..4], 0x8400, .big); // QR=1, AA=1

        var qpos: usize = dns.header_len;
        var out_pos: usize = dns.header_len;
        var ancount: u16 = 0;
        var name_buf: [dns.max_name_len]u8 = undefined;

        for (0..qdcount) |_| {
            const dec = try dns.decodeName(query_pkt, qpos, &name_buf);
            qpos = dec.next_offset;
            if (qpos + 4 > query_pkt.len) return error.MalformedPacket;
            const qtype: RType = @fromBackingInt(std.mem.readInt(u16, query_pkt[qpos..][0..2], .big));
            qpos += 4;
            const qname = name_buf[0..dec.name_len];

            // 1. Meta-query `_services._dns-sd._udp.local` (RFC 6763 Section 9).
            if (eqlIgnoreCase(qname, meta_service_type) and (qtype == .ptr or qtype == .any)) {
                for (&self.services) |*svc| {
                    if (!svc.active) continue;
                    out_pos += try writePtrRr(out_resp[out_pos..], meta_service_type, svc.stype[0..svc.stype_len], default_ttl_s, false);
                    ancount += 1;
                }
            }

            // 2. Service PTR / SRV / TXT queries.
            for (&self.services) |*svc| {
                if (!svc.active) continue;
                const stype = svc.stype[0..svc.stype_len];
                const inst = svc.inst[0..svc.inst_len];
                if (eqlIgnoreCase(qname, stype) and (qtype == .ptr or qtype == .any)) {
                    out_pos += try writePtrRr(out_resp[out_pos..], stype, inst, default_ttl_s, false);
                    out_pos += try writeSrvRr(out_resp[out_pos..], inst, self.host_name[0..self.host_len], svc.priority, svc.weight, svc.port, default_ttl_s);
                    out_pos += try writeTxtRr(out_resp[out_pos..], inst, svc.txt_wire[0..svc.txt_len], default_ttl_s);
                    ancount += 3;
                    if (!self.ipv4.isUnspecified()) {
                        out_pos += try writeARr(out_resp[out_pos..], self.host_name[0..self.host_len], self.ipv4, default_ttl_s);
                        ancount += 1;
                    }
                    if (self.ipv6) |ip6| {
                        out_pos += try writeAaaaRr(out_resp[out_pos..], self.host_name[0..self.host_len], ip6, default_ttl_s);
                        ancount += 1;
                    }
                } else if (eqlIgnoreCase(qname, inst)) {
                    if (qtype == .srv or qtype == .any) {
                        out_pos += try writeSrvRr(out_resp[out_pos..], inst, self.host_name[0..self.host_len], svc.priority, svc.weight, svc.port, default_ttl_s);
                        ancount += 1;
                    }
                    if (qtype == .txt or qtype == .any) {
                        out_pos += try writeTxtRr(out_resp[out_pos..], inst, svc.txt_wire[0..svc.txt_len], default_ttl_s);
                        ancount += 1;
                    }
                }
            }

            // 3. Host A / AAAA queries.
            const host = self.host_name[0..self.host_len];
            if (eqlIgnoreCase(qname, host)) {
                if (!self.ipv4.isUnspecified() and (qtype == .a or qtype == .any)) {
                    out_pos += try writeARr(out_resp[out_pos..], host, self.ipv4, default_ttl_s);
                    ancount += 1;
                }
                if (self.ipv6) |ip6| {
                    if (qtype == .aaaa or qtype == .any) {
                        out_pos += try writeAaaaRr(out_resp[out_pos..], host, ip6, default_ttl_s);
                        ancount += 1;
                    }
                }
            }
        }

        if (ancount == 0) return null;
        std.mem.writeInt(u16, out_resp[6..8], ancount, .big);
        return out_pos;
    }
};

/// Bounded static DNS-SD service discovery browser (zero heap alloc).
pub const MdnsBrowser = struct {
    pub const max_discovered: usize = 8;

    pub const DiscoveredService = struct {
        valid: bool = false,
        instance_len: u8 = 0,
        instance: [128]u8 = @splat(0),
        target_len: u8 = 0,
        target: [64]u8 = @splat(0),
        port: u16 = 0,
        ipv4: ?types.Ipv4Addr = null,
        ipv6: ?ipv6.Ipv6Addr = null,
        txt_len: u16 = 0,
        txt_wire: [256]u8 = @splat(0),
        expires_ms: u64 = 0,

        pub fn instanceName(self: *const DiscoveredService) []const u8 {
            return self.instance[0..self.instance_len];
        }

        pub fn targetHost(self: *const DiscoveredService) []const u8 {
            return self.target[0..self.target_len];
        }

        pub fn txtLookup(self: *const DiscoveredService, key: []const u8) ?[]const u8 {
            return lookupTxtValue(self.txt_wire[0..self.txt_len], key);
        }
    };

    entries: [max_discovered]DiscoveredService = @splat(.{}),

    pub fn buildBrowseQuery(out: []u8, service_type: []const u8, unicast_response: bool) types.Error!usize {
        if (out.len < dns.header_len + 8) return error.BufferTooSmall;
        @memset(out[0..dns.header_len], 0);
        std.mem.writeInt(u16, out[4..6], 1, .big); // QDCOUNT=1
        const qlen = try dns.encodeName(out[dns.header_len..], service_type);
        const pos = dns.header_len + qlen;
        if (pos + 4 > out.len) return error.BufferTooSmall;
        std.mem.writeInt(u16, out[pos..][0..2], @backingInt(RType.ptr), .big);
        const qclass: u16 = if (unicast_response) (class_in | qu_bit) else class_in;
        std.mem.writeInt(u16, out[pos + 2 ..][0..2], qclass, .big);
        return pos + 4;
    }

    pub fn ingestResponse(self: *MdnsBrowser, pkt: []const u8, now_ms: u64) types.Error!usize {
        if (pkt.len < dns.header_len) return error.MalformedPacket;
        const flags = std.mem.readInt(u16, pkt[2..4], .big);
        if ((flags & 0x8000) == 0) return 0; // Not a response

        const qdcount = std.mem.readInt(u16, pkt[4..6], .big);
        const total_rrs: usize = @min(
            @as(usize, std.mem.readInt(u16, pkt[6..8], .big)) +
                @as(usize, std.mem.readInt(u16, pkt[8..10], .big)) +
                @as(usize, std.mem.readInt(u16, pkt[10..12], .big)),
            64,
        );

        if (qdcount > 16) return error.MalformedPacket;
        var pos: usize = dns.header_len;
        for (0..qdcount) |_| {
            const dec = try dns.decodeName(pkt, pos, null);
            pos = dec.next_offset;
            if (pos + 4 > pkt.len) return error.MalformedPacket;
            pos += 4;
        }

        var name_buf: [dns.max_name_len]u8 = undefined;
        var target_buf: [dns.max_name_len]u8 = undefined;
        var records_seen: usize = 0;

        for (0..total_rrs) |_| {
            if (pos >= pkt.len) return error.MalformedPacket;
            const dec = try dns.decodeName(pkt, pos, &name_buf);
            pos = dec.next_offset;
            if (pos + 10 > pkt.len) return error.MalformedPacket;
            const rtype: RType = @fromBackingInt(std.mem.readInt(u16, pkt[pos..][0..2], .big));
            const ttl = std.mem.readInt(u32, pkt[pos + 4 ..][0..4], .big);
            const rdlen: usize = std.mem.readInt(u16, pkt[pos + 8 ..][0..2], .big);
            pos += 10;
            if (pos + rdlen > pkt.len) return error.MalformedPacket;
            const rdata = pkt[pos .. pos + rdlen];
            const rr_name = name_buf[0..dec.name_len];

            switch (rtype) {
                .ptr => {
                    const ptr_dec = try dns.decodeName(pkt, pos, &target_buf);
                    if (ptr_dec.next_offset != pos + rdlen) return error.MalformedPacket;
                    const inst = target_buf[0..ptr_dec.name_len];
                    if (ttl == 0) {
                        self.removeInstance(inst);
                    } else if (self.findOrAlloc(inst, now_ms)) |slot| {
                        slot.expires_ms = now_ms +| (@as(u64, ttl) * 1_000);
                    }
                    records_seen += 1;
                },
                .srv => {
                    if (rdlen >= 7) {
                        const port = std.mem.readInt(u16, rdata[4..6], .big);
                        const tgt = try dns.decodeName(pkt, pos + 6, &target_buf);
                        if (tgt.next_offset != pos + rdlen) return error.MalformedPacket;
                        if (ttl == 0) {
                            self.removeInstance(rr_name);
                        } else if (self.findOrAlloc(rr_name, now_ms)) |slot| {
                            slot.port = port;
                            const tlen = @min(tgt.name_len, slot.target.len);
                            slot.target_len = @intCast(tlen);
                            @memcpy(slot.target[0..tlen], target_buf[0..tlen]);
                            slot.expires_ms = now_ms +| (@as(u64, ttl) * 1_000);
                        }
                        records_seen += 1;
                    }
                },
                .txt => {
                    if (ttl == 0) {
                        self.removeInstance(rr_name);
                    } else if (self.findOrAlloc(rr_name, now_ms)) |slot| {
                        const tlen = @min(rdlen, slot.txt_wire.len);
                        slot.txt_len = @intCast(tlen);
                        @memcpy(slot.txt_wire[0..tlen], rdata[0..tlen]);
                    }
                    records_seen += 1;
                },
                .a => {
                    if (rdlen == 4) {
                        const ip4 = types.Ipv4Addr.fromBytes(rdata[0..4].*);
                        for (&self.entries) |*e| {
                            if (e.valid and eqlIgnoreCase(e.targetHost(), rr_name)) e.ipv4 = ip4;
                        }
                        records_seen += 1;
                    }
                },
                .aaaa => {
                    if (rdlen == 16) {
                        const ip6 = ipv6.Ipv6Addr.fromBytes(rdata[0..16].*);
                        for (&self.entries) |*e| {
                            if (e.valid and eqlIgnoreCase(e.targetHost(), rr_name)) e.ipv6 = ip6;
                        }
                        records_seen += 1;
                    }
                },
                else => {},
            }
            pos += rdlen;
        }
        return records_seen;
    }

    pub fn findByInstance(self: *const MdnsBrowser, instance: []const u8) ?*const DiscoveredService {
        for (&self.entries) |*e| {
            if (e.valid and eqlIgnoreCase(e.instanceName(), instance)) return e;
        }
        return null;
    }

    fn findOrAlloc(self: *MdnsBrowser, instance: []const u8, now_ms: u64) ?*DiscoveredService {
        if (instance.len == 0 or instance.len > 128) return null;
        for (&self.entries) |*e| {
            if (e.valid and eqlIgnoreCase(e.instanceName(), instance)) return e;
        }
        for (&self.entries) |*e| {
            if (!e.valid or (e.expires_ms != 0 and now_ms >= e.expires_ms)) {
                e.* = .{
                    .valid = true,
                    .instance_len = @intCast(instance.len),
                };
                @memcpy(e.instance[0..instance.len], instance);
                return e;
            }
        }
        return null;
    }

    fn removeInstance(self: *MdnsBrowser, instance: []const u8) void {
        for (&self.entries) |*e| {
            if (e.valid and eqlIgnoreCase(e.instanceName(), instance)) e.valid = false;
        }
    }
};

fn writeRrHeader(out: []u8, name: []const u8, rtype: RType, flush: bool, ttl: u32, rdlen: u16) types.Error!usize {
    const nlen = try dns.encodeName(out, name);
    if (nlen + 10 + rdlen > out.len) return error.BufferTooSmall;
    std.mem.writeInt(u16, out[nlen..][0..2], @backingInt(rtype), .big);
    const rclass: u16 = if (flush) (class_in | class_flush_bit) else class_in;
    std.mem.writeInt(u16, out[nlen + 2 ..][0..2], rclass, .big);
    std.mem.writeInt(u32, out[nlen + 4 ..][0..4], ttl, .big);
    std.mem.writeInt(u16, out[nlen + 8 ..][0..2], rdlen, .big);
    return nlen + 10;
}

fn writePtrRr(out: []u8, owner: []const u8, target: []const u8, ttl: u32, flush: bool) types.Error!usize {
    var tgt_wire: [dns.max_wire_name_len]u8 = undefined;
    const tlen = try dns.encodeName(&tgt_wire, target);
    const hlen = try writeRrHeader(out, owner, .ptr, flush, ttl, @intCast(tlen));
    @memcpy(out[hlen .. hlen + tlen], tgt_wire[0..tlen]);
    return hlen + tlen;
}

fn writeSrvRr(out: []u8, owner: []const u8, target: []const u8, prio: u16, weight: u16, port: u16, ttl: u32) types.Error!usize {
    var tgt_wire: [dns.max_wire_name_len]u8 = undefined;
    const tlen = try dns.encodeName(&tgt_wire, target);
    const rdlen: u16 = @intCast(6 + tlen);
    const hlen = try writeRrHeader(out, owner, .srv, true, ttl, rdlen);
    std.mem.writeInt(u16, out[hlen..][0..2], prio, .big);
    std.mem.writeInt(u16, out[hlen + 2 ..][0..2], weight, .big);
    std.mem.writeInt(u16, out[hlen + 4 ..][0..2], port, .big);
    @memcpy(out[hlen + 6 .. hlen + 6 + tlen], tgt_wire[0..tlen]);
    return hlen + 6 + tlen;
}

fn writeTxtRr(out: []u8, owner: []const u8, txt_wire: []const u8, ttl: u32) types.Error!usize {
    const hlen = try writeRrHeader(out, owner, .txt, true, ttl, @intCast(txt_wire.len));
    @memcpy(out[hlen .. hlen + txt_wire.len], txt_wire);
    return hlen + txt_wire.len;
}

fn writeARr(out: []u8, owner: []const u8, ip4: types.Ipv4Addr, ttl: u32) types.Error!usize {
    const hlen = try writeRrHeader(out, owner, .a, true, ttl, 4);
    @memcpy(out[hlen .. hlen + 4], &ip4.octets);
    return hlen + 4;
}

fn writeAaaaRr(out: []u8, owner: []const u8, ip6: ipv6.Ipv6Addr, ttl: u32) types.Error!usize {
    const hlen = try writeRrHeader(out, owner, .aaaa, true, ttl, 16);
    @memcpy(out[hlen .. hlen + 16], &ip6.bytes);
    return hlen + 16;
}

fn eqlIgnoreCase(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        const la = if (ca >= 'A' and ca <= 'Z') ca + 32 else ca;
        const lb = if (cb >= 'A' and cb <= 'Z') cb + 32 else cb;
        if (la != lb) return false;
    }
    return true;
}

const testing = std.testing;

test "mDNS + DNS-SD query/response, announcement, service discovery, and goodbye" {
    const ip4 = types.Ipv4Addr.init(192, 168, 1, 42);
    const ip6 = try ipv6.Ipv6Addr.parse("fe80::42");
    var resp = try MdnsResponder.init("ra8-bench.local", ip4, ip6);
    const svc_idx = try resp.registerService(.{
        .instance_name = "RA8-Bench._http._tcp.local",
        .service_type = "_http._tcp.local",
        .port = 8080,
        .txt = &.{
            .{ .key = "path", .value = "/api/v1" },
            .{ .key = "board", .value = "ek-ra8d2" },
        },
    });

    // Browser sends PTR query; Responder replies with PTR+SRV+TXT+A+AAAA.
    var qbuf: [256]u8 = undefined;
    const qlen = try MdnsBrowser.buildBrowseQuery(&qbuf, "_http._tcp.local", false);
    var rbuf: [1024]u8 = undefined;
    const rlen = (try resp.handleQuery(qbuf[0..qlen], &rbuf)).?;

    var browser: MdnsBrowser = .{};
    const rr_cnt = try browser.ingestResponse(rbuf[0..rlen], 1000);
    try testing.expect(rr_cnt >= 5);

    const found = browser.findByInstance("RA8-Bench._http._tcp.local").?;
    try testing.expectEqual(@as(u16, 8080), found.port);
    try testing.expectEqualStrings("ra8-bench.local", found.targetHost());
    try testing.expect(found.ipv4.?.eql(ip4));
    try testing.expect(found.ipv6.?.eql(ip6));
    try testing.expectEqualStrings("/api/v1", found.txtLookup("PATH").?);
    try testing.expectEqualStrings("ek-ra8d2", found.txtLookup("board").?);

    // Goodbye packet (TTL=0) evicts the discovered service.
    const glen = try resp.buildAnnouncement(&rbuf, svc_idx, true);
    _ = try browser.ingestResponse(rbuf[0..glen], 2000);
    try testing.expect(browser.findByInstance("RA8-Bench._http._tcp.local") == null);
}
