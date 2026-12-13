//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `spi_frame`: 12-byte `esp_payload_header`, checksum,
//! RA8FW-276 `ESP_PRIV_EVENT_INIT` quirk, Serial TLV envelopes, capability
//! announcements, and `MORE_FRAGMENT` reassembly.

const std = @import("std");
const testing = std.testing;
const c6 = @import("ra8_zig_c6proto");
const spi = c6.spi_frame;

fn zeroFrame() [spi.Frame.bytes]u8 {
    return @splat(0);
}

test "geometry matches esp_hosted_header.h and esp_hosted_transport.h" {
    try testing.expectEqual(@as(u16, 1600), spi.Frame.bytes);
    try testing.expectEqual(@as(u16, 12), spi.Frame.header_bytes);
    try testing.expectEqual(@as(u16, 1588), spi.Frame.max_payload);
    try testing.expectEqual(@as(u16, 8192), spi.Frame.max_fragmentable_payload);
    try testing.expectEqual(@as(u16, 12), spi.SerialTlv.overhead);
}

test "header wire layout matches packed C struct bit-for-bit" {
    const hdr: spi.Header = .{
        .if_type = .hci, // 4 -> low nibble
        .if_num = 3, // 3 -> high nibble => 0x34
        .flags = spi.Flags.more_fragment | spi.Flags.wakeup_pkt, // 0x03
        .len = 0x0123,
        .offset = 12,
        .checksum = 0xBEEF,
        .seq_num = 0xCAFE,
        .throttle_cmd = .off, // 2 -> low 2 bits
        .reserved2 = 0x15, // (0x15 << 2) | 2 = 0x56
        .pkt_type = 0x04, // HCI event H4 indicator
    };
    var raw: [spi.Frame.header_bytes]u8 = undefined;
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

    const decoded = spi.Header.decode(&raw);
    try testing.expectEqual(hdr, decoded);
}

test "idle filler frame sets ESP_MAX_IF and classifies as idle" {
    var tx = zeroFrame();
    @memset(&tx, 0xAA);
    spi.writeFiller(&tx);

    try testing.expectEqual(@backingInt(spi.IfType.max), tx[0]);
    for (tx[1..]) |b| try testing.expectEqual(@as(u8, 0), b);
    try testing.expectEqual(spi.Class.idle, spi.classify(&tx));
}

test "packFrame and classify round-trip without mutating RX buffer" {
    var tx = zeroFrame();
    const msg = "hello esp-hosted spi";
    try testing.expect(spi.packFrame(&tx, .{
        .if_type = .serial,
        .if_num = 1,
        .flags = spi.Flags.power_save_stopped,
        .seq_num = 42,
        .throttle_cmd = .on,
        .pkt_type = 0x77,
    }, msg));

    const snapshot = tx;
    const res = spi.classify(&tx);
    try testing.expectEqualSlices(u8, &snapshot, &tx);

    switch (res) {
        .data => |view| {
            try testing.expectEqual(spi.IfType.serial, view.header.if_type);
            try testing.expectEqual(@as(u4, 1), view.header.if_num);
            try testing.expectEqual(spi.Flags.power_save_stopped, view.header.flags);
            try testing.expectEqual(@as(u16, 42), view.header.seq_num);
            try testing.expectEqual(spi.ThrottleCmd.on, view.header.throttle_cmd);
            try testing.expectEqual(@as(u8, 0x77), view.header.pkt_type);
            try testing.expectEqualSlices(u8, msg, view.payload(&tx));
        },
        else => return error.TestUnexpectedResult,
    }
}

test "max payload seals and classifies; oversized payload is refused untouched" {
    var tx = zeroFrame();
    var max_data: [spi.Frame.max_payload]u8 = undefined;
    for (&max_data, 0..) |*b, i| b.* = @truncate(i *% 37 +% 13);

    try testing.expect(spi.packFrame(&tx, .{ .if_type = .sta }, &max_data));
    const view = spi.classify(&tx).data;
    try testing.expectEqual(spi.Frame.max_payload, view.len);
    try testing.expectEqualSlices(u8, &max_data, view.payload(&tx));

    // Oversized payload leaves buffer untouched
    @memset(&tx, 0x5A);
    var too_big: [spi.Frame.max_payload + 1]u8 = @splat(1);
    try testing.expect(!spi.packFrame(&tx, .{ .if_type = .sta }, &too_big));
    for (tx) |b| try testing.expectEqual(@as(u8, 0x5A), b);
}

test "corrupt checksum and malformed headers are rejected" {
    var tx = zeroFrame();
    try testing.expect(spi.packFrame(&tx, .{ .if_type = .serial }, "payload"));

    // Flip 1 bit in payload -> bad_checksum
    var bad = tx;
    bad[spi.Frame.header_bytes + 2] ^= 0x01;
    try testing.expectEqual(spi.Class.bad_checksum, spi.classify(&bad));

    // Wrong offset -> malformed
    var bad_off = tx;
    std.mem.writeInt(u16, bad_off[spi.Offset.payload_offset..][0..2], 14, .little);
    try testing.expectEqual(spi.Class.malformed, spi.classify(&bad_off));

    // Len > max_payload -> malformed
    var bad_len = tx;
    std.mem.writeInt(u16, bad_len[spi.Offset.len..][0..2], spi.Frame.max_payload + 1, .little);
    try testing.expectEqual(spi.Class.malformed, spi.classify(&bad_len));

    // Truncated RX buffer -> malformed
    try testing.expectEqual(spi.Class.malformed, spi.classify(tx[0..11]));
    try testing.expectEqual(spi.Class.malformed, spi.classify(tx[0 .. spi.Frame.header_bytes + 3]));
}

test "RA8FW-276 ESP_PRIV_EVENT_INIT checksum defect is tolerated precisely" {
    var tx = zeroFrame();
    var caps_buf: [spi.PrivInit.encoded_len]u8 = undefined;
    const caps = spi.PrivInit.encodeCapabilities(&caps_buf, .{}) orelse return error.TestUnexpectedResult;

    // Seal with if_num = 0, then stamp if_num = 2 without updating checksum
    try testing.expect(spi.packFrame(&tx, .{
        .if_type = .priv,
        .if_num = 0,
        .pkt_type = spi.PrivInit.pkt_type_event,
    }, caps));
    tx[spi.Offset.iface] = @as(u8, @backingInt(spi.IfType.priv)) | (@as(u8, 2) << 4);

    switch (spi.classify(&tx)) {
        .priv_init => |view| {
            try testing.expectEqual(spi.IfType.priv, view.header.if_type);
            try testing.expectEqual(@as(u4, 2), view.header.if_num);
            try testing.expectEqualSlices(u8, caps, view.payload(&tx));
        },
        else => return error.TestUnexpectedResult,
    }

    // Any extra payload corruption must still fail as bad_checksum
    tx[spi.Frame.header_bytes + 4] ^= 0x01;
    try testing.expectEqual(spi.Class.bad_checksum, spi.classify(&tx));
}

test "SerialTlv encodes and decodes RPCRsp and RPCEvt envelopes" {
    var buf: [64]u8 = undefined;
    const body = [_]u8{ 0x08, 0x01, 0x10, 0x98, 0x02 };

    const rsp_env = spi.SerialTlv.encode(&buf, .rsp, &body) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(@as(usize, 12 + body.len), rsp_env.len);
    try testing.expectEqualSlices(u8, "RPCRsp", rsp_env[3..9]);

    const dec_rsp = spi.SerialTlv.decode(rsp_env) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(spi.SerialTlv.Endpoint.rsp, dec_rsp.endpoint);
    try testing.expectEqualSlices(u8, &body, dec_rsp.body);

    const evt_env = spi.SerialTlv.encode(&buf, .evt, &body) orelse return error.TestUnexpectedResult;
    const dec_evt = spi.SerialTlv.decode(evt_env) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(spi.SerialTlv.Endpoint.evt, dec_evt.endpoint);
    try testing.expectEqualSlices(u8, &body, dec_evt.body);

    // Reject unknown endpoint name
    buf[5] = 'X';
    try testing.expect(spi.SerialTlv.decode(buf[0..evt_env.len]) == null);
}

test "PrivInit capability announcement golden bytes and decode round-trip" {
    var out: [spi.PrivInit.encoded_len]u8 = undefined;
    const encoded = spi.PrivInit.encodeCapabilities(&out, .{}) orelse return error.TestUnexpectedResult;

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

    const dec = spi.PrivInit.decodeCapabilities(encoded) orelse return error.TestUnexpectedResult;
    try testing.expectEqual(@as(?u8, 0), dec.host_capabilities);
    try testing.expectEqual(@as(?u8, 0x0D), dec.chip_id);
    try testing.expectEqual(@as(?u8, 0), dec.test_raw_tp);
    try testing.expectEqual(@as(?u8, 80), dec.throttle_high);
    try testing.expectEqual(@as(?u8, 60), dec.throttle_low);
    try testing.expectEqual(@as(u16, 0), dec.unknown_tags);

    // Invalid throttle thresholds rejected
    try testing.expect(spi.PrivInit.encodeCapabilities(&out, .{ .throttle_high = 50, .throttle_low = 60 }) == null);
}

test "Reassembler joins multi-fragment SPI frames and rejects mismatches" {
    var reasm: spi.Reassembler = .{};
    var f1 = zeroFrame();
    var f2 = zeroFrame();
    var f3 = zeroFrame();

    try testing.expect(spi.packFrame(&f1, .{ .if_type = .serial, .flags = spi.Flags.more_fragment }, "part1-"));
    try testing.expect(spi.packFrame(&f2, .{ .if_type = .serial, .flags = spi.Flags.more_fragment }, "part2-"));
    try testing.expect(spi.packFrame(&f3, .{ .if_type = .serial, .flags = spi.Flags.none }, "part3"));

    try testing.expectEqual(spi.Reassembler.Result.pending, reasm.feed(spi.classify(&f1).data, &f1));
    try testing.expectEqual(spi.Reassembler.Result.pending, reasm.feed(spi.classify(&f2).data, &f2));
    switch (reasm.feed(spi.classify(&f3).data, &f3)) {
        .complete => |full| try testing.expectEqualSlices(u8, "part1-part2-part3", full),
        else => return error.TestUnexpectedResult,
    }

    // Interface mismatch mid-stream resets reassembler
    var f_bad = zeroFrame();
    try testing.expect(spi.packFrame(&f_bad, .{ .if_type = .sta, .flags = spi.Flags.none }, "wrong"));
    try testing.expectEqual(spi.Reassembler.Result.pending, reasm.feed(spi.classify(&f1).data, &f1));
    try testing.expectEqual(spi.Reassembler.Result.overflow_or_mismatch, reasm.feed(spi.classify(&f_bad).data, &f_bad));
    try testing.expect(!reasm.active);
}
