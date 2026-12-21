//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wire-exact ESP-Hosted SPI transport framing (`esp_payload_header`),
//! serial RPC TLV envelope (`RPCRsp` / `RPCEvt`), privileged boot-init
//! capability TLVs, and zero-allocation fragment reassembly.
//!
//! All reads and writes address explicit little-endian byte offsets matching
//! ESP-Hosted SPI transport header and frame layout
//! from pinned `esp-hosted-mcu`. No heap allocation is performed.

const std = @import("std");

/// Transport geometry matching `esp_hosted_header.h` & `esp_hosted_transport.h`.
pub const Frame = struct {
    /// `ESP_TRANSPORT_SPI_MAX_BUF_SIZE`: total octets clocked per SPI transfer.
    pub const bytes: u16 = 1600;
    /// `sizeof(struct esp_payload_header)`.
    pub const header_bytes: u16 = 12;
    /// Maximum payload bytes in a single unfragmented SPI transaction.
    pub const max_payload: u16 = bytes - header_bytes;
    /// `MAX_FRAGMENTABLE_PAYLOAD_SIZE`.
    pub const max_fragmentable_payload: u16 = 8192;
};

/// Wire byte offsets within the 12-byte `struct esp_payload_header`.
pub const Offset = struct {
    pub const iface: usize = 0; // if_type:4 | (if_num:4 << 4)
    pub const flags: usize = 1;
    pub const len: usize = 2; // u16 LE
    pub const payload_offset: usize = 4; // u16 LE
    pub const checksum: usize = 6; // u16 LE
    pub const seq_num: usize = 8; // u16 LE
    pub const throttle: usize = 10; // throttle_cmd:2 | (reserved2:6 << 2)
    pub const pkt_type: usize = 11; // reserved3 / hci_pkt_type / priv_pkt_type
};

/// Interface identifiers matching `esp_hosted_if_type_t`.
pub const IfType = enum(u4) {
    invalid = 0,
    sta = 1,
    ap = 2,
    serial = 3,
    hci = 4,
    priv = 5,
    test_if = 6,
    eth = 7,
    max = 8,
    _,
};

/// Payload header flag bits matching `esp_hosted_header.h`.
pub const Flags = struct {
    pub const none: u8 = 0;
    pub const more_fragment: u8 = 1 << 0;
    pub const wakeup_pkt: u8 = 1 << 1;
    pub const power_save_started: u8 = 1 << 2;
    pub const power_save_stopped: u8 = 1 << 3;
};

/// Flow-control throttle command (`H_FLOW_CTRL_*`).
pub const ThrottleCmd = enum(u2) {
    none = 0,
    on = 1,
    off = 2,
    reserved = 3,
};

/// Decoded 12-byte `struct esp_payload_header`.
pub const Header = struct {
    if_type: IfType = .invalid,
    if_num: u4 = 0,
    flags: u8 = Flags.none,
    len: u16 = 0,
    offset: u16 = Frame.header_bytes,
    checksum: u16 = 0,
    seq_num: u16 = 0,
    throttle_cmd: ThrottleCmd = .none,
    reserved2: u6 = 0,
    pkt_type: u8 = 0,

    pub fn encode(self: Header, out: *[Frame.header_bytes]u8) void {
        out[Offset.iface] = @as(u8, @backingInt(self.if_type)) | (@as(u8, self.if_num) << 4);
        out[Offset.flags] = self.flags;
        std.mem.writeInt(u16, out[Offset.len..][0..2], self.len, .little);
        std.mem.writeInt(u16, out[Offset.payload_offset..][0..2], self.offset, .little);
        std.mem.writeInt(u16, out[Offset.checksum..][0..2], self.checksum, .little);
        std.mem.writeInt(u16, out[Offset.seq_num..][0..2], self.seq_num, .little);
        out[Offset.throttle] = @as(u8, @backingInt(self.throttle_cmd)) | (@as(u8, self.reserved2) << 2);
        out[Offset.pkt_type] = self.pkt_type;
    }

    pub fn decode(raw: *const [Frame.header_bytes]u8) Header {
        const iface_byte = raw[Offset.iface];
        const throttle_byte = raw[Offset.throttle];
        return .{
            .if_type = @fromBackingInt(@intCast(@as(u4, @truncate(iface_byte & 0x0F)))),
            .if_num = @truncate(iface_byte >> 4),
            .flags = raw[Offset.flags],
            .len = std.mem.readInt(u16, raw[Offset.len..][0..2], .little),
            .offset = std.mem.readInt(u16, raw[Offset.payload_offset..][0..2], .little),
            .checksum = std.mem.readInt(u16, raw[Offset.checksum..][0..2], .little),
            .seq_num = std.mem.readInt(u16, raw[Offset.seq_num..][0..2], .little),
            .throttle_cmd = @fromBackingInt(@intCast(@as(u2, @truncate(throttle_byte & 0x03)))),
            .reserved2 = @truncate(throttle_byte >> 2),
            .pkt_type = raw[Offset.pkt_type],
        };
    }
};

/// Options for sealing an outbound SPI frame.
pub const SealOptions = struct {
    if_type: IfType,
    if_num: u4 = 0,
    flags: u8 = Flags.none,
    seq_num: u16 = 0,
    throttle_cmd: ThrottleCmd = .none,
    pkt_type: u8 = 0,
};

/// Metadata describing a validated RX frame without copying its payload.
pub const View = struct {
    header: Header,
    offset: u16,
    len: u16,

    pub fn payload(self: View, rx: []const u8) []const u8 {
        return rx[self.offset..][0..self.len];
    }

    pub fn moreFragment(self: View) bool {
        return (self.header.flags & Flags.more_fragment) != 0;
    }
};

/// Classification of one received SPI transaction buffer.
pub const Class = union(enum) {
    /// Validated payload whose 16-bit wrapping checksum matched.
    data: View,
    /// Idle filler frame (`len == 0`).
    idle,
    /// Truncated buffer, unexpected `offset`, or `len` out of bounds.
    malformed,
    /// Wire checksum disagreed with the recomputed checksum.
    bad_checksum,
    /// Validated `ESP_PRIV_EVENT_INIT` frame carrying the RA8FW-276
    /// co-processor checksum defect (`actual - (if_num << 4) == claimed`).
    priv_init: View,
};

/// Wrapping 16-bit byte sum matching upstream `compute_checksum()`.
pub fn computeChecksum(span: []const u8) u16 {
    var total: u16 = 0;
    for (span) |b| total +%= b;
    return total;
}

/// Compute the checksum over `frame[0..span]` treating the 2-byte checksum
/// field at bytes 6..7 as zero, without mutating `frame`.
pub fn checksumAsZeroed(frame: []const u8, span: usize) u16 {
    var total = computeChecksum(frame[0..span]);
    total -%= frame[Offset.checksum];
    total -%= frame[Offset.checksum + 1];
    return total;
}

/// Write an idle filler frame (`if_type = ESP_MAX_IF`, all other bytes zero).
pub fn writeFiller(tx: []u8) void {
    @memset(tx, 0);
    if (tx.len > 0) {
        tx[Offset.iface] = @backingInt(IfType.max);
    }
}

/// Seal a frame whose `payload_len` bytes are already staged at `tx[12..]`.
/// Zeroes any trailing bytes in `tx` past `12 + payload_len`. Returns `false`
/// (leaving `tx` untouched) if `tx` is too small or `payload_len > max_payload`.
pub fn sealStaged(tx: []u8, opts: SealOptions, payload_len: u16) bool {
    if (payload_len > Frame.max_payload) return false;
    const span: usize = @as(usize, Frame.header_bytes) + @as(usize, payload_len);
    if (tx.len < span) return false;

    if (span < tx.len) {
        @memset(tx[span..], 0);
    }

    var hdr: Header = .{
        .if_type = opts.if_type,
        .if_num = opts.if_num,
        .flags = opts.flags,
        .len = payload_len,
        .offset = Frame.header_bytes,
        .checksum = 0,
        .seq_num = opts.seq_num,
        .throttle_cmd = opts.throttle_cmd,
        .reserved2 = 0,
        .pkt_type = opts.pkt_type,
    };
    hdr.encode(tx[0..Frame.header_bytes]);
    hdr.checksum = computeChecksum(tx[0..span]);
    std.mem.writeInt(u16, tx[Offset.checksum..][0..2], hdr.checksum, .little);
    return true;
}

/// Copy `payload` into `tx[12..]` and seal the SPI frame.
pub fn packFrame(tx: []u8, opts: SealOptions, payload: []const u8) bool {
    if (payload.len > Frame.max_payload) return false;
    const payload_len: u16 = @intCast(payload.len);
    const span: usize = @as(usize, Frame.header_bytes) + payload.len;
    if (tx.len < span) return false;
    @memcpy(tx[Frame.header_bytes..][0..payload.len], payload);
    return sealStaged(tx, opts, payload_len);
}

/// Classify a received SPI frame without mutating `rx`.
pub fn classify(rx: []const u8) Class {
    if (rx.len < Frame.header_bytes) return .malformed;
    const hdr = Header.decode(rx[0..Frame.header_bytes]);
    if (hdr.len == 0) return .idle;
    if (hdr.offset != Frame.header_bytes or hdr.len > Frame.max_payload) return .malformed;

    const span: usize = @as(usize, hdr.offset) + @as(usize, hdr.len);
    if (span > rx.len) return .malformed;

    const actual = checksumAsZeroed(rx, span);
    const view: View = .{
        .header = hdr,
        .offset = hdr.offset,
        .len = hdr.len,
    };
    if (actual == hdr.checksum) return .{ .data = view };

    if (isPrivInitChecksumDefect(hdr, rx[hdr.offset..][0..hdr.len], actual)) {
        return .{ .priv_init = view };
    }
    return .bad_checksum;
}

/// Tolerate the known esp-hosted-mcu 2.12.11 boot `ESP_PRIV_EVENT_INIT` quirk
/// (RA8FW-276): the co-processor stamps non-zero `if_num` after computing the
/// checksum, making `wire_checksum == actual -% (if_num << 4)`.
fn isPrivInitChecksumDefect(hdr: Header, payload: []const u8, actual: u16) bool {
    if (hdr.if_type != .priv or hdr.if_num == 0) return false;
    if (!PrivInit.isValidPayload(payload)) return false;
    const shortfall: u16 = @as(u16, hdr.if_num) << 4;
    return (actual -% shortfall) == hdr.checksum;
}

/// Serial RPC TLV envelope (`esp_hosted_transport.h`):
///   [0x01][len=6 LE]["RPCRsp"|"RPCEvt"][0x02][proto_len LE][protobuf bytes...]
pub const SerialTlv = struct {
    pub const ep_rsp = "RPCRsp";
    pub const ep_evt = "RPCEvt";
    pub const ep_len: u16 = ep_rsp.len;
    pub const tag_epname: u8 = 0x01;
    pub const tag_data: u8 = 0x02;
    pub const tag_hdr_bytes: u16 = 3;
    pub const overhead: u16 = tag_hdr_bytes + ep_len + tag_hdr_bytes; // 12 bytes

    pub const Endpoint = enum {
        rsp,
        evt,
    };

    pub const Decoded = struct {
        endpoint: Endpoint,
        body: []const u8,
    };

    /// Write envelope headers for `proto_len` bytes into `out`, returning the
    /// starting offset where the protobuf body must be written.
    pub fn open(out: []u8, endpoint: Endpoint, proto_len: u16) ?u16 {
        const need: usize = @as(usize, proto_len) + overhead;
        if (out.len < need) return null;

        out[0] = tag_epname;
        std.mem.writeInt(u16, out[1..3], ep_len, .little);
        const name = switch (endpoint) {
            .rsp => ep_rsp,
            .evt => ep_evt,
        };
        @memcpy(out[3..][0..ep_len], name);
        const data_tag_at: usize = tag_hdr_bytes + ep_len;
        out[data_tag_at] = tag_data;
        std.mem.writeInt(u16, out[data_tag_at + 1 ..][0..2], proto_len, .little);
        return overhead;
    }

    /// Wrap `proto_body` in a serial TLV envelope in `out`.
    pub fn encode(out: []u8, endpoint: Endpoint, proto_body: []const u8) ?[]u8 {
        if (proto_body.len > std.math.maxInt(u16)) return null;
        const body_len: u16 = @intCast(proto_body.len);
        const body_at = open(out, endpoint, body_len) orelse return null;
        @memcpy(out[body_at..][0..proto_body.len], proto_body);
        return out[0 .. @as(usize, body_at) + proto_body.len];
    }

    /// Parse and validate a serial TLV envelope, returning the endpoint kind
    /// and a zero-copy slice of the enclosed protobuf payload.
    pub fn decode(payload: []const u8) ?Decoded {
        if (payload.len < overhead) return null;
        if (payload[0] != tag_epname) return null;
        if (std.mem.readInt(u16, payload[1..3], .little) != ep_len) return null;

        const name = payload[3..][0..ep_len];
        const ep: Endpoint = if (std.mem.eql(u8, name, ep_rsp))
            .rsp
        else if (std.mem.eql(u8, name, ep_evt))
            .evt
        else
            return null;

        const data_tag_at: usize = tag_hdr_bytes + ep_len;
        if (payload[data_tag_at] != tag_data) return null;
        const body_len = std.mem.readInt(u16, payload[data_tag_at + 1 ..][0..2], .little);
        if (body_len == 0) return null;
        const total: usize = @as(usize, overhead) + @as(usize, body_len);
        if (total > payload.len) return null;

        return .{
            .endpoint = ep,
            .body = payload[overhead..][0..body_len],
        };
    }
};

/// Privileged interface boot-init event & capability announcement TLVs.
pub const PrivInit = struct {
    pub const pkt_type_event: u8 = 0x33; // ESP_PACKET_TYPE_EVENT
    pub const event_init: u8 = 0x22; // ESP_PRIV_EVENT_INIT
    pub const hdr_bytes: usize = 2;
    pub const tlv_hdr_bytes: usize = 2;
    pub const chip_esp32c6: u8 = 0x0D;

    pub const Tag = enum(u8) {
        host_capabilities = 0x44,
        chip_id = 0x45,
        test_raw_tp = 0x46,
        throttle_high = 0x47,
        throttle_low = 0x48,
        _,
    };

    pub const Capabilities = struct {
        host_capabilities: u8 = 0,
        chip_id: u8 = chip_esp32c6,
        test_raw_tp: u8 = 0,
        throttle_high: u8 = 80,
        throttle_low: u8 = 60,
    };

    pub const encoded_len: usize = hdr_bytes + 5 * 3; // 17 bytes

    /// Validate that `payload` starts with `ESP_PRIV_EVENT_INIT` and contains
    /// a well-formed, non-truncated TLV sequence within `payload.len`.
    pub fn isValidPayload(payload: []const u8) bool {
        if (payload.len < hdr_bytes) return false;
        if (payload[0] != event_init) return false;
        const end: usize = hdr_bytes + @as(usize, payload[1]);
        if (end > payload.len) return false;

        var at: usize = hdr_bytes;
        while (at < end) {
            if (at + tlv_hdr_bytes > end) return false;
            const tlv_len: usize = payload[at + 1];
            if (at + tlv_hdr_bytes + tlv_len > end) return false;
            at += tlv_hdr_bytes + tlv_len;
        }
        return true;
    }

    /// Encode the 17-byte host capability announcement matching upstream
    /// `send_slave_config()`.
    pub fn encodeCapabilities(out: []u8, caps: Capabilities) ?[]u8 {
        if (out.len < encoded_len) return null;
        if (caps.throttle_high <= caps.throttle_low) return null;

        out[0] = event_init;
        out[1] = 15;
        const entries = [_]struct { tag: Tag, val: u8 }{
            .{ .tag = .host_capabilities, .val = caps.host_capabilities },
            .{ .tag = .chip_id, .val = caps.chip_id },
            .{ .tag = .test_raw_tp, .val = caps.test_raw_tp },
            .{ .tag = .throttle_high, .val = caps.throttle_high },
            .{ .tag = .throttle_low, .val = caps.throttle_low },
        };
        var at: usize = hdr_bytes;
        for (entries) |e| {
            out[at] = @backingInt(e.tag);
            out[at + 1] = 1;
            out[at + 2] = e.val;
            at += 3;
        }
        return out[0..encoded_len];
    }

    /// Decoded capability TLVs (optional fields indicate presence on the wire).
    pub const DecodedCaps = struct {
        host_capabilities: ?u8 = null,
        chip_id: ?u8 = null,
        test_raw_tp: ?u8 = null,
        throttle_high: ?u8 = null,
        throttle_low: ?u8 = null,
        unknown_tags: u16 = 0,
    };

    /// Parse a validated `ESP_PRIV_EVENT_INIT` TLV payload.
    pub fn decodeCapabilities(payload: []const u8) ?DecodedCaps {
        if (!isValidPayload(payload)) return null;
        var out: DecodedCaps = .{};
        const end: usize = hdr_bytes + @as(usize, payload[1]);
        var at: usize = hdr_bytes;
        while (at < end) {
            const tag: Tag = @fromBackingInt(@intCast(payload[at]));
            const tlv_len: usize = payload[at + 1];
            const val = payload[at + tlv_hdr_bytes ..][0..tlv_len];
            if (tlv_len >= 1) {
                switch (tag) {
                    .host_capabilities => out.host_capabilities = val[0],
                    .chip_id => out.chip_id = val[0],
                    .test_raw_tp => out.test_raw_tp = val[0],
                    .throttle_high => out.throttle_high = val[0],
                    .throttle_low => out.throttle_low = val[0],
                    else => out.unknown_tags +|= 1,
                }
            } else {
                out.unknown_tags +|= 1;
            }
            at += tlv_hdr_bytes + tlv_len;
        }
        return out;
    }
};

/// Zero-allocation reassembly buffer for `MORE_FRAGMENT` SPI payloads up to
/// `Frame.max_fragmentable_payload` (8192 bytes).
pub const Reassembler = struct {
    buf: [Frame.max_fragmentable_payload]u8 = @splat(0),
    len: usize = 0,
    active: bool = false,
    if_type: IfType = .invalid,
    if_num: u4 = 0,

    pub const Result = union(enum) {
        /// More fragments are expected before a complete payload is ready.
        pending,
        /// Complete reassembled payload slice valid until the next `feed`/`reset`.
        complete: []const u8,
        /// Interface mismatch or payload exceeded `max_fragmentable_payload`.
        overflow_or_mismatch,
    };

    pub fn initInPlace(self: *Reassembler) void {
        self.len = 0;
        self.active = false;
        self.if_type = .invalid;
        self.if_num = 0;
    }

    pub fn reset(self: *Reassembler) void {
        self.len = 0;
        self.active = false;
        self.if_type = .invalid;
        self.if_num = 0;
    }

    pub fn feed(self: *Reassembler, view: View, rx: []const u8) Result {
        const chunk = view.payload(rx);
        const more = view.moreFragment();

        if (!self.active) {
            if (!more) {
                if (chunk.len > self.buf.len) return .overflow_or_mismatch;
                @memcpy(self.buf[0..chunk.len], chunk);
                return .{ .complete = self.buf[0..chunk.len] };
            }
            self.active = true;
            self.len = 0;
            self.if_type = view.header.if_type;
            self.if_num = view.header.if_num;
        } else {
            if (view.header.if_type != self.if_type or view.header.if_num != self.if_num) {
                self.reset();
                return .overflow_or_mismatch;
            }
        }

        if (self.len + chunk.len > self.buf.len) {
            self.reset();
            return .overflow_or_mismatch;
        }
        @memcpy(self.buf[self.len..][0..chunk.len], chunk);
        self.len += chunk.len;

        if (more) return .pending;

        const final_len = self.len;
        self.active = false;
        self.len = 0;
        return .{ .complete = self.buf[0..final_len] };
    }
};

const testing = std.testing;

fn zeroFrame() [Frame.bytes]u8 {
    return @splat(0);
}

test "geometry matches esp_hosted_header.h and esp_hosted_transport.h" {
    try testing.expectEqual(@as(u16, 1600), Frame.bytes);
    try testing.expectEqual(@as(u16, 12), Frame.header_bytes);
    try testing.expectEqual(@as(u16, 1588), Frame.max_payload);
    try testing.expectEqual(@as(u16, 8192), Frame.max_fragmentable_payload);
    try testing.expectEqual(@as(u16, 12), SerialTlv.overhead);
}

test "header wire layout matches packed C struct bit-for-bit" {
    const hdr: Header = .{
        .if_type = .hci, // 4 -> low nibble
        .if_num = 3, // 3 -> high nibble => 0x34
        .flags = Flags.more_fragment | Flags.wakeup_pkt, // 0x03
        .len = 0x0123,
        .offset = 12,
        .checksum = 0xBEEF,
        .seq_num = 0xCAFE,
        .throttle_cmd = .off, // 2 -> low 2 bits
        .reserved2 = 0x15, // (0x15 << 2) | 2 = 0x56
        .pkt_type = 0x04, // HCI event H4 indicator
    };
    var raw: [Frame.header_bytes]u8 = undefined;
    hdr.encode(&raw);

    const expected = [_]u8{
        0x34, // if_type=4 | (if_num=3 << 4)
        0x03, // flags
        0x23, 0x01, // len LE
        0x0C, 0x00, // offset LE
        0xEF, 0xBE, // checksum LE
        0xFE, 0xCA, // seq_num LE
        0x56, // throttle_cmd=2 | (reserved2=0x15 << 2)
        0x04, // hci_pkt_type
    };
    try testing.expectEqualSlices(u8, &expected, &raw);

    const decoded = Header.decode(&raw);
    try testing.expectEqual(hdr, decoded);
}

test "idle filler frame sets ESP_MAX_IF and classifies as idle" {
    var tx = zeroFrame();
    @memset(&tx, 0xAA);
    writeFiller(&tx);

    try testing.expectEqual(@backingInt(IfType.max), tx[0]);
    for (tx[1..]) |b| try testing.expectEqual(@as(u8, 0), b);
    try testing.expectEqual(Class.idle, classify(&tx));
}

test "packFrame and classify round-trip without mutating RX buffer" {
    var tx = zeroFrame();
    const msg = "hello esp-hosted spi";
    try testing.expect(packFrame(&tx, .{
        .if_type = .serial,
        .if_num = 1,
        .flags = Flags.power_save_stopped,
        .seq_num = 42,
        .throttle_cmd = .on,
        .pkt_type = 0x77,
    }, msg));

    const snapshot = tx;
    const res = classify(&tx);
    try testing.expectEqualSlices(u8, &snapshot, &tx);

    switch (res) {
        .data => |view| {
            try testing.expectEqual(IfType.serial, view.header.if_type);
            try testing.expectEqual(@as(u4, 1), view.header.if_num);
            try testing.expectEqual(Flags.power_save_stopped, view.header.flags);
            try testing.expectEqual(@as(u16, 42), view.header.seq_num);
            try testing.expectEqual(ThrottleCmd.on, view.header.throttle_cmd);
            try testing.expectEqual(@as(u8, 0x77), view.header.pkt_type);
            try testing.expectEqualSlices(u8, msg, view.payload(&tx));
        },
        else => return error.TestUnexpectedResult,
    }
}

test "max payload seals and classifies; oversized payload is refused untouched" {
    var tx = zeroFrame();
    var max_data: [Frame.max_payload]u8 = undefined;
    for (&max_data, 0..) |*b, i| b.* = @truncate(i *% 37 +% 13);

    try testing.expect(packFrame(&tx, .{ .if_type = .sta }, &max_data));
    const view = classify(&tx).data;
    try testing.expectEqual(Frame.max_payload, view.len);
    try testing.expectEqualSlices(u8, &max_data, view.payload(&tx));

    // Oversized payload leaves buffer untouched
    @memset(&tx, 0x5A);
    var too_big: [Frame.max_payload + 1]u8 = @splat(1);
    try testing.expect(!packFrame(&tx, .{ .if_type = .sta }, &too_big));
    for (tx) |b| try testing.expectEqual(@as(u8, 0x5A), b);
}

test "corrupt checksum and malformed headers are rejected" {
    var tx = zeroFrame();
    try testing.expect(packFrame(&tx, .{ .if_type = .serial }, "payload"));

    // Flip 1 bit in payload -> bad_checksum
    var bad = tx;
    bad[Frame.header_bytes + 2] ^= 0x01;
    try testing.expectEqual(Class.bad_checksum, classify(&bad));

    // Wrong offset -> malformed
    var bad_off = tx;
    std.mem.writeInt(u16, bad_off[Offset.payload_offset..][0..2], 14, .little);
    try testing.expectEqual(Class.malformed, classify(&bad_off));

    // Len > max_payload -> malformed
    var bad_len = tx;
    std.mem.writeInt(u16, bad_len[Offset.len..][0..2], Frame.max_payload + 1, .little);
    try testing.expectEqual(Class.malformed, classify(&bad_len));

    // Truncated RX buffer -> malformed
    try testing.expectEqual(Class.malformed, classify(tx[0..11]));
    try testing.expectEqual(Class.malformed, classify(tx[0 .. Frame.header_bytes + 3]));
}

test "RA8FW-276 ESP_PRIV_EVENT_INIT checksum defect is tolerated precisely" {
    var tx = zeroFrame();
    var caps_buf: [PrivInit.encoded_len]u8 = undefined;
    const caps = PrivInit.encodeCapabilities(&caps_buf, .{}) orelse return error.TestUnexpectedResult;

    // Seal with if_num = 0, then stamp if_num = 2 without updating checksum
    try testing.expect(packFrame(&tx, .{
        .if_type = .priv,
        .if_num = 0,
        .pkt_type = PrivInit.pkt_type_event,
    }, caps));
    tx[Offset.iface] = @as(u8, @backingInt(IfType.priv)) | (@as(u8, 2) << 4);

    switch (classify(&tx)) {
        .priv_init => |view| {
            try testing.expectEqual(IfType.priv, view.header.if_type);
            try testing.expectEqual(@as(u4, 2), view.header.if_num);
            try testing.expectEqualSlices(u8, caps, view.payload(&tx));
        },
        else => return error.TestUnexpectedResult,
    }

    // Any extra payload corruption must still fail as bad_checksum
    tx[Frame.header_bytes + 4] ^= 0x01;
    try testing.expectEqual(Class.bad_checksum, classify(&tx));
}

test "SerialTlv encodes and decodes RPCRsp and RPCEvt envelopes" {
    var buf: [64]u8 = undefined;
    const body = [_]u8{ 0x08, 0x01, 0x10, 0x98, 0x02 };

    const rsp_env = SerialTlv.encode(&buf, .rsp, &body) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(@as(usize, 12 + body.len), rsp_env.len);
    try testing.expectEqualSlices(u8, "RPCRsp", rsp_env[3..9]);

    const dec_rsp = SerialTlv.decode(rsp_env) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(SerialTlv.Endpoint.rsp, dec_rsp.endpoint);
    try testing.expectEqualSlices(u8, &body, dec_rsp.body);

    const evt_env = SerialTlv.encode(&buf, .evt, &body) orelse return error.TestUnexpectedResult;
    const dec_evt = SerialTlv.decode(evt_env) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(SerialTlv.Endpoint.evt, dec_evt.endpoint);
    try testing.expectEqualSlices(u8, &body, dec_evt.body);

    // Reject unknown endpoint name
    buf[5] = 'X';
    try testing.expect(SerialTlv.decode(buf[0..evt_env.len]) == null);
}

test "PrivInit capability announcement golden bytes and decode round-trip" {
    var out: [PrivInit.encoded_len]u8 = undefined;
    const encoded = PrivInit.encodeCapabilities(&out, .{}) orelse return error.TestUnexpectedResult;

    const golden = [_]u8{
        0x22, 15,
        0x44, 1,
        0,    0x45,
        1,    0x0D,
        0x46, 1,
        0,    0x47,
        1,    80,
        0x48, 1,
        60,
    };
    try testing.expectEqualSlices(u8, &golden, encoded);

    const dec = PrivInit.decodeCapabilities(encoded) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(@as(?u8, 0), dec.host_capabilities);
    try testing.expectEqual(@as(?u8, 0x0D), dec.chip_id);
    try testing.expectEqual(@as(?u8, 0), dec.test_raw_tp);
    try testing.expectEqual(@as(?u8, 80), dec.throttle_high);
    try testing.expectEqual(@as(?u8, 60), dec.throttle_low);
    try testing.expectEqual(@as(u16, 0), dec.unknown_tags);

    // Invalid throttle thresholds rejected
    try testing.expect(PrivInit.encodeCapabilities(&out, .{ .throttle_high = 50, .throttle_low = 60 }) == null);
}

test "Reassembler joins multi-fragment SPI frames and rejects mismatches" {
    var reasm: Reassembler = .{};
    var f1 = zeroFrame();
    var f2 = zeroFrame();
    var f3 = zeroFrame();

    try testing.expect(packFrame(&f1, .{ .if_type = .serial, .flags = Flags.more_fragment }, "part1-"));
    try testing.expect(packFrame(&f2, .{ .if_type = .serial, .flags = Flags.more_fragment }, "part2-"));
    try testing.expect(packFrame(&f3, .{ .if_type = .serial, .flags = Flags.none }, "part3"));

    try testing.expectEqual(Reassembler.Result.pending, reasm.feed(classify(&f1).data, &f1));
    try testing.expectEqual(Reassembler.Result.pending, reasm.feed(classify(&f2).data, &f2));
    switch (reasm.feed(classify(&f3).data, &f3)) {
        .complete => |full| try testing.expectEqualSlices(u8, "part1-part2-part3", full),
        else => return error.TestUnexpectedResult,
    }

    // Interface mismatch mid-stream resets reassembler
    var f_bad = zeroFrame();
    try testing.expect(packFrame(&f_bad, .{ .if_type = .sta, .flags = Flags.none }, "wrong"));
    try testing.expectEqual(Reassembler.Result.pending, reasm.feed(classify(&f1).data, &f1));
    try testing.expectEqual(Reassembler.Result.overflow_or_mismatch, reasm.feed(classify(&f_bad).data, &f_bad));
    try testing.expect(!reasm.active);
}
