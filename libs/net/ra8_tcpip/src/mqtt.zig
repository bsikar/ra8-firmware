//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig freestanding MQTT 3.1.1 and MQTT 5.0 client:
//! QoS 0/1/2 (full 4-step PUBREC/PUBREL/PUBCOMP + deduplication), keep-alive
//! PINGREQ/PINGRESP, Last Will & Testament (LWT), v5 properties, and pluggable
//! `StreamTransport` (plain TCP or TLS). Zero heap allocation.

const std = @import("std");
const types = @import("types.zig");
const transport_mod = @import("transport.zig");

pub const Version = enum(u8) {
    v3_1_1 = 4,
    v5_0 = 5,
};

pub const QoS = enum(u2) {
    at_most_once = 0,
    at_least_once = 1,
    exactly_once = 2,
};

pub const PacketType = enum(u4) {
    connect = 1,
    connack = 2,
    publish = 3,
    puback = 4,
    pubrec = 5,
    pubrel = 6,
    pubcomp = 7,
    subscribe = 8,
    suback = 9,
    unsubscribe = 10,
    unsuback = 11,
    pingreq = 12,
    pingresp = 13,
    disconnect = 14,
    _,
};

// MQTT 5.0 Property Identifiers (OASIS MQTT v5.0 Section 2.2.2.2).
pub const prop_payload_format: u8 = 0x01;
pub const prop_message_expiry: u8 = 0x02;
pub const prop_content_type: u8 = 0x03;
pub const prop_session_expiry: u8 = 0x11;
pub const prop_server_keep_alive: u8 = 0x13;
pub const prop_will_delay: u8 = 0x18;
pub const prop_receive_max: u8 = 0x21;
pub const prop_topic_alias_max: u8 = 0x22;
pub const prop_user_property: u8 = 0x26;

pub const Will = struct {
    topic: []const u8,
    payload: []const u8,
    qos: QoS = .at_most_once,
    retain: bool = false,
    delay_interval_s: ?u32 = null, // MQTT 5.0 Will Delay Interval
};

pub const ConnectConfig = struct {
    version: Version = .v5_0,
    client_id: []const u8,
    clean_session: bool = true,
    keep_alive_s: u16 = 60,
    username: ?[]const u8 = null,
    password: ?[]const u8 = null,
    will: ?Will = null,
    session_expiry_s: ?u32 = null,
    receive_maximum: ?u16 = null,
};

pub const ConnAck = struct {
    session_present: bool,
    reason_code: u8,
    server_keep_alive_s: ?u16 = null,
};

pub const PublishMsg = struct {
    dup: bool = false,
    qos: QoS = .at_most_once,
    retain: bool = false,
    packet_id: u16 = 0,
    topic: []const u8,
    payload: []const u8,
};

pub const DecodedPacket = union(enum) {
    connack: ConnAck,
    publish: PublishMsg,
    puback: struct { packet_id: u16, reason: u8 },
    pubrec: struct { packet_id: u16, reason: u8 },
    pubrel: struct { packet_id: u16, reason: u8 },
    pubcomp: struct { packet_id: u16, reason: u8 },
    suback: struct { packet_id: u16, reason: u8 },
    unsuback: struct { packet_id: u16, reason: u8 },
    pingreq,
    pingresp,
    disconnect: struct { reason: u8 },
};

pub const DecodedResult = struct {
    packet: DecodedPacket,
    consumed: usize,
};

/// Encode MQTT Variable Byte Integer (1..4 bytes, max 268,435,455).
pub fn encodeVarInt(out: []u8, value: u32) types.Error!usize {
    if (value > 268_435_455) return error.MessageTooLarge;
    var x = value;
    var pos: usize = 0;
    while (true) {
        if (pos >= out.len or pos >= 4) return error.BufferTooSmall;
        var encoded: u8 = @truncate(x & 0x7f);
        x >>= 7;
        if (x > 0) encoded |= 0x80;
        out[pos] = encoded;
        pos += 1;
        if (x == 0) break;
    }
    return pos;
}

/// Decode MQTT Variable Byte Integer. Returns `null` if incomplete; rejects >4 bytes.
pub fn decodeVarInt(buf: []const u8) types.Error!?struct { value: u32, len: usize } {
    var mult: u32 = 1;
    var val: u32 = 0;
    for (0..4) |i| {
        if (i >= buf.len) return null;
        const b = buf[i];
        val += @as(u32, b & 0x7f) * mult;
        if ((b & 0x80) == 0) return .{ .value = val, .len = i + 1 };
        if (i == 3) return error.MalformedPacket; // 5th byte forbidden!
        mult *= 128;
    }
    return error.MalformedPacket;
}

fn writeUtf8(out: []u8, pos: *usize, s: []const u8) types.Error!void {
    if (s.len > 65535) return error.MessageTooLarge;
    if (out.len < pos.* or out.len - pos.* < 2 + s.len) return error.BufferTooSmall;
    std.mem.writeInt(u16, out[pos.*..][0..2], @intCast(s.len), .big);
    pos.* += 2;
    @memcpy(out[pos.* .. pos.* + s.len], s);
    pos.* += s.len;
}

fn readUtf8(buf: []const u8, pos: *usize) types.Error![]const u8 {
    if (buf.len < pos.* or buf.len - pos.* < 2) return error.MalformedPacket;
    const len: usize = std.mem.readInt(u16, buf[pos.*..][0..2], .big);
    pos.* += 2;
    if (len > buf.len - pos.*) return error.MalformedPacket;
    const slice = buf[pos.* .. pos.* + len];
    pos.* += len;
    return slice;
}

fn varIntLen(value: u32) types.Error!usize {
    if (value > 268_435_455) return error.MessageTooLarge;
    if (value < 128) return 1;
    if (value < 16_384) return 2;
    if (value < 2_097_152) return 3;
    return 4;
}

fn utf8FieldLen(s: []const u8) types.Error!usize {
    if (s.len > 65535) return error.MessageTooLarge;
    return 2 + s.len;
}

fn startPacket(out: []u8, first_byte: u8, rem_len: usize) types.Error!usize {
    if (rem_len > 268_435_455) return error.MessageTooLarge;
    const vlen = try varIntLen(@intCast(rem_len));
    const total = 1 + vlen + rem_len;
    if (out.len < total) return error.BufferTooSmall;
    out[0] = first_byte;
    _ = try encodeVarInt(out[1 .. 1 + vlen], @intCast(rem_len));
    return 1 + vlen;
}

fn finishPacket(out: []u8, first_byte: u8, body: []const u8) types.Error!usize {
    const pos = try startPacket(out, first_byte, body.len);
    @memcpy(out[pos .. pos + body.len], body);
    return pos + body.len;
}

/// Encode an MQTT 3.1.1 or MQTT 5.0 `CONNECT` control packet directly into `out`.
pub fn encodeConnect(out: []u8, cfg: ConnectConfig) types.Error!usize {
    var rem_len: usize = 10; // "MQTT" (6) + version (1) + flags (1) + keep_alive (2)
    var plen: usize = 0;
    if (cfg.version == .v5_0) {
        if (cfg.session_expiry_s != null) plen += 5;
        if (cfg.receive_maximum != null) plen += 3;
        rem_len += 1 + plen;
    }
    rem_len += try utf8FieldLen(cfg.client_id);
    var wplen: usize = 0;
    if (cfg.will) |w| {
        if (cfg.version == .v5_0) {
            if (w.delay_interval_s != null) wplen += 5;
            rem_len += 1 + wplen;
        }
        rem_len += try utf8FieldLen(w.topic);
        rem_len += try utf8FieldLen(w.payload);
    }
    if (cfg.username) |u| rem_len += try utf8FieldLen(u);
    if (cfg.password) |p| rem_len += try utf8FieldLen(p);

    var pos = try startPacket(out, @as(u8, @backingInt(PacketType.connect)) << 4, rem_len);
    try writeUtf8(out, &pos, "MQTT");
    out[pos] = @backingInt(cfg.version);
    pos += 1;

    var flags: u8 = 0;
    if (cfg.clean_session) flags |= 0x02;
    if (cfg.will) |w| {
        flags |= 0x04;
        flags |= (@as(u8, @backingInt(w.qos)) << 3);
        if (w.retain) flags |= 0x20;
    }
    if (cfg.password != null) flags |= 0x40;
    if (cfg.username != null) flags |= 0x80;
    out[pos] = flags;
    pos += 1;

    std.mem.writeInt(u16, out[pos..][0..2], cfg.keep_alive_s, .big);
    pos += 2;

    if (cfg.version == .v5_0) {
        out[pos] = @intCast(plen);
        pos += 1;
        if (cfg.session_expiry_s) |exp| {
            out[pos] = prop_session_expiry;
            std.mem.writeInt(u32, out[pos + 1 ..][0..4], exp, .big);
            pos += 5;
        }
        if (cfg.receive_maximum) |rmax| {
            out[pos] = prop_receive_max;
            std.mem.writeInt(u16, out[pos + 1 ..][0..2], rmax, .big);
            pos += 3;
        }
    }

    try writeUtf8(out, &pos, cfg.client_id);
    if (cfg.will) |w| {
        if (cfg.version == .v5_0) {
            out[pos] = @intCast(wplen);
            pos += 1;
            if (w.delay_interval_s) |d| {
                out[pos] = prop_will_delay;
                std.mem.writeInt(u32, out[pos + 1 ..][0..4], d, .big);
                pos += 5;
            }
        }
        try writeUtf8(out, &pos, w.topic);
        try writeUtf8(out, &pos, w.payload);
    }
    if (cfg.username) |u| try writeUtf8(out, &pos, u);
    if (cfg.password) |p| try writeUtf8(out, &pos, p);
    return pos;
}

/// Encode an MQTT 3.1.1 or 5.0 `PUBLISH` packet directly into `out`.
pub fn encodePublish(out: []u8, version: Version, msg: PublishMsg) types.Error!usize {
    const topic_len = try utf8FieldLen(msg.topic);
    if (msg.qos != .at_most_once and msg.packet_id == 0) return error.MalformedPacket;
    const pid_len: usize = if (msg.qos != .at_most_once) 2 else 0;
    const props_len: usize = if (version == .v5_0) 1 else 0;
    const rem_len = std.math.add(usize, topic_len + pid_len + props_len, msg.payload.len) catch
        return error.MessageTooLarge;

    const hdr_byte: u8 = (@as(u8, @backingInt(PacketType.publish)) << 4) |
        (@as(u8, @intFromBool(msg.dup)) << 3) |
        (@as(u8, @backingInt(msg.qos)) << 1) |
        @as(u8, @intFromBool(msg.retain));
    var pos = try startPacket(out, hdr_byte, rem_len);
    try writeUtf8(out, &pos, msg.topic);
    if (msg.qos != .at_most_once) {
        std.mem.writeInt(u16, out[pos..][0..2], msg.packet_id, .big);
        pos += 2;
    }
    if (version == .v5_0) {
        out[pos] = 0; // 0-length properties
        pos += 1;
    }
    @memcpy(out[pos .. pos + msg.payload.len], msg.payload);
    pos += msg.payload.len;
    return pos;
}

/// Encode a 2-byte ACK control packet (`PUBACK`, `PUBREC`, `PUBREL`, `PUBCOMP`).
pub fn encodePacketIdAck(out: []u8, ptype: PacketType, packet_id: u16) types.Error!usize {
    const flags: u8 = if (ptype == .pubrel) 0x02 else 0x00;
    var body: [2]u8 = undefined;
    std.mem.writeInt(u16, &body, packet_id, .big);
    return finishPacket(out, (@as(u8, @backingInt(ptype)) << 4) | flags, &body);
}

pub fn encodeSubscribe(
    out: []u8,
    version: Version,
    packet_id: u16,
    topic_filter: []const u8,
    qos: QoS,
) types.Error!usize {
    const topic_len = try utf8FieldLen(topic_filter);
    const props_len: usize = if (version == .v5_0) 1 else 0;
    const rem_len = 2 + props_len + topic_len + 1;
    var pos = try startPacket(out, (@as(u8, @backingInt(PacketType.subscribe)) << 4) | 0x02, rem_len);
    std.mem.writeInt(u16, out[pos..][0..2], packet_id, .big);
    pos += 2;
    if (version == .v5_0) {
        out[pos] = 0; // 0-length properties
        pos += 1;
    }
    try writeUtf8(out, &pos, topic_filter);
    out[pos] = @backingInt(qos);
    pos += 1;
    return pos;
}

pub fn encodeUnsubscribe(
    out: []u8,
    version: Version,
    packet_id: u16,
    topic_filter: []const u8,
) types.Error!usize {
    const topic_len = try utf8FieldLen(topic_filter);
    const props_len: usize = if (version == .v5_0) 1 else 0;
    const rem_len = 2 + props_len + topic_len;
    var pos = try startPacket(out, (@as(u8, @backingInt(PacketType.unsubscribe)) << 4) | 0x02, rem_len);
    std.mem.writeInt(u16, out[pos..][0..2], packet_id, .big);
    pos += 2;
    if (version == .v5_0) {
        out[pos] = 0;
        pos += 1;
    }
    try writeUtf8(out, &pos, topic_filter);
    return pos;
}

pub fn encodePingReq(out: []u8) types.Error!usize {
    return finishPacket(out, @as(u8, @backingInt(PacketType.pingreq)) << 4, &.{});
}

pub fn encodeDisconnect(out: []u8, version: Version, reason_code: u8) types.Error!usize {
    if (version == .v5_0 and reason_code != 0) {
        const body = [_]u8{reason_code};
        return finishPacket(out, @as(u8, @backingInt(PacketType.disconnect)) << 4, &body);
    }
    return finishPacket(out, @as(u8, @backingInt(PacketType.disconnect)) << 4, &.{});
}

/// Decode one MQTT 3.1.1 / 5.0 control packet from `buf`. Returns `null` if incomplete.
pub fn decodePacket(buf: []const u8, version: Version) types.Error!?DecodedResult {
    if (buf.len < 2) return null;
    const ptype: PacketType = @fromBackingInt(@as(u4, @truncate(buf[0] >> 4)));
    const flags: u4 = @truncate(buf[0] & 0x0f);
    const varint = (try decodeVarInt(buf[1..])) orelse return null;
    const header_len = 1 + varint.len;
    const rem_len: usize = @intCast(varint.value);
    if (buf.len < header_len or buf.len - header_len < rem_len) return null;
    const total = header_len + rem_len;
    const body = buf[header_len..total];

    const pkt: DecodedPacket = switch (ptype) {
        .connack => blk: {
            if (body.len < 2) return error.MalformedPacket;
            var server_ka: ?u16 = null;
            if (version == .v5_0 and body.len > 2) {
                const pv = (try decodeVarInt(body[2..])) orelse return error.MalformedPacket;
                if (pv.len > body.len - 2) return error.MalformedPacket;
                const pstart = 2 + pv.len;
                const plen: usize = @intCast(pv.value);
                if (plen > body.len - pstart) return error.MalformedPacket;
                server_ka = parseConnAckKeepAlive(body[pstart .. pstart + plen]);
            }
            break :blk .{ .connack = .{
                .session_present = (body[0] & 0x01) != 0,
                .reason_code = body[1],
                .server_keep_alive_s = server_ka,
            } };
        },
        .publish => blk: {
            const qos_raw: u2 = @truncate((flags >> 1) & 0x03);
            if (qos_raw == 3) return error.MalformedPacket;
            const qos: QoS = @fromBackingInt(@intCast(qos_raw));
            var pos: usize = 0;
            const topic = try readUtf8(body, &pos);
            var pid: u16 = 0;
            if (qos != .at_most_once) {
                if (body.len - pos < 2) return error.MalformedPacket;
                pid = std.mem.readInt(u16, body[pos..][0..2], .big);
                pos += 2;
            }
            if (version == .v5_0) {
                const pv = (try decodeVarInt(body[pos..])) orelse return error.MalformedPacket;
                const plen: usize = @intCast(pv.value);
                if (pv.len > body.len - pos or plen > body.len - pos - pv.len) return error.MalformedPacket;
                pos += pv.len + plen;
            }
            break :blk .{ .publish = .{
                .dup = (flags & 0x08) != 0,
                .qos = qos,
                .retain = (flags & 0x01) != 0,
                .packet_id = pid,
                .topic = topic,
                .payload = body[pos..],
            } };
        },
        .puback, .pubrec, .pubrel, .pubcomp => blk: {
            if (body.len < 2) return error.MalformedPacket;
            const pid = std.mem.readInt(u16, body[0..2], .big);
            const reason: u8 = if (body.len >= 3) body[2] else 0;
            break :blk switch (ptype) {
                .puback => .{ .puback = .{ .packet_id = pid, .reason = reason } },
                .pubrec => .{ .pubrec = .{ .packet_id = pid, .reason = reason } },
                .pubrel => .{ .pubrel = .{ .packet_id = pid, .reason = reason } },
                .pubcomp => .{ .pubcomp = .{ .packet_id = pid, .reason = reason } },
                else => unreachable,
            };
        },
        .suback => blk: {
            if (body.len < 3) return error.MalformedPacket;
            const pid = std.mem.readInt(u16, body[0..2], .big);
            var pos: usize = 2;
            if (version == .v5_0) {
                const pv = (try decodeVarInt(body[pos..])) orelse return error.MalformedPacket;
                const plen: usize = @intCast(pv.value);
                if (pv.len > body.len - pos or plen > body.len - pos - pv.len) return error.MalformedPacket;
                pos += pv.len + plen;
            }
            if (pos >= body.len) return error.MalformedPacket;
            break :blk .{ .suback = .{ .packet_id = pid, .reason = body[pos] } };
        },
        .unsuback => blk: {
            if (body.len < 2) return error.MalformedPacket;
            const pid = std.mem.readInt(u16, body[0..2], .big);
            const reason: u8 = if (body.len >= 3) body[body.len - 1] else 0;
            break :blk .{ .unsuback = .{ .packet_id = pid, .reason = reason } };
        },
        .pingreq => .pingreq,
        .pingresp => .pingresp,
        .disconnect => .{ .disconnect = .{ .reason = if (body.len >= 1) body[0] else 0 } },
        else => return error.UnsupportedProtocol,
    };

    return .{ .packet = pkt, .consumed = total };
}

fn parseConnAckKeepAlive(props: []const u8) ?u16 {
    var pos: usize = 0;
    while (pos < props.len) {
        const id = props[pos];
        pos += 1;
        switch (id) {
            prop_server_keep_alive => {
                if (props.len - pos < 2) return null;
                return std.mem.readInt(u16, props[pos..][0..2], .big);
            },
            prop_payload_format => {
                if (props.len - pos < 1) return null;
                pos += 1;
            },
            prop_receive_max, prop_topic_alias_max => {
                if (props.len - pos < 2) return null;
                pos += 2;
            },
            prop_session_expiry, prop_message_expiry, prop_will_delay => {
                if (props.len - pos < 4) return null;
                pos += 4;
            },
            else => return null,
        }
    }
    return null;
}

/// Stateful freestanding MQTT 3.1.1 / 5.0 client with QoS 0/1/2 & keep-alive.
pub const MqttClient = struct {
    pub const max_inflight: usize = 8;

    pub const State = enum {
        disconnected,
        connecting,
        connected,
        failed,
    };

    pub const OutboundStage = enum {
        empty,
        await_puback,
        await_pubrec,
        await_pubcomp,
    };

    const OutboundSlot = struct {
        stage: OutboundStage = .empty,
        packet_id: u16 = 0,
        last_tx_ms: u64 = 0,
    };

    const InboundQos2Slot = struct {
        active: bool = false,
        packet_id: u16 = 0,
    };

    pub const ReceivedMessage = struct {
        topic_len: usize = 0,
        payload_len: usize = 0,
        qos: QoS = .at_most_once,
        retain: bool = false,
        topic: [128]u8 = @splat(0),
        payload: [512]u8 = @splat(0),

        pub fn topicSlice(self: *const ReceivedMessage) []const u8 {
            return self.topic[0..self.topic_len];
        }

        pub fn payloadSlice(self: *const ReceivedMessage) []const u8 {
            return self.payload[0..self.payload_len];
        }
    };

    state: State = .disconnected,
    version: Version = .v5_0,
    stream: ?transport_mod.StreamTransport = null,
    keep_alive_ms: u64 = 60_000,
    last_tx_ms: u64 = 0,
    ping_outstanding: bool = false,
    ping_sent_ms: u64 = 0,
    next_packet_id: u16 = 1,
    outbound: [max_inflight]OutboundSlot = @splat(.{}),
    inbound_qos2: [max_inflight]InboundQos2Slot = @splat(.{}),
    rx_buf: [2048]u8 = @splat(0),
    rx_len: usize = 0,
    tx_buf: [1536]u8 = @splat(0),
    last_error: ?types.Error = null,

    pub fn connect(
        self: *MqttClient,
        stream: transport_mod.StreamTransport,
        cfg: ConnectConfig,
        now_ms: u64,
    ) types.Error!void {
        self.version = cfg.version;
        self.stream = stream;
        self.keep_alive_ms = @as(u64, cfg.keep_alive_s) * 1_000;
        self.rx_len = 0;
        self.ping_outstanding = false;
        self.last_error = null;
        const len = try encodeConnect(&self.tx_buf, cfg);
        try stream.writeAll(self.tx_buf[0..len]);
        self.last_tx_ms = now_ms;
        self.state = .connecting;
    }

    pub fn publish(
        self: *MqttClient,
        topic: []const u8,
        payload: []const u8,
        qos: QoS,
        retain: bool,
        now_ms: u64,
    ) types.Error!u16 {
        if (self.state != .connected) return error.NotConnected;
        const stream = self.stream orelse return error.NotConnected;
        var pid: u16 = 0;
        const stage: OutboundStage = if (qos == .at_least_once) .await_puback else .await_pubrec;
        if (qos != .at_most_once) {
            pid = self.takePacketId();
            try self.trackOutbound(pid, stage, now_ms);
        }
        errdefer if (qos != .at_most_once) self.completeOutbound(pid, stage);
        const len = try encodePublish(&self.tx_buf, self.version, .{
            .qos = qos,
            .retain = retain,
            .packet_id = pid,
            .topic = topic,
            .payload = payload,
        });
        try stream.writeAll(self.tx_buf[0..len]);
        self.last_tx_ms = now_ms;
        return pid;
    }

    pub fn subscribe(self: *MqttClient, topic_filter: []const u8, qos: QoS, now_ms: u64) types.Error!u16 {
        if (self.state != .connected) return error.NotConnected;
        const stream = self.stream orelse return error.NotConnected;
        const pid = self.takePacketId();
        const len = try encodeSubscribe(&self.tx_buf, self.version, pid, topic_filter, qos);
        try stream.writeAll(self.tx_buf[0..len]);
        self.last_tx_ms = now_ms;
        return pid;
    }

    pub fn disconnect(self: *MqttClient, reason_code: u8) types.Error!void {
        var send_err: ?types.Error = null;
        if (self.stream) |stream| {
            defer stream.close();
            if (encodeDisconnect(&self.tx_buf, self.version, reason_code)) |len| {
                stream.writeAll(self.tx_buf[0..len]) catch |err| {
                    send_err = err;
                };
            } else |err| {
                send_err = err;
            }
        }
        self.stream = null;
        if (send_err) |err| {
            self.last_error = err;
            self.state = .failed;
            return err;
        }
        self.state = .disconnected;
    }

    pub fn inflightCount(self: *const MqttClient) usize {
        var n: usize = 0;
        for (&self.outbound) |*s| {
            if (s.stage != .empty) n += 1;
        }
        return n;
    }

    /// Poll transport RX and keep-alive timer. Returns `true` if a new application
    /// PUBLISH message was written into `msg_out`.
    pub fn poll(self: *MqttClient, now_ms: u64, msg_out: ?*ReceivedMessage) types.Error!bool {
        const stream = self.stream orelse return false;

        // Read available bytes into RX buffer.
        if (self.rx_len < self.rx_buf.len) {
            const n = stream.read(self.rx_buf[self.rx_len..]) catch |err| {
                self.state = .failed;
                self.last_error = err;
                return err;
            };
            if (n > self.rx_buf.len - self.rx_len) {
                self.state = .failed;
                self.last_error = error.BufferTooSmall;
                return error.BufferTooSmall;
            }
            self.rx_len += n;
        }

        // Decode at most one packet per poll so callers observe every PUBLISH.
        if (self.rx_len >= 2) {
            if (try decodePacket(self.rx_buf[0..self.rx_len], self.version)) |res| {
                const delivered = try self.handlePacket(stream, res.packet, now_ms, msg_out);
                const rem = self.rx_len - res.consumed;
                if (rem > 0) std.mem.copyForwards(u8, self.rx_buf[0..rem], self.rx_buf[res.consumed..self.rx_len]);
                self.rx_len = rem;
                return delivered;
            }
        }

        // Keep-alive timer check.
        if (self.state == .connected and self.keep_alive_ms > 0) {
            if (self.ping_outstanding) {
                if (now_ms >= self.ping_sent_ms and (now_ms - self.ping_sent_ms) >= self.keep_alive_ms) {
                    self.state = .failed;
                    self.last_error = error.Timeout;
                    return error.Timeout;
                }
            } else if (now_ms >= self.last_tx_ms and (now_ms - self.last_tx_ms) >= self.keep_alive_ms) {
                const plen = try encodePingReq(&self.tx_buf);
                try stream.writeAll(self.tx_buf[0..plen]);
                self.last_tx_ms = now_ms;
                self.ping_outstanding = true;
                self.ping_sent_ms = now_ms;
            }
        }
        return false;
    }

    fn handlePacket(
        self: *MqttClient,
        stream: transport_mod.StreamTransport,
        pkt: DecodedPacket,
        now_ms: u64,
        msg_out: ?*ReceivedMessage,
    ) types.Error!bool {
        switch (pkt) {
            .connack => |ca| {
                if (ca.reason_code != 0) {
                    self.state = .failed;
                    self.last_error = error.ConnectionRefused;
                    return error.ConnectionRefused;
                }
                if (ca.server_keep_alive_s) |ska| self.keep_alive_ms = @as(u64, ska) * 1_000;
                self.state = .connected;
            },
            .pingresp => {
                self.ping_outstanding = false;
            },
            .puback => |pa| {
                self.completeOutbound(pa.packet_id, .await_puback);
            },
            .pubrec => |pr| {
                if (self.advanceOutboundToPubComp(pr.packet_id, now_ms)) {
                    const len = try encodePacketIdAck(&self.tx_buf, .pubrel, pr.packet_id);
                    try stream.writeAll(self.tx_buf[0..len]);
                    self.last_tx_ms = now_ms;
                }
            },
            .pubcomp => |pc| {
                self.completeOutbound(pc.packet_id, .await_pubcomp);
            },
            .publish => |pub_msg| {
                switch (pub_msg.qos) {
                    .at_most_once => return copyInbound(pub_msg, msg_out),
                    .at_least_once => {
                        const len = try encodePacketIdAck(&self.tx_buf, .puback, pub_msg.packet_id);
                        try stream.writeAll(self.tx_buf[0..len]);
                        self.last_tx_ms = now_ms;
                        return copyInbound(pub_msg, msg_out);
                    },
                    .exactly_once => {
                        const is_new = self.recordInboundQos2(pub_msg.packet_id);
                        const len = try encodePacketIdAck(&self.tx_buf, .pubrec, pub_msg.packet_id);
                        try stream.writeAll(self.tx_buf[0..len]);
                        self.last_tx_ms = now_ms;
                        // Exactly-once: deliver only on first receipt, never on duplicate!
                        if (is_new) return copyInbound(pub_msg, msg_out);
                    },
                }
            },
            .pubrel => |pr| {
                self.clearInboundQos2(pr.packet_id);
                const len = try encodePacketIdAck(&self.tx_buf, .pubcomp, pr.packet_id);
                try stream.writeAll(self.tx_buf[0..len]);
                self.last_tx_ms = now_ms;
            },
            .disconnect => {
                self.state = .disconnected;
            },
            else => {},
        }
        return false;
    }

    fn copyInbound(pub_msg: PublishMsg, msg_out: ?*ReceivedMessage) bool {
        if (msg_out) |dst| {
            const tlen = @min(pub_msg.topic.len, dst.topic.len);
            const plen = @min(pub_msg.payload.len, dst.payload.len);
            @memcpy(dst.topic[0..tlen], pub_msg.topic[0..tlen]);
            @memcpy(dst.payload[0..plen], pub_msg.payload[0..plen]);
            dst.topic_len = tlen;
            dst.payload_len = plen;
            dst.qos = pub_msg.qos;
            dst.retain = pub_msg.retain;
            return true;
        }
        return false;
    }

    fn takePacketId(self: *MqttClient) u16 {
        const id = self.next_packet_id;
        self.next_packet_id = if (id == 65535) 1 else id + 1;
        return id;
    }

    fn trackOutbound(self: *MqttClient, pid: u16, stage: OutboundStage, now_ms: u64) types.Error!void {
        for (&self.outbound) |*s| {
            if (s.stage == .empty) {
                s.* = .{ .stage = stage, .packet_id = pid, .last_tx_ms = now_ms };
                return;
            }
        }
        return error.QueueFull;
    }

    fn completeOutbound(self: *MqttClient, pid: u16, expected: OutboundStage) void {
        for (&self.outbound) |*s| {
            if (s.stage == expected and s.packet_id == pid) {
                s.stage = .empty;
                return;
            }
        }
    }

    fn advanceOutboundToPubComp(self: *MqttClient, pid: u16, now_ms: u64) bool {
        for (&self.outbound) |*s| {
            if (s.stage == .await_pubrec and s.packet_id == pid) {
                s.stage = .await_pubcomp;
                s.last_tx_ms = now_ms;
                return true;
            }
        }
        return false;
    }

    fn recordInboundQos2(self: *MqttClient, pid: u16) bool {
        for (&self.inbound_qos2) |*s| {
            if (s.active and s.packet_id == pid) return false; // Duplicate!
        }
        for (&self.inbound_qos2) |*s| {
            if (!s.active) {
                s.* = .{ .active = true, .packet_id = pid };
                return true;
            }
        }
        return true;
    }

    fn clearInboundQos2(self: *MqttClient, pid: u16) void {
        for (&self.inbound_qos2) |*s| {
            if (s.active and s.packet_id == pid) {
                s.active = false;
                return;
            }
        }
    }
};

const testing = std.testing;

test "MQTT Variable Byte Integer codec and 5-byte malformed rejection" {
    var buf: [4]u8 = undefined;
    const n1 = try encodeVarInt(&buf, 16384);
    try testing.expectEqual(@as(usize, 3), n1);
    const d1 = (try decodeVarInt(buf[0..n1])).?;
    try testing.expectEqual(@as(u32, 16384), d1.value);

    const bad = [_]u8{ 0x80, 0x80, 0x80, 0x80, 0x01 };
    try testing.expectError(error.MalformedPacket, decodeVarInt(&bad));
}

test "MQTT 5.0 CONNECT with LWT, QoS 0/1/2 handshakes, deduplication, and keep-alive over TLS pipe" {
    var pipe = transport_mod.MemoryPipe(4096).init(true);
    var cli_end = pipe.endA();
    var brk_end = pipe.endB();
    const cli_transport = cli_end.transport();
    const brk_transport = brk_end.transport();

    var client: MqttClient = .{};
    try client.connect(cli_transport, .{
        .version = .v5_0,
        .client_id = "ra8d2-node-01",
        .keep_alive_s = 10,
        .username = "ra8",
        .password = "secret",
        .will = .{
            .topic = "devices/ra8/status",
            .payload = "offline",
            .qos = .at_least_once,
            .retain = true,
            .delay_interval_s = 5,
        },
        .session_expiry_s = 300,
    }, 1000);
    try testing.expect(cli_transport.isEncrypted());

    // Drain CONNECT at broker side and send MQTT 5.0 CONNACK (success, 0-len props).
    var brk_rx: [512]u8 = undefined;
    const clen = try brk_transport.read(&brk_rx);
    try testing.expectEqual(@as(u8, 0x10), brk_rx[0]);
    try testing.expect(clen > 20);
    try brk_transport.writeAll(&.{ 0x20, 0x03, 0x00, 0x00, 0x00 });
    _ = try client.poll(1010, null);
    try testing.expectEqual(MqttClient.State.connected, client.state);

    // Outbound QoS 2 publish: PUBLISH -> PUBREC -> PUBREL -> PUBCOMP.
    const pid = try client.publish("telemetry/temp", "24.5C", .exactly_once, false, 1020);
    try testing.expectEqual(@as(usize, 1), client.inflightCount());
    _ = try brk_transport.read(&brk_rx); // consume PUBLISH

    var ack_buf: [16]u8 = undefined;
    const prec_len = try encodePacketIdAck(&ack_buf, .pubrec, pid);
    try brk_transport.writeAll(ack_buf[0..prec_len]);
    _ = try client.poll(1030, null);
    const prel_n = try brk_transport.read(&brk_rx);
    try testing.expectEqual(@as(u8, 0x62), brk_rx[0]); // PUBREL with required 0x02 flags
    try testing.expectEqual(@as(usize, 4), prel_n);

    const pcomp_len = try encodePacketIdAck(&ack_buf, .pubcomp, pid);
    try brk_transport.writeAll(ack_buf[0..pcomp_len]);
    _ = try client.poll(1040, null);
    try testing.expectEqual(@as(usize, 0), client.inflightCount());

    // Inbound QoS 2 deduplication: deliver once even if broker sends duplicate PUBLISH.
    var pub_wire: [128]u8 = undefined;
    const plen = try encodePublish(&pub_wire, .v5_0, .{
        .qos = .exactly_once,
        .packet_id = 77,
        .topic = "cmd/led",
        .payload = "on",
    });
    try brk_transport.writeAll(pub_wire[0..plen]);
    var rx_msg: MqttClient.ReceivedMessage = .{};
    try testing.expect(try client.poll(1050, &rx_msg));
    try testing.expectEqualStrings("cmd/led", rx_msg.topicSlice());
    try testing.expectEqualStrings("on", rx_msg.payloadSlice());

    // Duplicate PUBLISH with same packet_id 77 must NOT re-deliver!
    try brk_transport.writeAll(pub_wire[0..plen]);
    try testing.expect(!(try client.poll(1060, &rx_msg)));

    // Keep-alive timer fires PINGREQ at +10s.
    _ = try brk_transport.read(&brk_rx); // drain PUBRECs
    _ = try client.poll(11_100, null);
    try testing.expect(client.ping_outstanding);
    const ping_n = try brk_transport.read(&brk_rx);
    try testing.expectEqualSlices(u8, &.{ 0xc0, 0x00 }, brk_rx[0..ping_n]);
    try brk_transport.writeAll(&.{ 0xd0, 0x00 }); // PINGRESP
    _ = try client.poll(11_120, null);
    try testing.expect(!client.ping_outstanding);

    try client.disconnect(0x00);
    try testing.expectEqual(MqttClient.State.disconnected, client.state);
    try testing.expect(client.stream == null);
    const disc_n = try brk_transport.read(&brk_rx);
    try testing.expectEqual(@as(u8, 0xe0), brk_rx[0]);
    try testing.expect(disc_n >= 2);
}

test "MQTT disconnect propagates transport write errors while closing stream" {
    const FailingStream = struct {
        closed: bool = false,
        const vtable: transport_mod.StreamTransport.VTable = .{
            .read = readImpl,
            .write = writeImpl,
            .close = closeImpl,
            .isEncrypted = isEncryptedImpl,
        };
        fn transport(self: *@This()) transport_mod.StreamTransport {
            return .{ .ctx = self, .vtable = &vtable };
        }
        fn readImpl(_: *anyopaque, _: []u8) types.Error!usize {
            return 0;
        }
        fn writeImpl(_: *anyopaque, _: []const u8) types.Error!usize {
            return error.NotConnected;
        }
        fn closeImpl(ctx: *anyopaque) void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.closed = true;
        }
        fn isEncryptedImpl(_: *anyopaque) bool {
            return false;
        }
    };

    var fs: FailingStream = .{};
    var client: MqttClient = .{};
    client.stream = fs.transport();
    client.state = .connected;

    try testing.expectError(error.NotConnected, client.disconnect(0x00));
    try testing.expect(fs.closed);
    try testing.expect(client.stream == null);
    try testing.expectEqual(MqttClient.State.failed, client.state);
    try testing.expectEqual(@as(?types.Error, error.NotConnected), client.last_error);
}

test "MQTT v5 decode rejects oversized property lengths and truncated props" {
    const bad_pub = [_]u8{ 0x30, 0x07, 0x00, 0x01, 'a', 0xff, 0xff, 0xff, 0x7f };
    try testing.expectError(error.MalformedPacket, decodePacket(&bad_pub, .v5_0));
    const bad_sub = [_]u8{ 0x90, 0x06, 0x00, 0x01, 0xff, 0xff, 0xff, 0x7f };
    try testing.expectError(error.MalformedPacket, decodePacket(&bad_sub, .v5_0));
    const trunc_ca = [_]u8{ 0x20, 0x05, 0x00, 0x00, 0x02, prop_session_expiry, 0x01 };
    const res = (try decodePacket(&trunc_ca, .v5_0)).?;
    try testing.expectEqual(@as(?u16, null), res.packet.connack.server_keep_alive_s);
    var pipe = transport_mod.MemoryPipe(64).init(false);
    var end_a = pipe.endA();
    var client: MqttClient = .{ .state = .connected, .stream = end_a.transport() };
    const huge: [2000]u8 = @splat('x');
    try testing.expectError(error.BufferTooSmall, client.publish("t", &huge, .at_least_once, false, 1));
    try testing.expectEqual(@as(usize, 0), client.inflightCount());
}

test "MQTT direct-write encoders handle multi-byte remaining length and exact bounds" {
    const big_payload: [200]u8 = @splat('Z');
    var wire: [256]u8 = undefined;
    const n = try encodePublish(&wire, .v5_0, .{
        .qos = .at_least_once,
        .packet_id = 42,
        .topic = "sensors/temp",
        .payload = &big_payload,
    });
    try testing.expectError(error.BufferTooSmall, encodePublish(wire[0 .. n - 1], .v5_0, .{
        .qos = .at_least_once,
        .packet_id = 42,
        .topic = "sensors/temp",
        .payload = &big_payload,
    }));
    const dec = (try decodePacket(wire[0..n], .v5_0)).?;
    try testing.expectEqual(n, dec.consumed);
    try testing.expectEqualStrings("sensors/temp", dec.packet.publish.topic);
    try testing.expectEqualSlices(u8, &big_payload, dec.packet.publish.payload);
    try testing.expectEqual(@as(u16, 42), dec.packet.publish.packet_id);
    const sn = try encodeSubscribe(&wire, .v3_1_1, 7, "a/b", .at_least_once);
    try testing.expectEqual(@as(usize, 10), sn);
    const un = try encodeUnsubscribe(&wire, .v5_0, 8, "a/b");
    try testing.expectEqual(@as(usize, 10), un);
}
