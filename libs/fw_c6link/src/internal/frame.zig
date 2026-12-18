//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The twelve-byte esp-hosted payload header: build it, believe it or not.
//!
//! Every transaction on this link carries the same header in front of whatever
//! it is transporting: an interface nibble pair, a length, an offset, a
//! checksum and a sequence number. This file is the only place that reads or
//! writes it.
//!
//! The header is addressed by named octet offsets rather than by casting the
//! buffer to a struct. The wire layout is little-endian regardless of what the
//! host is, so the reads and writes say so, and a frame can be classified
//! without the aliasing question a pointer cast would raise.

const std = @import("std");

/// Transaction geometry constants shared across the framing and ABI layers.
/// esp-hosted include path. `fw_c6link_internal.h` carries the static assertions that
/// tie these to the vendored declaration.
pub const Frame = struct {
    /// Octets clocked in one transaction, `ESP_TRANSPORT_SPI_MAX_BUF_SIZE`.
    pub const bytes: u16 = 1600;
    /// `sizeof(struct esp_payload_header)`.
    pub const header_bytes: u16 = 12;
    /// What is left of a transaction once the header has its share.
    pub const max_payload: u16 = bytes - header_bytes;
};

/// Octet offsets of the header's fields, and the two field-level constants
/// reading them needs.
pub const Hdr = struct {
    /// `if_type` in the low nibble, `if_num` in the high nibble.
    pub const iface: u16 = 0;
    pub const flags: u16 = 1;
    pub const len: u16 = 2;
    pub const offset: u16 = 4;
    pub const checksum: u16 = 6;
    pub const seq_num: u16 = 8;
    pub const throttle: u16 = 10;
    pub const pkt_type: u16 = 11;

    /// Widest value either interface field can hold.
    pub const nibble: u8 = 0x0F;
    /// Octets the checksum field occupies, which the verifier subtracts.
    pub const checksum_bytes: u16 = 2;

    /// The sequence number transmitted, always zero.
    ///
    /// Upstream increments it, but the bench run that proved this link
    /// answered a request whose sequence number was zero and nothing in the
    /// reply depended on it. Changing a proven variable for cosmetic parity is
    /// how a working link acquires an unexplained failure.
    pub const seq: u16 = 0;
};

/// Interface identifiers from the vendored `esp_hosted_interface.h`.
pub const Iface = struct {
    /// `ESP_MAX_IF`, the out-of-range value the idle filler frame carries.
    pub const max: u8 = 8;
    /// `ESP_PRIV_IF`, the privileged control interface.
    pub const priv: u8 = 5;
};

/// The one privileged event whose checksum defect is tolerated (RA8FW-276).
///
/// The ESP32-C6 running esp-hosted-mcu 2.12.11 queues an `ESP_PRIV_EVENT_INIT`
/// frame at every boot, stamps a non-zero `if_num` into the header's first
/// octet and only then finishes the frame, but it computed the checksum while
/// that nibble was still zero. The transmitted checksum is therefore short of
/// the received span's sum by exactly `if_num << 4`. `classify` accepts that
/// one shape and nothing else.
pub const PrivInit = struct {
    /// `ESP_PRIV_EVENT_INIT`, the event-type octet that opens the payload.
    pub const event: u8 = 0x22;
    /// Octets before the first TLV: the event type, then the TLV byte count.
    pub const hdr: u16 = 2;
    /// Octets opening each TLV: tag identifier, then value length.
    pub const tlv_hdr: usize = 2;
    /// Bit position of `if_num` inside the header's first octet.
    pub const ifnum_shift: u4 = 4;
};

/// What a received transaction turned out to be.
pub const Class = union(enum) {
    /// A well-formed frame whose checksum verified; the payload is real.
    data: View,
    /// The co-processor's filler frame: zero length, and legitimately
    /// `offset = 0`, which is not a defect.
    idle,
    /// The offset was not the header size, or the length did not fit.
    malformed,
    /// The recomputed checksum disagreed with the transmitted one.
    bad_checksum,
    /// The co-processor's bootup `ESP_PRIV_EVENT_INIT` frame, whose checksum
    /// was computed with `if_num` zero and which verified under exactly that
    /// reading (RA8FW-276). The payload is real; the `if_num` nibble alone is
    /// not covered by the integrity check.
    priv_init: View,
};

/// Where the payload of a classified frame is, and what it claims to be.
///
/// Holds offsets rather than a slice so it cannot outlive the buffer it
/// describes, which is the same reason the C held offsets.
pub const View = struct {
    offset: u16,
    len: u16,
    if_type: u8,
    if_num: u8,
};

/// Sum every octet of a span, 16-bit and wrapping.
///
/// Matches the accumulator in the vendored `compute_checksum()`.
fn sum(span: []const u8) u16 {
    var total: u16 = 0;
    for (span) |byte| total +%= byte;
    return total;
}

/// Recompute a frame's checksum as if its checksum field were zero.
///
/// Subtracting the transmitted checksum octets from the sum of the whole span
/// is arithmetically identical to upstream's zero-the-field method and leaves
/// the received buffer untouched, which is what lets a frame be classified
/// without a write.
fn sumAsZeroed(frame: []const u8, span: u16) u16 {
    var total = sum(frame[0..span]);
    for (0..Hdr.checksum_bytes) |i| total -%= frame[Hdr.checksum + i];
    return total;
}

/// Write the idle filler frame: an all-zero transaction addressed to no
/// interface at all.
pub fn filler(tx: []u8) void {
    @memset(tx, 0);
    tx[Hdr.iface] = Iface.max & Hdr.nibble;
}

/// Seal a transaction whose payload is already staged at `Frame.header_bytes`.
///
/// Sets `pkt_type` in byte 11 before computing the checksum (`hci_pkt_type`
/// rides here for `ESP_HCI_IF` frames). Returns false, leaving `tx`
/// untouched, when the payload could not fit.
pub fn sealPkt(tx: []u8, if_type: u8, if_num: u8, pkt_type: u8, len: u16) bool {
    if (len > Frame.max_payload) return false;
    const span = Frame.header_bytes + len;

    @memset(tx[span..], 0);
    @memset(tx[0..Frame.header_bytes], 0);
    tx[Hdr.iface] = (if_type & Hdr.nibble) | ((if_num & Hdr.nibble) << 4);
    std.mem.writeInt(u16, tx[Hdr.len..][0..2], len, .little);
    std.mem.writeInt(u16, tx[Hdr.offset..][0..2], Frame.header_bytes, .little);
    std.mem.writeInt(u16, tx[Hdr.seq_num..][0..2], Hdr.seq, .little);
    tx[Hdr.pkt_type] = pkt_type;

    const checksum = sum(tx[0..span]);
    std.mem.writeInt(u16, tx[Hdr.checksum..][0..2], checksum, .little);
    return true;
}

/// Seal a transaction whose payload is already staged at `Frame.header_bytes`.
///
/// Returns false, leaving `tx` untouched, when the payload could not fit.
pub fn seal(tx: []u8, if_type: u8, if_num: u8, len: u16) bool {
    return sealPkt(tx, if_type, if_num, 0, len);
}

/// Describe where a verified frame's payload is.
fn viewOf(rx: []const u8, offset: u16, len: u16) View {
    return .{
        .offset = offset,
        .len = len,
        .if_type = rx[Hdr.iface] & Hdr.nibble,
        .if_num = rx[Hdr.iface] >> 4,
    };
}

/// True when `payload` opens with `ESP_PRIV_EVENT_INIT` and its declared TLV
/// span fits inside `payload` without truncation.
pub fn isPrivInitPayload(payload: []const u8) bool {
    if (payload.len < PrivInit.hdr) return false;
    if (payload[0] != PrivInit.event) return false;
    const end: usize = @as(usize, payload[1]) + PrivInit.hdr;
    if (end > payload.len) return false;

    var at: usize = PrivInit.hdr;
    while (at < end) {
        if (at + PrivInit.tlv_hdr > end) return false;
        const tlv_len: usize = payload[at + 1];
        if (at + PrivInit.tlv_hdr + tlv_len > end) return false;
        at += PrivInit.tlv_hdr + tlv_len;
    }
    return true;
}

/// True when a checksum mismatch is exactly the bootup INIT event's known
/// `if_num` defect (RA8FW-276), and nothing else.
///
/// Every condition has to hold, so no other privileged frame, no other event
/// and no other corruption is excused:
///
/// - the frame is on `ESP_PRIV_IF` and carries a non-zero `if_num`;
/// - `isPrivInitPayload` accepts the payload (`ESP_PRIV_EVENT_INIT` with a
///   bounded, non-truncated TLV list);
/// - the transmitted checksum equals the received span's sum taken with the
///   `if_num` nibble zero, which is `actual - (if_num << 4)`.
///
/// Every payload octet and the `if_type` nibble stay under the integrity check
/// on this path. Only the `if_num` nibble is taken on trust, and nothing
/// consumes it for a privileged frame.
fn privInitDefect(rx: []const u8, offset: u16, len: u16, actual: u16, claimed: u16) bool {
    const if_type = rx[Hdr.iface] & Hdr.nibble;
    const if_num = rx[Hdr.iface] >> PrivInit.ifnum_shift;
    if (if_type != Iface.priv or if_num == 0) return false;
    if (!isPrivInitPayload(rx[offset..][0..len])) return false;

    const shortfall = @as(u16, if_num) << PrivInit.ifnum_shift;
    return actual -% shortfall == claimed;
}

/// Decide what a received transaction is, without modifying it.
pub fn classify(rx: []const u8) Class {
    const len = std.mem.readInt(u16, rx[Hdr.len..][0..2], .little);
    if (len == 0) return .idle;

    const offset = std.mem.readInt(u16, rx[Hdr.offset..][0..2], .little);
    if (offset != Frame.header_bytes or len > Frame.max_payload) return .malformed;

    const claimed = std.mem.readInt(u16, rx[Hdr.checksum..][0..2], .little);
    const actual = sumAsZeroed(rx, offset + len);
    if (actual == claimed) return .{ .data = viewOf(rx, offset, len) };
    if (privInitDefect(rx, offset, len, actual, claimed)) {
        return .{ .priv_init = viewOf(rx, offset, len) };
    }
    return .bad_checksum;
}

// --- tests ---

const testing = std.testing;

/// A transaction buffer, the only size the header writer accepts.
fn buffer() [Frame.bytes]u8 {
    return @as([Frame.bytes]u8, @splat(0));
}

fn readLe(buf: []const u8, at: u16) u16 {
    return std.mem.readInt(u16, buf[at..][0..2], .little);
}

test "the geometry is the frame less the header" {
    try testing.expectEqual(@as(u16, 1600), Frame.bytes);
    try testing.expectEqual(@as(u16, 12), Frame.header_bytes);
    try testing.expectEqual(@as(u16, 1588), Frame.max_payload);
}

test "the filler frame is addressed to no interface and is otherwise zero" {
    var tx = buffer();
    @memset(&tx, 0xAA);
    filler(&tx);

    try testing.expectEqual(Iface.max, tx[Hdr.iface]);
    for (tx[1..]) |byte| try testing.expectEqual(@as(u8, 0), byte);
}

test "a sealed frame carries the length, the offset and a zero sequence" {
    var tx = buffer();
    try testing.expect(seal(&tx, 5, 0, 40));

    try testing.expectEqual(@as(u16, 40), readLe(&tx, Hdr.len));
    try testing.expectEqual(Frame.header_bytes, readLe(&tx, Hdr.offset));
    try testing.expectEqual(@as(u16, 0), readLe(&tx, Hdr.seq_num));
    try testing.expectEqual(@as(u8, 0), tx[Hdr.flags]);
}

test "both interface fields share the first octet, low nibble first" {
    var tx = buffer();
    try testing.expect(seal(&tx, 0x0C, 0x03, 0));
    try testing.expectEqual(@as(u8, 0x3C), tx[Hdr.iface]);
}

test "an interface value wider than a nibble is masked, not truncated into its neighbour" {
    var tx = buffer();
    try testing.expect(seal(&tx, 0xF5, 0xF2, 0));
    try testing.expectEqual(@as(u8, 0x25), tx[Hdr.iface]);
}

test "sealing preserves a payload already staged behind the header" {
    var tx = buffer();
    for (0..8) |i| tx[Frame.header_bytes + i] = @intCast(0x10 + i);
    tx[Frame.header_bytes + 8] = 0xFF;

    try testing.expect(seal(&tx, 1, 0, 8));

    for (0..8) |i| try testing.expectEqual(@as(u8, @intCast(0x10 + i)), tx[Frame.header_bytes + i]);
    try testing.expectEqual(@as(u8, 0), tx[Frame.header_bytes + 8]);
}

test "a payload past the maximum is refused and the buffer left alone" {
    var tx = buffer();
    @memset(&tx, 0x7E);
    try testing.expect(!seal(&tx, 1, 0, Frame.max_payload + 1));
    for (tx) |byte| try testing.expectEqual(@as(u8, 0x7E), byte);
}

test "the largest payload the geometry allows still seals" {
    var tx = buffer();
    try testing.expect(seal(&tx, 1, 0, Frame.max_payload));
    try testing.expectEqual(Frame.max_payload, readLe(&tx, Hdr.len));
}

test "a frame the writer sealed classifies as data" {
    var tx = buffer();
    for (0..16) |i| tx[Frame.header_bytes + i] = @intCast(i);
    try testing.expect(seal(&tx, 3, 1, 16));

    const got = classify(&tx);
    try testing.expectEqual(Frame.header_bytes, got.data.offset);
    try testing.expectEqual(@as(u16, 16), got.data.len);
    try testing.expectEqual(@as(u8, 3), got.data.if_type);
    try testing.expectEqual(@as(u8, 1), got.data.if_num);
}

test "the classifier does not write to the frame it is judging" {
    var tx = buffer();
    try testing.expect(seal(&tx, 3, 0, 32));
    const before = tx;

    _ = classify(&tx);
    try testing.expectEqualSlices(u8, &before, &tx);
}

test "a zero length is the idle filler, not a defect, even with a zero offset" {
    var tx = buffer();
    filler(&tx);
    try testing.expectEqual(Class.idle, classify(&tx));
}

test "an offset that is not the header size is malformed" {
    var tx = buffer();
    try testing.expect(seal(&tx, 1, 0, 8));
    std.mem.writeInt(u16, tx[Hdr.offset..][0..2], Frame.header_bytes + 1, .little);
    try testing.expectEqual(Class.malformed, classify(&tx));
}

test "a length past the maximum payload is malformed" {
    var tx = buffer();
    try testing.expect(seal(&tx, 1, 0, 8));
    std.mem.writeInt(u16, tx[Hdr.len..][0..2], Frame.max_payload + 1, .little);
    try testing.expectEqual(Class.malformed, classify(&tx));
}

test "the offset is checked before the length, so a bad offset wins" {
    var tx = buffer();
    try testing.expect(seal(&tx, 1, 0, 8));
    std.mem.writeInt(u16, tx[Hdr.offset..][0..2], 0, .little);
    std.mem.writeInt(u16, tx[Hdr.len..][0..2], Frame.max_payload + 1, .little);
    try testing.expectEqual(Class.malformed, classify(&tx));
}

test "a flipped payload octet is caught by the checksum" {
    var tx = buffer();
    try testing.expect(seal(&tx, 1, 0, 8));
    tx[Frame.header_bytes] ^= 0x01;
    try testing.expectEqual(Class.bad_checksum, classify(&tx));
}

test "a wrong transmitted checksum is caught" {
    var tx = buffer();
    try testing.expect(seal(&tx, 1, 0, 8));
    const claimed = readLe(&tx, Hdr.checksum);
    std.mem.writeInt(u16, tx[Hdr.checksum..][0..2], claimed +% 1, .little);
    try testing.expectEqual(Class.bad_checksum, classify(&tx));
}

test "the checksum is the wrapping sum of the span with the field taken as zero" {
    var tx = buffer();
    for (0..4) |i| tx[Frame.header_bytes + i] = 0xFF;
    try testing.expect(seal(&tx, 2, 0, 4));

    var expected: u16 = 0;
    const span = Frame.header_bytes + 4;
    for (tx[0..span], 0..) |byte, i| {
        if (i == Hdr.checksum or i == Hdr.checksum + 1) continue;
        expected +%= byte;
    }
    try testing.expectEqual(expected, readLe(&tx, Hdr.checksum));
}

test "the checksum covers only the declared span, not the whole transaction" {
    var tx = buffer();
    try testing.expect(seal(&tx, 1, 0, 4));
    const claimed = readLe(&tx, Hdr.checksum);

    tx[Frame.header_bytes + 4] = 0x5A;
    try testing.expectEqual(claimed, readLe(&tx, Hdr.checksum));
    try testing.expectEqual(@as(u16, 4), classify(&tx).data.len);
}

test "a checksum that wraps past 16 bits still verifies" {
    var tx = buffer();
    for (0..600) |i| tx[Frame.header_bytes + i] = 0xFF;
    try testing.expect(seal(&tx, 1, 0, 600));
    try testing.expectEqual(@as(u16, 600), classify(&tx).data.len);
}

test "the interface nibbles survive a round trip through the wire layout" {
    var tx = buffer();
    for (0..16) |type_nibble| {
        for (0..16) |num_nibble| {
            try testing.expect(seal(&tx, @intCast(type_nibble), @intCast(num_nibble), 1));
            const got = classify(&tx).data;
            try testing.expectEqual(@as(u8, @intCast(type_nibble)), got.if_type);
            try testing.expectEqual(@as(u8, @intCast(num_nibble)), got.if_num);
        }
    }
}

test "sealPkt writes hci_pkt_type into header octet 11 under checksum" {
    var tx = buffer();
    tx[Frame.header_bytes] = 0xAA;
    tx[Frame.header_bytes + 1] = 0x55;
    try testing.expect(sealPkt(&tx, 4, 0, 0x01, 2));
    try testing.expectEqual(@as(u8, 0x01), tx[Hdr.pkt_type]);
    const got = classify(&tx).data;
    try testing.expectEqual(@as(u8, 4), got.if_type);
    try testing.expectEqual(@as(u16, 2), got.len);

    tx[Hdr.pkt_type] ^= 0x02;
    try testing.expectEqual(Class.bad_checksum, classify(&tx));
}

/// Build an `ESP_PRIV_EVENT_INIT` frame whose checksum was computed with
/// `if_num = 0` before stamping a non-zero `if_num` into the first octet.
fn buildIfNumDefectInit(if_type: u8, if_num: u8, payload: []const u8) [Frame.bytes]u8 {
    var tx = buffer();
    @memcpy(tx[Frame.header_bytes..][0..payload.len], payload);
    _ = seal(&tx, if_type, 0, @intCast(payload.len));
    tx[Hdr.iface] = (if_type & Hdr.nibble) | ((if_num & Hdr.nibble) << PrivInit.ifnum_shift);
    return tx;
}

test "bootup ESP_PRIV_IF INIT event with if_num=0 checksum classifies as priv_init" {
    // Representative ESP32-C6 bootup TLVs: chip_id=0x0D (3B), cap=0x60 (3B), fw_version=2.12.11 (6B) => 12 TLV bytes.
    const init_payload = [_]u8{
        PrivInit.event, 12,
        0x12,           1,
        0x0D,           0x11,
        1,              0x60,
        0x17,           4,
        11,             12,
        2,              0,
    };
    for (1..16) |if_num| {
        const tx = buildIfNumDefectInit(Iface.priv, @intCast(if_num), &init_payload);
        const before = tx;
        const got = classify(&tx);
        try testing.expectEqualSlices(u8, &before, &tx);
        try testing.expectEqual(Frame.header_bytes, got.priv_init.offset);
        try testing.expectEqual(@as(u16, init_payload.len), got.priv_init.len);
        try testing.expectEqual(Iface.priv, got.priv_init.if_type);
        try testing.expectEqual(@as(u8, @intCast(if_num)), got.priv_init.if_num);
    }

    // Wrap-around near 0xFFFF in checksum arithmetic still matches `if_num = 0`.
    var wrap_payload: [2 + 258]u8 = undefined;
    wrap_payload[0] = PrivInit.event;
    wrap_payload[1] = 255;
    wrap_payload[2] = 0x11;
    wrap_payload[3] = 253;
    @memset(wrap_payload[4..257], 0xFE);
    @memset(wrap_payload[257..], 0x00);
    const wrap_tx = buildIfNumDefectInit(Iface.priv, 0x0F, &wrap_payload);
    try testing.expectEqual(@as(u8, 0x0F), classify(&wrap_tx).priv_init.if_num);

    // An empty INIT TLV list (`[0x22, 0x00]`) is still valid and accepted.
    const empty_init = [_]u8{ PrivInit.event, 0 };
    const empty_tx = buildIfNumDefectInit(Iface.priv, 1, &empty_init);
    try testing.expectEqual(@as(u16, 2), classify(&empty_tx).priv_init.len);
}

test "if_num=0 checksum tolerance rejects every non-INIT and corrupted case" {
    const valid_init = [_]u8{ PrivInit.event, 3, 0x12, 1, 0x0D };

    // 1. Non-privileged interface (`ESP_SERIAL_IF`) must be rejected.
    const serial_tx = buildIfNumDefectInit(3, 1, &valid_init);
    try testing.expectEqual(Class.bad_checksum, classify(&serial_tx));

    // 2. `if_num == 0` with wrong checksum must be rejected.
    var zero_num = buffer();
    @memcpy(zero_num[Frame.header_bytes..][0..valid_init.len], &valid_init);
    try testing.expect(seal(&zero_num, Iface.priv, 0, valid_init.len));
    zero_num[Hdr.checksum] +%= 1;
    try testing.expectEqual(Class.bad_checksum, classify(&zero_num));

    // 3. Payload shorter than two-byte event header must be rejected.
    const short_tx = buildIfNumDefectInit(Iface.priv, 1, &[_]u8{PrivInit.event});
    try testing.expectEqual(Class.bad_checksum, classify(&short_tx));

    // 4. Wrong event opcode (`!= ESP_PRIV_EVENT_INIT`) must be rejected.
    const bad_op = [_]u8{ PrivInit.event + 1, 3, 0x12, 1, 0x0D };
    const bad_op_tx = buildIfNumDefectInit(Iface.priv, 1, &bad_op);
    try testing.expectEqual(Class.bad_checksum, classify(&bad_op_tx));

    // 5. Event length exceeding remaining payload must be rejected.
    const trunc_evt = [_]u8{ PrivInit.event, 10, 0x12, 1, 0x0D };
    const trunc_evt_tx = buildIfNumDefectInit(Iface.priv, 1, &trunc_evt);
    try testing.expectEqual(Class.bad_checksum, classify(&trunc_evt_tx));

    // 6. Truncated TLV length inside `event_len` must be rejected.
    const trunc_tlv = [_]u8{ PrivInit.event, 3, 0x17, 4, 0x01 };
    const trunc_tlv_tx = buildIfNumDefectInit(Iface.priv, 1, &trunc_tlv);
    try testing.expectEqual(Class.bad_checksum, classify(&trunc_tlv_tx));

    // 7. Corrupted payload octet on an otherwise valid tolerated INIT
    var flipped_tx = buildIfNumDefectInit(Iface.priv, 2, &valid_init);
    flipped_tx[Frame.header_bytes + 4] ^= 0x01;
    try testing.expectEqual(Class.bad_checksum, classify(&flipped_tx));
}
