//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Strict zero-allocation ASN.1 DER reader & bounded DER writer for X.509 v3
//! certificate verification and deterministic test certificate generation.

const std = @import("std");

pub const DerError = error{
    UnexpectedEof,
    UnexpectedTag,
    InvalidLength,
    NonCanonicalDer,
    InvalidBitString,
    InvalidBoolean,
    InvalidInteger,
    InvalidTime,
    TrailingBytes,
    BufferTooSmall,
};

pub const Tag = struct {
    pub const boolean: u8 = 0x01;
    pub const integer: u8 = 0x02;
    pub const bit_string: u8 = 0x03;
    pub const octet_string: u8 = 0x04;
    pub const null_tag: u8 = 0x05;
    pub const oid: u8 = 0x06;
    pub const utf8_string: u8 = 0x0C;
    pub const printable_string: u8 = 0x13;
    pub const teletex_string: u8 = 0x14;
    pub const ia5_string: u8 = 0x16;
    pub const utc_time: u8 = 0x17;
    pub const generalized_time: u8 = 0x18;
    pub const sequence: u8 = 0x30;
    pub const set: u8 = 0x31;
    pub const ctx_constructed_0: u8 = 0xA0;
    pub const ctx_constructed_1: u8 = 0xA1;
    pub const ctx_constructed_3: u8 = 0xA3;
    pub const ctx_primitive_2: u8 = 0x82; // SAN dNSName
    pub const ctx_primitive_7: u8 = 0x87; // SAN iPAddress
};

/// Canonical DER-encoded OID value bytes (without tag/length).
pub const Oid = struct {
    pub const ed25519 = [_]u8{ 0x2B, 0x65, 0x70 };
    pub const ec_public_key = [_]u8{ 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x02, 0x01 };
    pub const secp256r1 = [_]u8{ 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x03, 0x01, 0x07 };
    pub const ecdsa_with_sha256 = [_]u8{ 0x2A, 0x86, 0x48, 0xCE, 0x3D, 0x04, 0x03, 0x02 };
    pub const common_name = [_]u8{ 0x55, 0x04, 0x03 };
    pub const ext_key_usage = [_]u8{ 0x55, 0x1D, 0x0F };
    pub const ext_subject_alt_name = [_]u8{ 0x55, 0x1D, 0x11 };
    pub const ext_basic_constraints = [_]u8{ 0x55, 0x1D, 0x13 };
    pub const ext_name_constraints = [_]u8{ 0x55, 0x1D, 0x1E };
    pub const ext_extended_key_usage = [_]u8{ 0x55, 0x1D, 0x25 };
    pub const ext_subject_key_id = [_]u8{ 0x55, 0x1D, 0x0E };
    pub const ext_authority_key_id = [_]u8{ 0x55, 0x1D, 0x23 };
    pub const eku_server_auth = [_]u8{ 0x2B, 0x06, 0x01, 0x05, 0x05, 0x07, 0x03, 0x01 };
    pub const eku_client_auth = [_]u8{ 0x2B, 0x06, 0x01, 0x05, 0x05, 0x07, 0x03, 0x02 };
    pub const eku_any = [_]u8{ 0x55, 0x1D, 0x25, 0x00 };
};

pub const Tlv = struct {
    tag: u8,
    raw: []const u8,
    value: []const u8,

    pub fn reader(self: Tlv) DerReader {
        return DerReader.init(self.value);
    }
};

/// Strict zero-allocation DER stream reader.
pub const DerReader = struct {
    data: []const u8,
    pos: usize = 0,

    pub fn init(data: []const u8) DerReader {
        return .{ .data = data, .pos = 0 };
    }

    pub fn remaining(self: DerReader) usize {
        return self.data.len - self.pos;
    }

    pub fn isEmpty(self: DerReader) bool {
        return self.pos == self.data.len;
    }

    pub fn peekTag(self: DerReader) ?u8 {
        if (self.pos >= self.data.len) return null;
        return self.data[self.pos];
    }

    pub fn expectEnd(self: DerReader) DerError!void {
        if (self.pos != self.data.len) return DerError.TrailingBytes;
    }

    pub fn next(self: *DerReader) DerError!Tlv {
        if (self.pos >= self.data.len) return DerError.UnexpectedEof;
        const start = self.pos;
        const tag = self.data[self.pos];
        // High-tag-number form (low 5 bits all 1s) is unused in X.509 profiles we accept.
        if ((tag & 0x1F) == 0x1F) return DerError.NonCanonicalDer;
        self.pos += 1;

        if (self.pos >= self.data.len) return DerError.UnexpectedEof;
        const first_len = self.data[self.pos];
        self.pos += 1;

        var len: usize = 0;
        if ((first_len & 0x80) == 0) {
            len = first_len;
        } else {
            const num_bytes: usize = first_len & 0x7F;
            if (num_bytes == 0 or num_bytes > 4) return DerError.InvalidLength;
            if (num_bytes > self.data.len - self.pos) return DerError.UnexpectedEof;
            // Canonical DER: no leading zero byte in multi-byte length.
            if (self.data[self.pos] == 0) return DerError.NonCanonicalDer;
            for (0..num_bytes) |_| {
                len = (len << 8) | self.data[self.pos];
                self.pos += 1;
            }
            // Canonical DER: long form forbidden for lengths < 128.
            if (len < 128) return DerError.NonCanonicalDer;
        }

        if (len > self.data.len - self.pos) return DerError.UnexpectedEof;
        const val_start = self.pos;
        self.pos += len;
        return .{
            .tag = tag,
            .raw = self.data[start..self.pos],
            .value = self.data[val_start..self.pos],
        };
    }

    pub fn expectTag(self: *DerReader, expected: u8) DerError!Tlv {
        const tlv = try self.next();
        if (tlv.tag != expected) return DerError.UnexpectedTag;
        return tlv;
    }

    pub fn readSequence(self: *DerReader) DerError!DerReader {
        const tlv = try self.expectTag(Tag.sequence);
        return tlv.reader();
    }

    pub fn readBoolean(self: *DerReader) DerError!bool {
        const tlv = try self.expectTag(Tag.boolean);
        if (tlv.value.len != 1) return DerError.InvalidBoolean;
        return switch (tlv.value[0]) {
            0x00 => false,
            0xFF => true,
            else => DerError.NonCanonicalDer,
        };
    }

    pub fn readIntegerBytes(self: *DerReader) DerError![]const u8 {
        const tlv = try self.expectTag(Tag.integer);
        if (tlv.value.len == 0) return DerError.InvalidInteger;
        if (tlv.value.len > 1) {
            const b0 = tlv.value[0];
            const b1 = tlv.value[1];
            if ((b0 == 0x00 and (b1 & 0x80) == 0) or (b0 == 0xFF and (b1 & 0x80) != 0)) {
                return DerError.NonCanonicalDer;
            }
        }
        return tlv.value;
    }

    pub fn readSmallNonNegativeInt(self: *DerReader) DerError!u32 {
        const bytes = try self.readIntegerBytes();
        if ((bytes[0] & 0x80) != 0) return DerError.InvalidInteger;
        var slice = bytes;
        if (slice.len > 1 and slice[0] == 0x00) slice = slice[1..];
        if (slice.len > 4) return DerError.InvalidInteger;
        var v: u32 = 0;
        for (slice) |b| v = (v << 8) | b;
        return v;
    }

    pub fn readOid(self: *DerReader) DerError![]const u8 {
        const tlv = try self.expectTag(Tag.oid);
        if (tlv.value.len == 0) return DerError.NonCanonicalDer;
        return tlv.value;
    }

    /// Reads a BIT STRING, returning `(unused_bits, content_bytes)`.
    pub fn readBitStringRaw(self: *DerReader) DerError!struct { unused_bits: u8, bytes: []const u8 } {
        const tlv = try self.expectTag(Tag.bit_string);
        if (tlv.value.len == 0) return DerError.InvalidBitString;
        const unused = tlv.value[0];
        if (unused > 7) return DerError.InvalidBitString;
        const body = tlv.value[1..];
        if (body.len == 0 and unused != 0) return DerError.InvalidBitString;
        if (body.len > 0 and unused > 0) {
            const mask: u8 = (@as(u8, 1) << @intCast(unused)) - 1;
            if ((body[body.len - 1] & mask) != 0) return DerError.NonCanonicalDer;
        }
        return .{ .unused_bits = unused, .bytes = body };
    }

    /// Reads an octet-aligned BIT STRING (unused_bits == 0), as required for keys & signatures.
    pub fn readBitString(self: *DerReader) DerError![]const u8 {
        const bs = try self.readBitStringRaw();
        if (bs.unused_bits != 0) return DerError.InvalidBitString;
        return bs.bytes;
    }

    pub fn readOctetString(self: *DerReader) DerError![]const u8 {
        const tlv = try self.expectTag(Tag.octet_string);
        return tlv.value;
    }

    /// Parses UTCTime (RFC 5280 §4.1.2.5.1) or GeneralizedTime (§4.1.2.5.2) into Unix seconds.
    pub fn readTime(self: *DerReader) DerError!i64 {
        const tlv = try self.next();
        return switch (tlv.tag) {
            Tag.utc_time => parseUtcTime(tlv.value),
            Tag.generalized_time => parseGeneralizedTime(tlv.value),
            else => DerError.UnexpectedTag,
        };
    }
};

fn parseDigits2(s: []const u8) DerError!u32 {
    if (s.len < 2) return DerError.InvalidTime;
    if (s[0] < '0' or s[0] > '9' or s[1] < '0' or s[1] > '9') return DerError.InvalidTime;
    return @as(u32, s[0] - '0') * 10 + @as(u32, s[1] - '0');
}

fn parseUtcTime(s: []const u8) DerError!i64 {
    // Strictly YYMMDDHHMMSSZ (13 bytes) per RFC 5280 DER profile.
    if (s.len != 13 or s[12] != 'Z') return DerError.InvalidTime;
    const yy = try parseDigits2(s[0..2]);
    const year: i32 = if (yy >= 50) @as(i32, @intCast(1900 + yy)) else @as(i32, @intCast(2000 + yy));
    const month = try parseDigits2(s[2..4]);
    const day = try parseDigits2(s[4..6]);
    const hour = try parseDigits2(s[6..8]);
    const minute = try parseDigits2(s[8..10]);
    const second = try parseDigits2(s[10..12]);
    return civilToUnix(year, month, day, hour, minute, second);
}

fn parseGeneralizedTime(s: []const u8) DerError!i64 {
    // Strictly YYYYMMDDHHMMSSZ (15 bytes) per RFC 5280 DER profile.
    if (s.len != 15 or s[14] != 'Z') return DerError.InvalidTime;
    const cc = try parseDigits2(s[0..2]);
    const yy = try parseDigits2(s[2..4]);
    const year: i32 = @intCast(cc * 100 + yy);
    const month = try parseDigits2(s[4..6]);
    const day = try parseDigits2(s[6..8]);
    const hour = try parseDigits2(s[8..10]);
    const minute = try parseDigits2(s[10..12]);
    const second = try parseDigits2(s[12..14]);
    return civilToUnix(year, month, day, hour, minute, second);
}

fn isLeapYear(y: i32) bool {
    return (@mod(y, 4) == 0 and @mod(y, 100) != 0) or (@mod(y, 400) == 0);
}

/// Howard Hinnant's civil-from-days inverse: exact UTC timestamp without stdlib OS dependencies.
pub fn civilToUnix(year: i32, month: u32, day: u32, hour: u32, minute: u32, second: u32) DerError!i64 {
    if (month < 1 or month > 12) return DerError.InvalidTime;
    const dim: [12]u32 = .{ 31, if (isLeapYear(year)) 29 else 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 };
    if (day < 1 or day > dim[month - 1]) return DerError.InvalidTime;
    if (hour > 23 or minute > 59 or second > 59) return DerError.InvalidTime;

    const y: i64 = @as(i64, year) - (if (month <= 2) @as(i64, 1) else 0);
    const era: i64 = @divFloor(y, 400);
    const yoe: i64 = y - era * 400;
    const m: i64 = @intCast(month);
    const d: i64 = @intCast(day);
    const doy: i64 = @divFloor(153 * (m + (if (m > 2) @as(i64, -3) else 9)) + 2, 5) + d - 1;
    const doe: i64 = yoe * 365 + @divFloor(yoe, 4) - @divFloor(yoe, 100) + doy;
    const days: i64 = era * 146097 + doe - 719468;
    return days * 86400 + @as(i64, hour) * 3600 + @as(i64, minute) * 60 + @as(i64, second);
}

/// Bounded zero-allocation DER writer (builds from back-to-front or TLV wrapping).
pub const DerWriter = struct {
    buf: []u8,
    pos: usize = 0,

    pub fn init(buf: []u8) DerWriter {
        return .{ .buf = buf, .pos = 0 };
    }

    pub fn written(self: DerWriter) []const u8 {
        return self.buf[0..self.pos];
    }

    pub fn writeRaw(self: *DerWriter, bytes: []const u8) DerError!void {
        if (bytes.len > self.buf.len - self.pos) return DerError.BufferTooSmall;
        @memcpy(self.buf[self.pos .. self.pos + bytes.len], bytes);
        self.pos += bytes.len;
    }

    pub fn writeTlv(self: *DerWriter, tag: u8, value: []const u8) DerError!void {
        var hdr: [6]u8 = undefined;
        hdr[0] = tag;
        var hlen: usize = 2;
        if (value.len < 128) {
            hdr[1] = @intCast(value.len);
        } else if (value.len <= 0xFF) {
            hdr[1] = 0x81;
            hdr[2] = @intCast(value.len);
            hlen = 3;
        } else if (value.len <= 0xFFFF) {
            hdr[1] = 0x82;
            hdr[2] = @intCast(value.len >> 8);
            hdr[3] = @intCast(value.len & 0xFF);
            hlen = 4;
        } else {
            return DerError.InvalidLength;
        }
        try self.writeRaw(hdr[0..hlen]);
        try self.writeRaw(value);
    }

    pub fn writeOid(self: *DerWriter, oid_bytes: []const u8) DerError!void {
        try self.writeTlv(Tag.oid, oid_bytes);
    }

    pub fn writeBitString(self: *DerWriter, bytes: []const u8) DerError!void {
        if (bytes.len + 1 > 2048) return DerError.BufferTooSmall;
        var hdr: [6]u8 = undefined;
        hdr[0] = Tag.bit_string;
        const total = bytes.len + 1;
        var hlen: usize = 2;
        if (total < 128) {
            hdr[1] = @intCast(total);
        } else if (total <= 0xFF) {
            hdr[1] = 0x81;
            hdr[2] = @intCast(total);
            hlen = 3;
        } else {
            hdr[1] = 0x82;
            hdr[2] = @intCast(total >> 8);
            hdr[3] = @intCast(total & 0xFF);
            hlen = 4;
        }
        try self.writeRaw(hdr[0..hlen]);
        try self.writeRaw(&.{0x00}); // 0 unused bits
        try self.writeRaw(bytes);
    }

    pub fn writeSmallInt(self: *DerWriter, val: u32) DerError!void {
        var tmp: [5]u8 = undefined;
        if (val == 0) {
            try self.writeTlv(Tag.integer, &.{0x00});
            return;
        }
        std.mem.writeInt(u32, tmp[1..5], val, .big);
        var start: usize = 1;
        while (start < 4 and tmp[start] == 0) start += 1;
        if ((tmp[start] & 0x80) != 0) {
            start -= 1;
            tmp[start] = 0x00;
        }
        try self.writeTlv(Tag.integer, tmp[start..5]);
    }
};
