//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding, zero-allocation Protobuf3 wire encoder and decoder.
//!
//! Supports all wire types:
//!   - Varint (uint32, uint64, int32 with 10-byte two's-complement negatives,
//!     int64, sint32/sint64 ZigZag, bool, enum)
//!   - 64-bit fixed (fixed64, sfixed64, double)
//!   - Length-delimited (bytes, string, embedded submessages, packed repeated)
//!   - 32-bit fixed (fixed32, sfixed32, float)
//!   - Bounded-depth unknown-field skipping (including deprecated SGROUP/EGROUP)

const std = @import("std");

pub const max_nesting_depth: u8 = 16;

pub const Error = error{
    BufferTooSmall,
    UnexpectedEof,
    VarintOverflow,
    ValueOutOfRange,
    InvalidWireType,
    InvalidFieldNumber,
    RecursionLimitExceeded,
    MalformedGroup,
    LengthOverflow,
    FieldCapacityExceeded,
    WireTypeMismatch,
};

/// Protobuf wire types (3-bit tag suffix).
pub const WireType = enum(u3) {
    varint = 0,
    fixed64 = 1,
    len = 2,
    sgroup = 3,
    egroup = 4,
    fixed32 = 5,
};

/// Decoded field tag (`(field_number << 3) | wire_type`).
pub const Tag = struct {
    field_number: u29,
    wire_type: WireType,
};

pub fn varintSize(value: u64) usize {
    var v = value;
    var n: usize = 1;
    while (v >= 0x80) : (v >>= 7) {
        n += 1;
    }
    return n;
}

pub fn int32Size(value: i32) usize {
    const ext: i64 = value;
    return varintSize(@bitCast(ext));
}

pub fn tagSize(field_number: u29, wire_type: WireType) usize {
    const raw: u64 = (@as(u64, field_number) << 3) | @backingInt(wire_type);
    return varintSize(raw);
}

pub fn zigzagEncode32(v: i32) u32 {
    const shifted: u32 = @as(u32, @bitCast(v)) << 1;
    const sign: u32 = @bitCast(v >> 31);
    return shifted ^ sign;
}

pub fn zigzagDecode32(v: u32) i32 {
    const half: u32 = v >> 1;
    const mask: u32 = 0 -% (v & 1);
    return @bitCast(half ^ mask);
}

pub fn zigzagEncode64(v: i64) u64 {
    const shifted: u64 = @as(u64, @bitCast(v)) << 1;
    const sign: u64 = @bitCast(v >> 63);
    return shifted ^ sign;
}

pub fn zigzagDecode64(v: u64) i64 {
    const half: u64 = v >> 1;
    const mask: u64 = 0 -% (v & 1);
    return @bitCast(half ^ mask);
}

/// Dual-mode zero-allocation Protobuf3 encoder.
///
/// When created with `sizer()`, it computes exact wire lengths without writing
/// to any buffer; when created with `init(buf)`, it writes bounds-checked wire
/// bytes directly into `buf`. Using the same encode function for both modes
/// guarantees exact length prefixes for nested submessages with zero heap or
/// scratch buffers.
pub const Encoder = struct {
    buf: []u8,
    pos: usize = 0,
    count_only: bool = false,

    pub fn init(buf: []u8) Encoder {
        return .{ .buf = buf, .pos = 0, .count_only = false };
    }

    pub fn sizer() Encoder {
        return .{ .buf = &.{}, .pos = 0, .count_only = true };
    }

    pub fn written(self: *const Encoder) []const u8 {
        return self.buf[0..self.pos];
    }

    pub fn len(self: *const Encoder) usize {
        return self.pos;
    }

    fn writeByte(self: *Encoder, b: u8) Error!void {
        if (self.count_only) {
            self.pos += 1;
            return;
        }
        if (self.pos >= self.buf.len) return error.BufferTooSmall;
        self.buf[self.pos] = b;
        self.pos += 1;
    }

    fn writeSlice(self: *Encoder, bytes: []const u8) Error!void {
        if (self.count_only) {
            self.pos += bytes.len;
            return;
        }
        if (bytes.len > self.buf.len - self.pos) return error.BufferTooSmall;
        @memcpy(self.buf[self.pos..][0..bytes.len], bytes);
        self.pos += bytes.len;
    }

    pub fn writeVarint(self: *Encoder, value: u64) Error!void {
        var v = value;
        while (v >= 0x80) : (v >>= 7) {
            try self.writeByte(@as(u8, @truncate(v & 0x7F)) | 0x80);
        }
        try self.writeByte(@truncate(v));
    }

    pub fn writeTag(self: *Encoder, field_number: u29, wire_type: WireType) Error!void {
        if (field_number == 0) return error.InvalidFieldNumber;
        const raw: u64 = (@as(u64, field_number) << 3) | @backingInt(wire_type);
        try self.writeVarint(raw);
    }

    pub fn writeInt32Raw(self: *Encoder, value: i32) Error!void {
        const ext: i64 = value;
        try self.writeVarint(@bitCast(ext));
    }

    pub fn writeInt64Raw(self: *Encoder, value: i64) Error!void {
        try self.writeVarint(@bitCast(value));
    }

    pub fn writeSint32Raw(self: *Encoder, value: i32) Error!void {
        try self.writeVarint(zigzagEncode32(value));
    }

    pub fn writeSint64Raw(self: *Encoder, value: i64) Error!void {
        try self.writeVarint(zigzagEncode64(value));
    }

    pub fn writeFixed32Raw(self: *Encoder, value: u32) Error!void {
        var tmp: [4]u8 = undefined;
        std.mem.writeInt(u32, &tmp, value, .little);
        try self.writeSlice(&tmp);
    }

    pub fn writeFixed64Raw(self: *Encoder, value: u64) Error!void {
        var tmp: [8]u8 = undefined;
        std.mem.writeInt(u64, &tmp, value, .little);
        try self.writeSlice(&tmp);
    }

    // Proto3 implicit-presence field writers (omit default zero/false/empty values).

    pub fn writeInt32(self: *Encoder, field: u29, value: i32) Error!void {
        if (value == 0) return;
        try self.writeTag(field, .varint);
        try self.writeInt32Raw(value);
    }

    pub fn writeInt64(self: *Encoder, field: u29, value: i64) Error!void {
        if (value == 0) return;
        try self.writeTag(field, .varint);
        try self.writeInt64Raw(value);
    }

    pub fn writeUint32(self: *Encoder, field: u29, value: u32) Error!void {
        if (value == 0) return;
        try self.writeTag(field, .varint);
        try self.writeVarint(value);
    }

    pub fn writeUint64(self: *Encoder, field: u29, value: u64) Error!void {
        if (value == 0) return;
        try self.writeTag(field, .varint);
        try self.writeVarint(value);
    }

    pub fn writeSint32(self: *Encoder, field: u29, value: i32) Error!void {
        if (value == 0) return;
        try self.writeTag(field, .varint);
        try self.writeSint32Raw(value);
    }

    pub fn writeSint64(self: *Encoder, field: u29, value: i64) Error!void {
        if (value == 0) return;
        try self.writeTag(field, .varint);
        try self.writeSint64Raw(value);
    }

    pub fn writeBool(self: *Encoder, field: u29, value: bool) Error!void {
        if (!value) return;
        try self.writeTag(field, .varint);
        try self.writeByte(1);
    }

    pub fn writeFixed32(self: *Encoder, field: u29, value: u32) Error!void {
        if (value == 0) return;
        try self.writeTag(field, .fixed32);
        try self.writeFixed32Raw(value);
    }

    pub fn writeSfixed32(self: *Encoder, field: u29, value: i32) Error!void {
        if (value == 0) return;
        try self.writeTag(field, .fixed32);
        try self.writeFixed32Raw(@bitCast(value));
    }

    pub fn writeFloat(self: *Encoder, field: u29, value: f32) Error!void {
        const bits: u32 = @bitCast(value);
        if (bits == 0) return;
        try self.writeTag(field, .fixed32);
        try self.writeFixed32Raw(bits);
    }

    pub fn writeFixed64(self: *Encoder, field: u29, value: u64) Error!void {
        if (value == 0) return;
        try self.writeTag(field, .fixed64);
        try self.writeFixed64Raw(value);
    }

    pub fn writeSfixed64(self: *Encoder, field: u29, value: i64) Error!void {
        if (value == 0) return;
        try self.writeTag(field, .fixed64);
        try self.writeFixed64Raw(@bitCast(value));
    }

    pub fn writeDouble(self: *Encoder, field: u29, value: f64) Error!void {
        const bits: u64 = @bitCast(value);
        if (bits == 0) return;
        try self.writeTag(field, .fixed64);
        try self.writeFixed64Raw(bits);
    }

    pub fn writeBytes(self: *Encoder, field: u29, data: []const u8) Error!void {
        if (data.len == 0) return;
        try self.writeBytesAlways(field, data);
    }

    pub fn writeBytesAlways(self: *Encoder, field: u29, data: []const u8) Error!void {
        try self.writeTag(field, .len);
        try self.writeVarint(data.len);
        try self.writeSlice(data);
    }

    pub fn writeString(self: *Encoder, field: u29, s: []const u8) Error!void {
        try self.writeBytes(field, s);
    }

    /// Encode a length-delimited submessage using exact two-pass sizing.
    /// Always emits the tag + length prefix (required for `oneof` and explicit
    /// submessage presence, even when the submessage has 0 encoded bytes).
    pub fn writeSubmessage(
        self: *Encoder,
        field: u29,
        ctx: anytype,
        comptime encodeFn: anytype,
    ) Error!void {
        var sz = Encoder.sizer();
        try encodeFn(&sz, ctx);
        const sub_len = sz.len();
        try self.writeTag(field, .len);
        try self.writeVarint(sub_len);
        if (self.count_only) {
            self.pos += sub_len;
        } else {
            if (sub_len > self.buf.len - self.pos) return error.BufferTooSmall;
            const start = self.pos;
            try encodeFn(self, ctx);
            std.debug.assert(self.pos - start == sub_len);
        }
    }
};

/// Zero-allocation Protobuf3 wire decoder with strict bounds and depth checks.
pub const Decoder = struct {
    buf: []const u8,
    pos: usize = 0,
    depth: u8 = 0,

    pub fn init(buf: []const u8) Decoder {
        return .{ .buf = buf, .pos = 0, .depth = 0 };
    }

    pub fn remaining(self: *const Decoder) usize {
        return self.buf.len - self.pos;
    }

    pub fn isEof(self: *const Decoder) bool {
        return self.pos >= self.buf.len;
    }

    pub fn readVarint(self: *Decoder) Error!u64 {
        var result: u64 = 0;
        var shift: u6 = 0;
        var count: u8 = 0;
        while (count < 10) : (count += 1) {
            if (self.pos >= self.buf.len) return error.UnexpectedEof;
            const b = self.buf[self.pos];
            self.pos += 1;
            if (count == 9) {
                if (b > 1) return error.VarintOverflow;
                result |= @as(u64, b) << 63;
                return result;
            }
            result |= @as(u64, b & 0x7F) << shift;
            if ((b & 0x80) == 0) return result;
            shift += 7;
        }
        return error.VarintOverflow;
    }

    pub fn nextTag(self: *Decoder) Error!?Tag {
        if (self.pos >= self.buf.len) return null;
        const raw = try self.readVarint();
        if (raw > std.math.maxInt(u32)) return error.InvalidFieldNumber;
        const field_num: u32 = @truncate(raw >> 3);
        if (field_num == 0) return error.InvalidFieldNumber;
        const wt_bits: u3 = @truncate(raw & 0x07);
        const wire_type: WireType = switch (wt_bits) {
            0 => .varint,
            1 => .fixed64,
            2 => .len,
            3 => .sgroup,
            4 => .egroup,
            5 => .fixed32,
            6, 7 => return error.InvalidWireType,
        };
        return .{
            .field_number = @intCast(field_num),
            .wire_type = wire_type,
        };
    }

    pub fn expectWireType(tag: Tag, expected: WireType) Error!void {
        if (tag.wire_type != expected) return error.WireTypeMismatch;
    }

    pub fn readInt32(self: *Decoder) Error!i32 {
        const raw = try self.readVarint();
        return @bitCast(@as(u32, @truncate(raw)));
    }

    pub fn readInt64(self: *Decoder) Error!i64 {
        const raw = try self.readVarint();
        return @bitCast(raw);
    }

    pub fn readUint32(self: *Decoder) Error!u32 {
        const raw = try self.readVarint();
        if (raw > std.math.maxInt(u32)) return error.ValueOutOfRange;
        return @intCast(raw);
    }

    pub fn readUint64(self: *Decoder) Error!u64 {
        return self.readVarint();
    }

    pub fn readSint32(self: *Decoder) Error!i32 {
        const raw = try self.readUint32();
        return zigzagDecode32(raw);
    }

    pub fn readSint64(self: *Decoder) Error!i64 {
        const raw = try self.readVarint();
        return zigzagDecode64(raw);
    }

    pub fn readBool(self: *Decoder) Error!bool {
        const raw = try self.readVarint();
        return raw != 0;
    }

    pub fn readFixed32(self: *Decoder) Error!u32 {
        if (self.remaining() < 4) return error.UnexpectedEof;
        const v = std.mem.readInt(u32, self.buf[self.pos..][0..4], .little);
        self.pos += 4;
        return v;
    }

    pub fn readSfixed32(self: *Decoder) Error!i32 {
        return @bitCast(try self.readFixed32());
    }

    pub fn readFloat(self: *Decoder) Error!f32 {
        return @bitCast(try self.readFixed32());
    }

    pub fn readFixed64(self: *Decoder) Error!u64 {
        if (self.remaining() < 8) return error.UnexpectedEof;
        const v = std.mem.readInt(u64, self.buf[self.pos..][0..8], .little);
        self.pos += 8;
        return v;
    }

    pub fn readSfixed64(self: *Decoder) Error!i64 {
        return @bitCast(try self.readFixed64());
    }

    pub fn readDouble(self: *Decoder) Error!f64 {
        return @bitCast(try self.readFixed64());
    }

    pub fn readBytes(self: *Decoder) Error![]const u8 {
        const len_u64 = try self.readVarint();
        if (len_u64 > self.remaining()) return error.UnexpectedEof;
        const len_usize: usize = @intCast(len_u64);
        const slice = self.buf[self.pos..][0..len_usize];
        self.pos += len_usize;
        return slice;
    }

    pub fn readString(self: *Decoder) Error![]const u8 {
        return self.readBytes();
    }

    /// Create a bounded-depth child decoder over the next length-delimited field.
    pub fn subDecoder(self: *Decoder) Error!Decoder {
        if (self.depth >= max_nesting_depth) return error.RecursionLimitExceeded;
        const slice = try self.readBytes();
        return .{
            .buf = slice,
            .pos = 0,
            .depth = self.depth + 1,
        };
    }

    /// Skip an unknown field cleanly, including bounded-depth deprecated groups.
    pub fn skipField(self: *Decoder, tag: Tag) Error!void {
        switch (tag.wire_type) {
            .varint => _ = try self.readVarint(),
            .fixed64 => {
                if (self.remaining() < 8) return error.UnexpectedEof;
                self.pos += 8;
            },
            .len => _ = try self.readBytes(),
            .fixed32 => {
                if (self.remaining() < 4) return error.UnexpectedEof;
                self.pos += 4;
            },
            .sgroup => try self.skipGroup(tag.field_number),
            .egroup => return error.MalformedGroup,
        }
    }

    fn skipGroup(self: *Decoder, group_field: u29) Error!void {
        if (self.depth >= max_nesting_depth) return error.RecursionLimitExceeded;
        self.depth += 1;
        defer self.depth -= 1;

        while (true) {
            const inner = (try self.nextTag()) orelse return error.UnexpectedEof;
            if (inner.wire_type == .egroup) {
                if (inner.field_number != group_field) return error.MalformedGroup;
                return;
            }
            try self.skipField(inner);
        }
    }
};

// --- tests ---

const testing = std.testing;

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
        try testing.expectEqual(tc.expected_len, varintSize(tc.val));
        var enc = Encoder.init(&buf);
        try enc.writeVarint(tc.val);
        try testing.expectEqual(tc.expected_len, enc.len());

        var dec = Decoder.init(enc.written());
        try testing.expectEqual(tc.val, try dec.readVarint());
        try testing.expect(dec.isEof());
    }
}

test "negative int32 encodes as 10-byte two's-complement varint" {
    var buf: [16]u8 = undefined;
    var enc = Encoder.init(&buf);
    try enc.writeInt32Raw(-1);
    const expected_neg1 = [_]u8{ 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01 };
    try testing.expectEqualSlices(u8, &expected_neg1, enc.written());

    var dec = Decoder.init(enc.written());
    try testing.expectEqual(@as(i32, -1), try dec.readInt32());

    const edge_vals = [_]i32{ std.math.minInt(i32), -65, -1, 0, 1, 127, std.math.maxInt(i32) };
    for (edge_vals) |v| {
        var e = Encoder.init(&buf);
        try e.writeInt32Raw(v);
        try testing.expectEqual(int32Size(v), e.len());
        var d = Decoder.init(e.written());
        try testing.expectEqual(v, try d.readInt32());
    }
}

test "ZigZag sint32 and sint64 round-trip across extremes" {
    const vals32 = [_]i32{ 0, -1, 1, -2, 2, -64, 64, std.math.minInt(i32), std.math.maxInt(i32) };
    for (vals32) |v| {
        try testing.expectEqual(v, zigzagDecode32(zigzagEncode32(v)));
    }
    try testing.expectEqual(@as(u32, 0), zigzagEncode32(0));
    try testing.expectEqual(@as(u32, 1), zigzagEncode32(-1));
    try testing.expectEqual(@as(u32, 2), zigzagEncode32(1));
    try testing.expectEqual(@as(u32, 0xFFFFFFFF), zigzagEncode32(std.math.minInt(i32)));

    const vals64 = [_]i64{ 0, -1, 1, -2, 2, std.math.minInt(i64), std.math.maxInt(i64) };
    for (vals64) |v| {
        try testing.expectEqual(v, zigzagDecode64(zigzagEncode64(v)));
    }
}

test "fixed32, fixed64, float, double, bytes, and string round-trip" {
    var buf: [128]u8 = undefined;
    var enc = Encoder.init(&buf);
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

    var dec = Decoder.init(enc.written());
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
    var enc = Encoder.init(&buf);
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

    var dec = Decoder.init(enc.written());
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
    var d1 = Decoder.init(&[_]u8{ 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x01 });
    try testing.expectError(error.VarintOverflow, d1.readVarint());

    // 10th byte > 1 overflows u64
    var d2 = Decoder.init(&[_]u8{ 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x02 });
    try testing.expectError(error.VarintOverflow, d2.readVarint());

    // Field number 0 is invalid
    var d3 = Decoder.init(&[_]u8{0x00});
    try testing.expectError(error.InvalidFieldNumber, d3.nextTag());

    // Wire types 6 and 7 are invalid
    var d4 = Decoder.init(&[_]u8{(1 << 3) | 6});
    try testing.expectError(error.InvalidWireType, d4.nextTag());
    var d5 = Decoder.init(&[_]u8{(1 << 3) | 7});
    try testing.expectError(error.InvalidWireType, d5.nextTag());

    // Stray EGROUP fails
    var d6 = Decoder.init(&[_]u8{(2 << 3) | 4});
    const t6 = (try d6.nextTag()).?;
    try testing.expectError(error.MalformedGroup, d6.skipField(t6));

    // Mismatched EGROUP field number fails
    var d7 = Decoder.init(&[_]u8{ (2 << 3) | 3, (3 << 3) | 4 });
    const t7 = (try d7.nextTag()).?;
    try testing.expectError(error.MalformedGroup, d7.skipField(t7));

    // Deeply nested SGROUP exceeding max_nesting_depth fails cleanly
    var deep_groups: [max_nesting_depth + 2]u8 = @splat((1 << 3) | 3);
    var d8 = Decoder.init(&deep_groups);
    const t8 = (try d8.nextTag()).?;
    try testing.expectError(error.RecursionLimitExceeded, d8.skipField(t8));

    // BufferTooSmall when encoding into insufficient slice
    var tiny: [2]u8 = undefined;
    var enc = Encoder.init(&tiny);
    try testing.expectError(error.BufferTooSmall, enc.writeFixed32(1, 0x12345678));
}
