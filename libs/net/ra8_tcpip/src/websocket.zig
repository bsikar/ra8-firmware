//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig freestanding RFC 6455 WebSocket client & server implementation:
//! HTTP/1.1 Upgrade handshake (SHA-1 + Base64 Sec-WebSocket-Accept),
//! 7/16/64-bit wire framing, strict client/server masking enforcement,
//! fragmented message reassembly, interleaved Ping/Pong/Close, and UTF-8 checks.

const std = @import("std");
const types = @import("types.zig");

pub const ws_guid = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11";

pub const Role = enum { client, server };

pub const Opcode = enum(u4) {
    continuation = 0x0,
    text = 0x1,
    binary = 0x2,
    close = 0x8,
    ping = 0x9,
    pong = 0xA,
    _,

    pub fn isControl(self: Opcode) bool {
        return (@backingInt(self) & 0x08) != 0;
    }

    pub fn isKnown(self: Opcode) bool {
        return switch (self) {
            .continuation, .text, .binary, .close, .ping, .pong => true,
            else => false,
        };
    }
};

pub const CloseCode = enum(u16) {
    normal = 1000,
    going_away = 1001,
    protocol_error = 1002,
    unsupported_data = 1003,
    invalid_payload = 1007,
    policy_violation = 1008,
    message_too_big = 1009,
    internal_error = 1011,
};

pub const FrameHeader = struct {
    fin: bool = true,
    rsv: u3 = 0,
    opcode: Opcode,
    masked: bool = false,
    mask_key: [4]u8 = .{ 0, 0, 0, 0 },
    payload_len: u64 = 0,
};

pub const DecodedFrame = struct {
    header: FrameHeader,
    payload_len: usize,
    frame_bytes: usize,
};

/// Compute RFC 6455 `Sec-WebSocket-Accept` = Base64(SHA-1(key || GUID)).
pub fn computeAcceptKey(client_key_b64: []const u8, out_b64: *[28]u8) void {
    var hasher = std.crypto.hash.Sha1.init(.{});
    hasher.update(client_key_b64);
    hasher.update(ws_guid);
    var digest: [20]u8 = undefined;
    hasher.final(&digest);
    _ = std.base64.standard.Encoder.encode(out_b64, &digest);
}

/// Encode 16 random bytes into a 24-byte Base64 `Sec-WebSocket-Key`.
pub fn encodeClientKey(nonce16: [16]u8, out_b64: *[24]u8) void {
    _ = std.base64.standard.Encoder.encode(out_b64, &nonce16);
}

/// Format an RFC 6455 client HTTP Upgrade request.
fn hasCtlOrWs(s: []const u8) bool {
    for (s) |ch| {
        if (ch <= 0x20 or ch >= 0x7f) return true;
    }
    return false;
}

fn hasCrLf(s: []const u8) bool {
    for (s) |ch| {
        if (ch == '\r' or ch == '\n') return true;
    }
    return false;
}

pub fn buildClientHandshake(
    out: []u8,
    host: []const u8,
    path: []const u8,
    client_key_b64: []const u8,
    subprotocol: ?[]const u8,
) types.Error!usize {
    if (host.len == 0 or path.len == 0 or client_key_b64.len == 0) return error.MalformedPacket;
    if (hasCtlOrWs(host) or hasCtlOrWs(path) or hasCtlOrWs(client_key_b64)) return error.MalformedPacket;
    if (subprotocol) |sp| {
        if (hasCrLf(sp)) return error.MalformedPacket;
    }
    var pos: usize = 0;
    try append(out, &pos, "GET ");
    try append(out, &pos, path);
    try append(out, &pos, " HTTP/1.1\r\nHost: ");
    try append(out, &pos, host);
    try append(out, &pos, "\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: ");
    try append(out, &pos, client_key_b64);
    try append(out, &pos, "\r\nSec-WebSocket-Version: 13\r\n");
    if (subprotocol) |sp| {
        try append(out, &pos, "Sec-WebSocket-Protocol: ");
        try append(out, &pos, sp);
        try append(out, &pos, "\r\n");
    }
    try append(out, &pos, "\r\n");
    return pos;
}

/// Validate a server `101 Switching Protocols` response against `client_key_b64`.
/// Returns header byte length if complete and valid, or `null` if incomplete.
pub fn validateServerHandshake(resp: []const u8, client_key_b64: []const u8) types.Error!?usize {
    const end_idx = std.mem.indexOf(u8, resp, "\r\n\r\n") orelse return null;
    const head = resp[0..end_idx];
    const first_crlf = std.mem.indexOf(u8, head, "\r\n") orelse return error.MalformedPacket;
    const status = head[0..first_crlf];
    if (!std.mem.eql(u8, status, "HTTP/1.1 101") and !std.mem.startsWith(u8, status, "HTTP/1.1 101 ")) return error.InvalidState;

    var expected_accept: [28]u8 = undefined;
    computeAcceptKey(client_key_b64, &expected_accept);

    var saw_upgrade = false;
    var saw_conn = false;
    var saw_accept = false;
    var pos: usize = first_crlf + 2;
    while (pos < head.len) {
        const next = std.mem.indexOfPos(u8, head, pos, "\r\n") orelse head.len;
        const line = head[pos..next];
        pos = if (next < head.len) next + 2 else head.len;
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        const name = std.mem.trim(u8, line[0..colon], " \t");
        const val = std.mem.trim(u8, line[colon + 1 ..], " \t");
        if (eqlI(name, "upgrade") and eqlI(val, "websocket")) saw_upgrade = true;
        if (eqlI(name, "connection") and containsI(val, "upgrade")) saw_conn = true;
        if (eqlI(name, "sec-websocket-accept") and std.mem.eql(u8, val, &expected_accept)) saw_accept = true;
    }

    if (!saw_upgrade or !saw_conn or !saw_accept) return error.MalformedPacket;
    return end_idx + 4;
}

pub const ClientHandshake = struct {
    path: []const u8,
    key: []const u8,
    subprotocol: ?[]const u8 = null,
    header_bytes: usize,
};

/// Parse a client RFC 6455 HTTP Upgrade request on the server side.
pub fn parseClientHandshake(req: []const u8) types.Error!?ClientHandshake {
    const end_idx = std.mem.indexOf(u8, req, "\r\n\r\n") orelse return null;
    const head = req[0..end_idx];
    const first_crlf = std.mem.indexOf(u8, head, "\r\n") orelse return error.MalformedPacket;
    const req_line = head[0..first_crlf];
    if (!std.mem.startsWith(u8, req_line, "GET ")) return error.MalformedPacket;
    const sp2 = std.mem.indexOfScalarPos(u8, req_line, 4, ' ') orelse return error.MalformedPacket;
    const path = req_line[4..sp2];
    if (path.len == 0 or !std.mem.eql(u8, req_line[sp2 + 1 ..], "HTTP/1.1")) return error.MalformedPacket;

    var saw_upgrade = false;
    var saw_conn = false;
    var saw_v13 = false;
    var key: ?[]const u8 = null;
    var subprotocol: ?[]const u8 = null;

    var pos: usize = first_crlf + 2;
    while (pos < head.len) {
        const next = std.mem.indexOfPos(u8, head, pos, "\r\n") orelse head.len;
        const line = head[pos..next];
        pos = if (next < head.len) next + 2 else head.len;
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        const name = std.mem.trim(u8, line[0..colon], " \t");
        const val = std.mem.trim(u8, line[colon + 1 ..], " \t");
        if (eqlI(name, "upgrade") and eqlI(val, "websocket")) saw_upgrade = true;
        if (eqlI(name, "connection") and containsI(val, "upgrade")) saw_conn = true;
        if (eqlI(name, "sec-websocket-version") and std.mem.eql(u8, val, "13")) saw_v13 = true;
        if (eqlI(name, "sec-websocket-key")) key = val;
        if (eqlI(name, "sec-websocket-protocol")) subprotocol = val;
    }

    if (!saw_upgrade or !saw_conn or !saw_v13 or key == null or key.?.len == 0) {
        return error.MalformedPacket;
    }
    return .{
        .path = path,
        .key = key.?,
        .subprotocol = subprotocol,
        .header_bytes = end_idx + 4,
    };
}

/// Build an RFC 6455 server `101 Switching Protocols` Upgrade response.
pub fn buildServerHandshake(
    out: []u8,
    client_key_b64: []const u8,
    subprotocol: ?[]const u8,
) types.Error!usize {
    if (subprotocol) |sp| {
        if (hasCrLf(sp)) return error.MalformedPacket;
    }
    var accept: [28]u8 = undefined;
    computeAcceptKey(client_key_b64, &accept);

    var pos: usize = 0;
    try append(out, &pos, "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: ");
    try append(out, &pos, &accept);
    try append(out, &pos, "\r\n");
    if (subprotocol) |sp| {
        try append(out, &pos, "Sec-WebSocket-Protocol: ");
        try append(out, &pos, sp);
        try append(out, &pos, "\r\n");
    }
    try append(out, &pos, "\r\n");
    return pos;
}

/// Encode an RFC 6455 WebSocket frame into `out`.
pub fn encodeFrame(out: []u8, hdr: FrameHeader, payload: []const u8) types.Error!usize {
    if (!hdr.opcode.isKnown()) return error.UnsupportedProtocol;
    if (hdr.opcode.isControl() and (!hdr.fin or payload.len > 125)) return error.MessageTooLarge;

    const ext_len: usize = if (payload.len < 126) 0 else if (payload.len <= 65535) 2 else 8;
    const mask_len: usize = if (hdr.masked) 4 else 0;
    const total = 2 + ext_len + mask_len + payload.len;
    if (out.len < total) return error.BufferTooSmall;

    out[0] = (@as(u8, @intFromBool(hdr.fin)) << 7) |
        (@as(u8, hdr.rsv) << 4) |
        @as(u8, @backingInt(hdr.opcode));
    const mask_bit: u8 = if (hdr.masked) 0x80 else 0x00;
    var pos: usize = 2;
    if (payload.len < 126) {
        out[1] = mask_bit | @as(u8, @intCast(payload.len));
    } else if (payload.len <= 65535) {
        out[1] = mask_bit | 126;
        std.mem.writeInt(u16, out[2..4], @intCast(payload.len), .big);
        pos = 4;
    } else {
        out[1] = mask_bit | 127;
        std.mem.writeInt(u64, out[2..10], @intCast(payload.len), .big);
        pos = 10;
    }

    if (hdr.masked) {
        @memcpy(out[pos .. pos + 4], &hdr.mask_key);
        pos += 4;
        for (payload, 0..) |b, i| {
            out[pos + i] = b ^ hdr.mask_key[i & 3];
        }
    } else {
        @memcpy(out[pos .. pos + payload.len], payload);
    }
    return total;
}

/// Encode a WebSocket Close frame (2-byte big-endian status code + optional UTF-8 reason).
pub fn encodeCloseFrame(
    out: []u8,
    code: CloseCode,
    reason: []const u8,
    masked: bool,
    mask_key: [4]u8,
) types.Error!usize {
    if (2 + reason.len > 125) return error.MessageTooLarge;
    var payload: [125]u8 = undefined;
    std.mem.writeInt(u16, payload[0..2], @backingInt(code), .big);
    @memcpy(payload[2 .. 2 + reason.len], reason);
    return encodeFrame(out, .{
        .fin = true,
        .opcode = .close,
        .masked = masked,
        .mask_key = mask_key,
    }, payload[0 .. 2 + reason.len]);
}

const ParsedHeader = struct {
    header: FrameHeader,
    payload_offset: usize,
    payload_len: usize,
    frame_bytes: usize,
};

fn parseFrameHeader(
    buf: []const u8,
    expect_masked: bool,
    max_data_payload: usize,
    max_ctrl_payload: usize,
) types.Error!?ParsedHeader {
    if (buf.len < 2) return null;
    const fin = (buf[0] & 0x80) != 0;
    const rsv: u3 = @truncate((buf[0] >> 4) & 0x07);
    const opcode: Opcode = @fromBackingInt(@as(u4, @truncate(buf[0] & 0x0f)));
    const masked = (buf[1] & 0x80) != 0;
    const len7: u8 = buf[1] & 0x7f;

    if (rsv != 0) return error.MalformedPacket;
    if (!opcode.isKnown()) return error.UnsupportedProtocol;
    if (masked != expect_masked) return error.MalformedPacket;
    if (opcode.isControl() and (!fin or len7 > 125)) return error.MalformedPacket;

    var pos: usize = 2;
    var payload_len64: u64 = len7;
    if (len7 == 126) {
        if (buf.len < 4) return null;
        payload_len64 = std.mem.readInt(u16, buf[2..4], .big);
        if (payload_len64 < 126) return error.MalformedPacket;
        pos = 4;
    } else if (len7 == 127) {
        if (buf.len < 10) return null;
        payload_len64 = std.mem.readInt(u64, buf[2..10], .big);
        if ((payload_len64 & (@as(u64, 1) << 63)) != 0 or payload_len64 < 65536) return error.MalformedPacket;
        pos = 10;
    }

    var mask_key: [4]u8 = .{ 0, 0, 0, 0 };
    if (masked) {
        if (buf.len < pos + 4) return null;
        mask_key = buf[pos..][0..4].*;
        pos += 4;
    }

    const max_allowed = if (opcode.isControl()) max_ctrl_payload else max_data_payload;
    if (payload_len64 > max_allowed) return error.MessageTooLarge;
    const plen: usize = @intCast(payload_len64);
    if (buf.len - pos < plen) return null;

    return .{
        .header = .{
            .fin = fin,
            .rsv = rsv,
            .opcode = opcode,
            .masked = masked,
            .mask_key = mask_key,
            .payload_len = payload_len64,
        },
        .payload_offset = pos,
        .payload_len = plen,
        .frame_bytes = pos + plen,
    };
}

fn copyUnmask(dst: []u8, src: []const u8, masked: bool, mask_key: [4]u8) void {
    if (masked) {
        for (src, 0..) |b, i| {
            dst[i] = b ^ mask_key[i & 3];
        }
    } else {
        @memcpy(dst, src);
    }
}

/// Decode one RFC 6455 frame from `buf`. Returns `null` if more bytes are needed.
/// Strictly enforces RSV==0, control frame constraints, and `expect_masked`.
pub fn decodeFrame(buf: []const u8, expect_masked: bool, payload_out: []u8) types.Error!?DecodedFrame {
    const parsed = (try parseFrameHeader(buf, expect_masked, payload_out.len, payload_out.len)) orelse return null;
    const raw = buf[parsed.payload_offset .. parsed.payload_offset + parsed.payload_len];
    copyUnmask(payload_out[0..parsed.payload_len], raw, parsed.header.masked, parsed.header.mask_key);
    return .{
        .header = parsed.header,
        .payload_len = parsed.payload_len,
        .frame_bytes = parsed.frame_bytes,
    };
}

/// Stateful RFC 6455 message reassembler handling fragmented data frames,
/// interleaved Ping/Pong/Close control frames, and UTF-8 validation.
pub fn MessageAssembler(comptime max_msg_len: usize) type {
    return struct {
        const Self = @This();

        pub const Event = union(enum) {
            incomplete,
            text: []const u8,
            binary: []const u8,
            ping: []const u8,
            pong: []const u8,
            close: struct { code: ?u16, reason: []const u8 },
        };

        role: Role,
        in_fragment: bool = false,
        frag_opcode: Opcode = .text,
        msg_buf: [max_msg_len]u8 = @splat(0),
        msg_len: usize = 0,
        ctrl_buf: [125]u8 = @splat(0),

        pub fn init(role: Role) Self {
            return .{ .role = role };
        }

        pub fn feed(self: *Self, wire_buf: []const u8) types.Error!struct { consumed: usize, event: Event } {
            const expect_masked = (self.role == .server);
            const dec = (try parseFrameHeader(wire_buf, expect_masked, max_msg_len, self.ctrl_buf.len)) orelse {
                return .{ .consumed = 0, .event = .incomplete };
            };
            const raw = wire_buf[dec.payload_offset .. dec.payload_offset + dec.payload_len];
            const plen = dec.payload_len;

            switch (dec.header.opcode) {
                .ping => {
                    copyUnmask(self.ctrl_buf[0..plen], raw, dec.header.masked, dec.header.mask_key);
                    return .{ .consumed = dec.frame_bytes, .event = .{ .ping = self.ctrl_buf[0..plen] } };
                },
                .pong => {
                    copyUnmask(self.ctrl_buf[0..plen], raw, dec.header.masked, dec.header.mask_key);
                    return .{ .consumed = dec.frame_bytes, .event = .{ .pong = self.ctrl_buf[0..plen] } };
                },
                .close => {
                    if (plen == 1) return error.MalformedPacket;
                    copyUnmask(self.ctrl_buf[0..plen], raw, dec.header.masked, dec.header.mask_key);
                    if (plen >= 2) {
                        const code = std.mem.readInt(u16, self.ctrl_buf[0..2], .big);
                        const reason = self.ctrl_buf[2..plen];
                        if (!std.unicode.utf8ValidateSlice(reason)) return error.MalformedPacket;
                        return .{ .consumed = dec.frame_bytes, .event = .{ .close = .{ .code = code, .reason = reason } } };
                    }
                    return .{ .consumed = dec.frame_bytes, .event = .{ .close = .{ .code = null, .reason = &.{} } } };
                },
                .text, .binary => {
                    if (self.in_fragment) return error.MalformedPacket;
                    if (plen > max_msg_len) return error.MessageTooLarge;
                    copyUnmask(self.msg_buf[0..plen], raw, dec.header.masked, dec.header.mask_key);
                    self.msg_len = plen;
                    self.frag_opcode = dec.header.opcode;
                    if (!dec.header.fin) {
                        self.in_fragment = true;
                        return .{ .consumed = dec.frame_bytes, .event = .incomplete };
                    }
                    return .{ .consumed = dec.frame_bytes, .event = try self.finishDataMessage() };
                },
                .continuation => {
                    if (!self.in_fragment) return error.MalformedPacket;
                    if (self.msg_len + plen > max_msg_len) return error.MessageTooLarge;
                    copyUnmask(self.msg_buf[self.msg_len .. self.msg_len + plen], raw, dec.header.masked, dec.header.mask_key);
                    self.msg_len += plen;
                    if (!dec.header.fin) {
                        return .{ .consumed = dec.frame_bytes, .event = .incomplete };
                    }
                    self.in_fragment = false;
                    return .{ .consumed = dec.frame_bytes, .event = try self.finishDataMessage() };
                },
                else => return error.UnsupportedProtocol,
            }
        }

        fn finishDataMessage(self: *Self) types.Error!Event {
            const slice = self.msg_buf[0..self.msg_len];
            if (self.frag_opcode == .text) {
                if (!std.unicode.utf8ValidateSlice(slice)) return error.MalformedPacket;
                return .{ .text = slice };
            }
            return .{ .binary = slice };
        }
    };
}

fn append(out: []u8, pos: *usize, s: []const u8) types.Error!void {
    if (pos.* + s.len > out.len) return error.BufferTooSmall;
    @memcpy(out[pos.* .. pos.* + s.len], s);
    pos.* += s.len;
}

fn lower(c: u8) u8 {
    return if (c >= 'A' and c <= 'Z') c + 32 else c;
}

fn eqlI(a: []const u8, b: []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |ca, cb| {
        if (lower(ca) != lower(cb)) return false;
    }
    return true;
}

fn containsI(haystack: []const u8, needle: []const u8) bool {
    if (needle.len == 0 or needle.len > haystack.len) return false;
    var i: usize = 0;
    while (i + needle.len <= haystack.len) : (i += 1) {
        if (eqlI(haystack[i .. i + needle.len], needle)) return true;
    }
    return false;
}

const testing = std.testing;

test "RFC 6455 Sec-WebSocket-Accept canonical test vector and client/server handshake" {
    // RFC 6455 Section 1.3 official vector.
    var accept: [28]u8 = undefined;
    computeAcceptKey("dGhlIHNhbXBsZSBub25jZQ==", &accept);
    try testing.expectEqualStrings("s3pPLMBiTxaQ9kYGzzhZRbK+xOo=", &accept);

    var req_buf: [512]u8 = undefined;
    const req_len = try buildClientHandshake(&req_buf, "ra8.local", "/ws", "dGhlIHNhbXBsZSBub25jZQ==", "chat");
    const parsed = (try parseClientHandshake(req_buf[0..req_len])).?;
    try testing.expectEqualStrings("/ws", parsed.path);
    try testing.expectEqualStrings("chat", parsed.subprotocol.?);

    var resp_buf: [512]u8 = undefined;
    const resp_len = try buildServerHandshake(&resp_buf, parsed.key, parsed.subprotocol);
    const validated = (try validateServerHandshake(resp_buf[0..resp_len], "dGhlIHNhbXBsZSBub25jZQ==")).?;
    try testing.expectEqual(resp_len, validated);
}

test "WebSocket fragmented message with interleaved Ping, masking enforcement, and Close" {
    var wire: [512]u8 = undefined;
    const mask = [4]u8{ 0x37, 0xfa, 0x21, 0x3d };
    var wpos: usize = 0;

    // Fragment 1 (FIN=0, text, masked client->server).
    wpos += try encodeFrame(wire[wpos..], .{ .fin = false, .opcode = .text, .masked = true, .mask_key = mask }, "Hello, ");
    // Interleaved Ping control frame (FIN=1).
    wpos += try encodeFrame(wire[wpos..], .{ .fin = true, .opcode = .ping, .masked = true, .mask_key = mask }, "keepalive");
    // Fragment 2 (FIN=1, continuation).
    wpos += try encodeFrame(wire[wpos..], .{ .fin = true, .opcode = .continuation, .masked = true, .mask_key = mask }, "WebSocket!");
    // Close frame (1000 Normal).
    wpos += try encodeCloseFrame(wire[wpos..], .normal, "bye", true, mask);

    var srv = MessageAssembler(256).init(.server);
    var pos: usize = 0;

    const r1 = try srv.feed(wire[pos..wpos]);
    pos += r1.consumed;
    try testing.expect(r1.event == .incomplete);

    const r2 = try srv.feed(wire[pos..wpos]);
    pos += r2.consumed;
    try testing.expectEqualStrings("keepalive", r2.event.ping);

    const r3 = try srv.feed(wire[pos..wpos]);
    pos += r3.consumed;
    try testing.expectEqualStrings("Hello, WebSocket!", r3.event.text);

    const r4 = try srv.feed(wire[pos..wpos]);
    pos += r4.consumed;
    try testing.expectEqual(@as(?u16, 1000), r4.event.close.code);
    try testing.expectEqualStrings("bye", r4.event.close.reason);

    // Server MUST reject unmasked client frames (RFC 6455 section 5.1).
    var bad: [32]u8 = undefined;
    const bad_len = try encodeFrame(&bad, .{ .fin = true, .opcode = .text, .masked = false }, "nope");
    try testing.expectError(error.MalformedPacket, srv.feed(bad[0..bad_len]));

    // Control frames up to 125 B succeed even when max_msg_len < 125, and
    // feed decodes directly into ctrl_buf without a stack scratch buffer.
    var small_srv = MessageAssembler(16).init(.server);
    var ping_wire: [140]u8 = undefined;
    const ping_payload = "0123456789abcdef0123456789abcdef";
    const ping_len = try encodeFrame(&ping_wire, .{ .fin = true, .opcode = .ping, .masked = true, .mask_key = mask }, ping_payload);
    const pr = try small_srv.feed(ping_wire[0..ping_len]);
    try testing.expectEqualStrings(ping_payload, pr.event.ping);
}
