//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `wire`: Protobuf3 varints, negative int32 two's-complement,
//! ZigZag sint32/sint64, fixed32/64, length-delimited bytes/strings,
//! submessage sizing, and bounded-depth unknown-field skipping.

const std = @import("std");
const testing = std.testing;
const c6 = @import("ra8_zig_c6proto");
const wire = c6.wire;

test "varint boundary round-trips and exact sizes" {
    const cases = [_]struct { val: u64, expected_len: usize }{
        .{ .val = 0, .expected_len = 1 },
        .{ .val = 1, .expected_len = 1 },
        .{ .val = 127, .expected_len = 1 },
        .{ .val = 128, .expected_len = 2 },
        .{ .val = 16383, .expected_len = 2 },
        .{ .val = 16384, .expected_len = 3 },
        .{ .val = std.math.maxInt(u32), .expected_len = 5 },
        .{ .val = (@as(u64, 1) << 63) - 1, .expected_len = 9 },
        .{ .val = @as(u64, 1) << 63, .expected_len = 10 },
        .{ .val = std.math.maxInt(u64), .expected_len = 10 },
    };

    var buf: [16]u8 = undefined;
    for (cases) |tc| {
        try testing.expectEqual(tc.expected_len, wire.varintSize(tc.val));
        var enc = wire.Encoder.init(&buf);
        try enc.writeVarint(tc.val);
        try testing.expectEqual(tc.expected_len, enc.len());

        var dec = wire.Decoder.init(enc.written());
        try testing.expectEqual(tc.val, try dec.readVarint());
        try testing.expect(dec.isEof());
    }
}

test "negative int32 encodes as 10-byte two's-complement varint" {
    var buf: [16]u8 = undefined;
    var enc = wire.Encoder.init(&buf);
    try enc.writeInt32Raw(-1);
    const expected_neg1 = [_]u8{ 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01 };
    try testing.expectEqualSlices(u8, &expected_neg1, enc.written());

    var dec = wire.Decoder.init(enc.written());
    try testing.expectEqual(@as(i32, -1), try dec.readInt32());

    const edge_vals = [_]i32{ std.math.minInt(i32), -65, -1, 0, 1, 127, std.math.maxInt(i32) };
    for (edge_vals) |v| {
        var e = wire.Encoder.init(&buf);
        try e.writeInt32Raw(v);
        try testing.expectEqual(wire.int32Size(v), e.len());
        var d = wire.Decoder.init(e.written());
        try testing.expectEqual(v, try d.readInt32());
    }
}

test "ZigZag sint32 and sint64 round-trip across extremes" {
    const vals32 = [_]i32{ 0, -1, 1, -2, 2, -64, 64, std.math.minInt(i32), std.math.maxInt(i32) };
    for (vals32) |v| {
        try testing.expectEqual(v, wire.zigzagDecode32(wire.zigzagEncode32(v)));
    }
    try testing.expectEqual(@as(u32, 0), wire.zigzagEncode32(0));
    try testing.expectEqual(@as(u32, 1), wire.zigzagEncode32(-1));
    try testing.expectEqual(@as(u32, 2), wire.zigzagEncode32(1));
    try testing.expectEqual(@as(u32, 0xFFFFFFFF), wire.zigzagEncode32(std.math.minInt(i32)));

    const vals64 = [_]i64{ 0, -1, 1, -2, 2, std.math.minInt(i64), std.math.maxInt(i64) };
    for (vals64) |v| {
        try testing.expectEqual(v, wire.zigzagDecode64(wire.zigzagEncode64(v)));
    }
}

test "fixed32, fixed64, float, double, bytes, and string round-trip" {
    var buf: [128]u8 = undefined;
    var enc = wire.Encoder.init(&buf);
    try enc.writeFixed32(1, 0x11223344);
    try enc.writeSfixed32(2, -123456);
    try enc.writeFloat(3, 3.25);
    try enc.writeFixed64(4, 0x0123456789ABCDEF);
    try enc.writeSfixed64(5, -9876543210123);
    try enc.writeDouble(6, -42.625);
    try enc.writeString(7, "ra8-zig-c6proto");
    try enc.writeBytes(8, &[_]u8{ 0xDE, 0xAD, 0xBE, 0xEF });
    try enc.writeSint32(9, -777);
    try enc.writeSint64(10, -999_999_999_999);
    try enc.writeBool(11, true);

    var dec = wire.Decoder.init(enc.written());
    try testing.expectEqual(@as(u29, 1), (try dec.nextTag()).?.field_number);
    try testing.expectEqual(@as(u32, 0x11223344), try dec.readFixed32());
    try testing.expectEqual(@as(u29, 2), (try dec.nextTag()).?.field_number);
    try testing.expectEqual(@as(i32, -123456), try dec.readSfixed32());
    try testing.expectEqual(@as(u29, 3), (try dec.nextTag()).?.field_number);
    try testing.expectEqual(@as(f32, 3.25), try dec.readFloat());
    try testing.expectEqual(@as(u29, 4), (try dec.nextTag()).?.field_number);
    try testing.expectEqual(@as(u64, 0x0123456789ABCDEF), try dec.readFixed64());
    try testing.expectEqual(@as(u29, 5), (try dec.nextTag()).?.field_number);
    try testing.expectEqual(@as(i64, -9876543210123), try dec.readSfixed64());
    try testing.expectEqual(@as(u29, 6), (try dec.nextTag()).?.field_number);
    try testing.expectEqual(@as(f64, -42.625), try dec.readDouble());
    try testing.expectEqual(@as(u29, 7), (try dec.nextTag()).?.field_number);
    try testing.expectEqualSlices(u8, "ra8-zig-c6proto", try dec.readString());
    try testing.expectEqual(@as(u29, 8), (try dec.nextTag()).?.field_number);
    try testing.expectEqualSlices(u8, &[_]u8{ 0xDE, 0xAD, 0xBE, 0xEF }, try dec.readBytes());
    try testing.expectEqual(@as(u29, 9), (try dec.nextTag()).?.field_number);
    try testing.expectEqual(@as(i32, -777), try dec.readSint32());
    try testing.expectEqual(@as(u29, 10), (try dec.nextTag()).?.field_number);
    try testing.expectEqual(@as(i64, -999_999_999_999), try dec.readSint64());
    try testing.expectEqual(@as(u29, 11), (try dec.nextTag()).?.field_number);
    try testing.expect(try dec.readBool());
    try testing.expect((try dec.nextTag()) == null);
}

test "unknown-field skipping handles varint, fixed64, len, fixed32, and groups" {
    var buf: [128]u8 = undefined;
    var enc = wire.Encoder.init(&buf);
    try enc.writeUint32(10, 999);
    try enc.writeFixed64(11, 0x1111222233334444);
    try enc.writeBytes(12, "skip-me");
    try enc.writeFixed32(13, 0xAABBCCDD);
    // Deprecated group (field 14) with nested inner fields
    try enc.writeTag(14, .sgroup);
    try enc.writeUint32(1, 42);
    try enc.writeBytes(2, "inside-group");
    try enc.writeTag(14, .egroup);
    // Final known sentinel field 1
    try enc.writeUint32(1, 0x1234);

    var dec = wire.Decoder.init(enc.written());
    var found_sentinel: u32 = 0;
    while (try dec.nextTag()) |tag| {
        if (tag.field_number == 1) {
            found_sentinel = try dec.readUint32();
        } else {
            try dec.skipField(tag);
        }
    }
    try testing.expectEqual(@as(u32, 0x1234), found_sentinel);
}

test "malformed varints, wire types, field numbers, groups, and depth limits fail cleanly" {
    // Overlong 11-byte varint
    var d1 = wire.Decoder.init(&[_]u8{ 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x01 });
    try testing.expectError(error.VarintOverflow, d1.readVarint());

    // 10th byte > 1 overflows u64
    var d2 = wire.Decoder.init(&[_]u8{ 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x02 });
    try testing.expectError(error.VarintOverflow, d2.readVarint());

    // Field number 0 is invalid
    var d3 = wire.Decoder.init(&[_]u8{0x00});
    try testing.expectError(error.InvalidFieldNumber, d3.nextTag());

    // Wire types 6 and 7 are invalid
    var d4 = wire.Decoder.init(&[_]u8{(1 << 3) | 6});
    try testing.expectError(error.InvalidWireType, d4.nextTag());
    var d5 = wire.Decoder.init(&[_]u8{(1 << 3) | 7});
    try testing.expectError(error.InvalidWireType, d5.nextTag());

    // Stray EGROUP fails
    var d6 = wire.Decoder.init(&[_]u8{(2 << 3) | 4});
    const t6 = (try d6.nextTag()).?;
    try testing.expectError(error.MalformedGroup, d6.skipField(t6));

    // Mismatched EGROUP field number fails
    var d7 = wire.Decoder.init(&[_]u8{ (2 << 3) | 3, (3 << 3) | 4 });
    const t7 = (try d7.nextTag()).?;
    try testing.expectError(error.MalformedGroup, d7.skipField(t7));

    // Deeply nested SGROUP exceeding max_nesting_depth fails cleanly
    var deep_groups: [wire.max_nesting_depth + 2]u8 = @splat((1 << 3) | 3);
    var d8 = wire.Decoder.init(&deep_groups);
    const t8 = (try d8.nextTag()).?;
    try testing.expectError(error.RecursionLimitExceeded, d8.skipField(t8));

    // BufferTooSmall when encoding into insufficient slice
    var tiny: [2]u8 = undefined;
    var enc = wire.Encoder.init(&tiny);
    try testing.expectError(error.BufferTooSmall, enc.writeFixed32(1, 0x12345678));
}
