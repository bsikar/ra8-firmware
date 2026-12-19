//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded big-endian TLS wire reader and writer (zero heap allocation).

const std = @import("std");

pub const WireError = error{
    BufferTooSmall,
    DecodeError,
};

pub const Writer = struct {
    buf: []u8,
    pos: usize = 0,

    pub fn init(buf: []u8) Writer {
        return .{ .buf = buf, .pos = 0 };
    }

    pub fn written(self: Writer) []u8 {
        return self.buf[0..self.pos];
    }

    pub fn putU8(self: *Writer, v: u8) WireError!void {
        if (self.pos + 1 > self.buf.len) return WireError.BufferTooSmall;
        self.buf[self.pos] = v;
        self.pos += 1;
    }

    pub fn putU16(self: *Writer, v: u16) WireError!void {
        if (self.pos + 2 > self.buf.len) return WireError.BufferTooSmall;
        std.mem.writeInt(u16, self.buf[self.pos..][0..2], v, .big);
        self.pos += 2;
    }

    pub fn putU24(self: *Writer, v: u24) WireError!void {
        if (self.pos + 3 > self.buf.len) return WireError.BufferTooSmall;
        self.buf[self.pos] = @intCast((v >> 16) & 0xFF);
        self.buf[self.pos + 1] = @intCast((v >> 8) & 0xFF);
        self.buf[self.pos + 2] = @intCast(v & 0xFF);
        self.pos += 3;
    }

    pub fn putSlice(self: *Writer, data: []const u8) WireError!void {
        if (data.len > self.buf.len - self.pos) return WireError.BufferTooSmall;
        @memcpy(self.buf[self.pos .. self.pos + data.len], data);
        self.pos += data.len;
    }

    pub fn beginLen16(self: *Writer) WireError!usize {
        const off = self.pos;
        try self.putU16(0);
        return off;
    }

    pub fn finishLen16(self: *Writer, off: usize) WireError!void {
        const span = self.pos - (off + 2);
        if (span > 0xFFFF) return WireError.BufferTooSmall;
        std.mem.writeInt(u16, self.buf[off..][0..2], @intCast(span), .big);
    }

    pub fn beginLen24(self: *Writer) WireError!usize {
        const off = self.pos;
        try self.putU24(0);
        return off;
    }

    pub fn finishLen24(self: *Writer, off: usize) WireError!void {
        const span = self.pos - (off + 3);
        if (span > 0xFFFFFF) return WireError.BufferTooSmall;
        const v: u24 = @intCast(span);
        self.buf[off] = @intCast((v >> 16) & 0xFF);
        self.buf[off + 1] = @intCast((v >> 8) & 0xFF);
        self.buf[off + 2] = @intCast(v & 0xFF);
    }
};

pub const Reader = struct {
    data: []const u8,
    pos: usize = 0,

    pub fn init(data: []const u8) Reader {
        return .{ .data = data, .pos = 0 };
    }

    pub fn remaining(self: Reader) usize {
        return self.data.len - self.pos;
    }

    pub fn expectEnd(self: Reader) WireError!void {
        if (self.pos != self.data.len) return WireError.DecodeError;
    }

    pub fn readU8(self: *Reader) WireError!u8 {
        if (self.remaining() < 1) return WireError.DecodeError;
        const v = self.data[self.pos];
        self.pos += 1;
        return v;
    }

    pub fn readU16(self: *Reader) WireError!u16 {
        if (self.remaining() < 2) return WireError.DecodeError;
        const v = std.mem.readInt(u16, self.data[self.pos..][0..2], .big);
        self.pos += 2;
        return v;
    }

    pub fn readU24(self: *Reader) WireError!u24 {
        if (self.remaining() < 3) return WireError.DecodeError;
        const v: u24 = (@as(u24, self.data[self.pos]) << 16) |
            (@as(u24, self.data[self.pos + 1]) << 8) |
            @as(u24, self.data[self.pos + 2]);
        self.pos += 3;
        return v;
    }

    pub fn readSlice(self: *Reader, n: usize) WireError![]const u8 {
        if (self.remaining() < n) return WireError.DecodeError;
        const s = self.data[self.pos .. self.pos + n];
        self.pos += n;
        return s;
    }

    pub fn readVec8(self: *Reader) WireError![]const u8 {
        return self.readSlice(try self.readU8());
    }

    pub fn readVec16(self: *Reader) WireError![]const u8 {
        return self.readSlice(try self.readU16());
    }

    pub fn readVec24(self: *Reader) WireError![]const u8 {
        return self.readSlice(try self.readU24());
    }
};
