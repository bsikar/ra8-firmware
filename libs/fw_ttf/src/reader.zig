//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounds-checked big-endian binary reader and error definitions for SFNT /
//! TrueType font parsing. Never panics or wraps on untrusted font bytes.

const std = @import("std");

/// Unified error set for SFNT parsing, outline decoding, and rasterization.
pub const Error = error{
    /// Input ended before the requested field or slice could be read.
    UnexpectedEof,
    /// Font header magic or collection header is unrecognized or invalid.
    InvalidHeader,
    /// Required SFNT table (`head`, `hhea`, `hmtx`, `maxp`, `loca`, `glyf`, `cmap`) is absent.
    MissingRequiredTable,
    /// A table's internal layout, offset, or length is malformed or out of bounds.
    InvalidTable,
    /// Table sub-format or outline type (e.g. CFF-only `OTTO`) is unsupported.
    UnsupportedFormat,
    /// Requested glyph index is out of range or has corrupt glyph data.
    InvalidGlyph,
    /// Glyph contour flags, point counts, or coordinate streams are invalid.
    InvalidOutline,
    /// Compound glyph recursion exceeded the bounded nesting limit.
    CompoundDepthExceeded,
    /// Caller-supplied scratch buffer does not have enough space.
    ScratchExhausted,
    /// Output bitmap dimensions or stride are invalid or buffer is too small.
    InvalidBitmap,
    /// Requested scale factor is non-finite or non-positive.
    InvalidScale,
};

/// Convert a 4-byte ASCII SFNT tag literal into its big-endian `u32` form.
pub inline fn tagU32(comptime tag: *const [4]u8) u32 {
    return (@as(u32, tag[0]) << 24) |
        (@as(u32, tag[1]) << 16) |
        (@as(u32, tag[2]) << 8) |
        @as(u32, tag[3]);
}

/// Random-access bounds-checked big-endian reader over a byte slice.
pub const Reader = struct {
    bytes: []const u8,

    pub inline fn init(bytes: []const u8) Reader {
        return .{ .bytes = bytes };
    }

    pub inline fn len(self: Reader) usize {
        return self.bytes.len;
    }

    pub inline fn sliceAt(self: Reader, offset: usize, count: usize) Error![]const u8 {
        const end = std.math.add(usize, offset, count) catch return error.UnexpectedEof;
        if (end > self.bytes.len) return error.UnexpectedEof;
        return self.bytes[offset..end];
    }

    pub inline fn subReader(self: Reader, offset: usize, count: usize) Error!Reader {
        return .{ .bytes = try self.sliceAt(offset, count) };
    }

    pub inline fn subReaderFrom(self: Reader, offset: usize) Error!Reader {
        if (offset > self.bytes.len) return error.UnexpectedEof;
        return .{ .bytes = self.bytes[offset..] };
    }

    pub inline fn u8At(self: Reader, offset: usize) Error!u8 {
        const s = try self.sliceAt(offset, 1);
        return s[0];
    }

    pub inline fn i8At(self: Reader, offset: usize) Error!i8 {
        return @bitCast(try self.u8At(offset));
    }

    pub inline fn u16At(self: Reader, offset: usize) Error!u16 {
        const s = try self.sliceAt(offset, 2);
        return (@as(u16, s[0]) << 8) | @as(u16, s[1]);
    }

    pub inline fn i16At(self: Reader, offset: usize) Error!i16 {
        return @bitCast(try self.u16At(offset));
    }

    pub inline fn u32At(self: Reader, offset: usize) Error!u32 {
        const s = try self.sliceAt(offset, 4);
        return (@as(u32, s[0]) << 24) |
            (@as(u32, s[1]) << 16) |
            (@as(u32, s[2]) << 8) |
            @as(u32, s[3]);
    }

    pub inline fn i32At(self: Reader, offset: usize) Error!i32 {
        return @bitCast(try self.u32At(offset));
    }

    /// Read an OpenType F2Dot14 signed fixed-point value as `f32`.
    pub inline fn f2Dot14At(self: Reader, offset: usize) Error!f32 {
        const raw = try self.i16At(offset);
        return @as(f32, @floatFromInt(raw)) / 16384.0;
    }
};

/// Sequential cursor over a byte slice with checked big-endian reads.
pub const Cursor = struct {
    bytes: []const u8,
    pos: usize = 0,

    pub inline fn init(bytes: []const u8) Cursor {
        return .{ .bytes = bytes, .pos = 0 };
    }

    pub inline fn remaining(self: Cursor) usize {
        return self.bytes.len - self.pos;
    }

    pub inline fn skip(self: *Cursor, count: usize) Error!void {
        const end = std.math.add(usize, self.pos, count) catch return error.UnexpectedEof;
        if (end > self.bytes.len) return error.UnexpectedEof;
        self.pos = end;
    }

    pub inline fn readSlice(self: *Cursor, count: usize) Error![]const u8 {
        const end = std.math.add(usize, self.pos, count) catch return error.UnexpectedEof;
        if (end > self.bytes.len) return error.UnexpectedEof;
        const s = self.bytes[self.pos..end];
        self.pos = end;
        return s;
    }

    pub inline fn readU8(self: *Cursor) Error!u8 {
        const s = try self.readSlice(1);
        return s[0];
    }

    pub inline fn readI8(self: *Cursor) Error!i8 {
        return @bitCast(try self.readU8());
    }

    pub inline fn readU16(self: *Cursor) Error!u16 {
        const s = try self.readSlice(2);
        return (@as(u16, s[0]) << 8) | @as(u16, s[1]);
    }

    pub inline fn readI16(self: *Cursor) Error!i16 {
        return @bitCast(try self.readU16());
    }

    pub inline fn readU32(self: *Cursor) Error!u32 {
        const s = try self.readSlice(4);
        return (@as(u32, s[0]) << 24) |
            (@as(u32, s[1]) << 16) |
            (@as(u32, s[2]) << 8) |
            @as(u32, s[3]);
    }

    pub inline fn readF2Dot14(self: *Cursor) Error!f32 {
        const raw = try self.readI16();
        return @as(f32, @floatFromInt(raw)) / 16384.0;
    }
};

test "tagU32 encodes big-endian SFNT fourcc tags" {
    try std.testing.expectEqual(@as(u32, 0x68656164), tagU32("head"));
    try std.testing.expectEqual(@as(u32, 0x636D6170), tagU32("cmap"));
}

test "Reader enforces bounds and decodes big-endian fields and F2Dot14" {
    const bytes = [_]u8{ 0x12, 0x34, 0x80, 0x00, 0x40, 0x00, 0x00, 0x01 };
    const r = Reader.init(&bytes);
    try std.testing.expectEqual(@as(usize, 8), r.len());
    try std.testing.expectEqual(@as(u16, 0x1234), try r.u16At(0));
    try std.testing.expectEqual(@as(i16, -32768), try r.i16At(2));
    try std.testing.expectApproxEqAbs(@as(f32, 1.0), try r.f2Dot14At(4), 1e-6);
    try std.testing.expectEqual(@as(u32, 0x40000001), try r.u32At(4));
    try std.testing.expectError(error.UnexpectedEof, r.u16At(7));
    try std.testing.expectError(error.UnexpectedEof, r.sliceAt(std.math.maxInt(usize), 1));
    try std.testing.expectError(error.UnexpectedEof, r.subReaderFrom(9));
}

test "Cursor advances sequentially and rejects overflow/EOF" {
    const bytes = [_]u8{ 0xAB, 0x01, 0x02 };
    var cur = Cursor.init(&bytes);
    try std.testing.expectEqual(@as(usize, 3), cur.remaining());
    try std.testing.expectEqual(@as(u8, 0xAB), try cur.readU8());
    try cur.skip(1);
    try std.testing.expectEqual(@as(u8, 0x02), try cur.readU8());
    try std.testing.expectEqual(@as(usize, 0), cur.remaining());
    try std.testing.expectError(error.UnexpectedEof, cur.readU8());
    try std.testing.expectError(error.UnexpectedEof, cur.skip(std.math.maxInt(usize)));
}
