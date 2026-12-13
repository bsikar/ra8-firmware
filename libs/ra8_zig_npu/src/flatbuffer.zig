//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounds-checked, zero-allocation FlatBuffers binary reader for freestanding
//! targets. Every offset, vtable, vector length, and string slice is validated
//! against the backing byte slice before any read, preventing out-of-bounds
//! accesses, integer overflows, or unaligned pointer dereferences.

const std = @import("std");

pub const Error = error{
    BufferTooSmall,
    InvalidIdentifier,
    InvalidOffset,
    InvalidVTable,
    OutOfBounds,
    LengthOverflow,
};

/// Read a little-endian integer of type `T` at `pos`, checking bounds strictly.
pub fn readInt(comptime T: type, buf: []const u8, pos: usize) Error!T {
    const size = @sizeOf(T);
    if (pos > buf.len or size > buf.len - pos) return error.OutOfBounds;
    return std.mem.readInt(T, buf[pos..][0..size], .little);
}

/// Read an IEEE-754 little-endian `f32` at `pos`, checking bounds strictly.
pub fn readF32(buf: []const u8, pos: usize) Error!f32 {
    const bits = try readInt(u32, buf, pos);
    return @bitCast(bits);
}

/// Read a raw byte slice `buf[pos .. pos + len]`, checking overflow and bounds.
pub fn readSlice(buf: []const u8, pos: usize, len: usize) Error![]const u8 {
    if (pos > buf.len or len > buf.len - pos) return error.OutOfBounds;
    return buf[pos .. pos + len];
}

/// Top-level FlatBuffer binary container.
pub const Reader = struct {
    buf: []const u8,

    /// Construct a reader over `buf`. A valid FlatBuffer must hold at least
    /// the 4-byte root table uoffset.
    pub fn init(buf: []const u8) Error!Reader {
        if (buf.len < 4) return error.BufferTooSmall;
        return .{ .buf = buf };
    }

    /// Verify the 4-byte file identifier at bytes `[4..8]` (e.g. `"TFL3"`).
    pub fn expectIdentifier(self: Reader, expected: *const [4]u8) Error!void {
        if (self.buf.len < 8) return error.BufferTooSmall;
        if (!std.mem.eql(u8, self.buf[4..8], expected)) {
            return error.InvalidIdentifier;
        }
    }

    /// Parse and validate the root table referenced by the uoffset at byte 0.
    pub fn rootTable(self: Reader) Error!Table {
        const uoff = try readInt(u32, self.buf, 0);
        if (uoff < 4) return error.InvalidOffset;
        return Table.init(self.buf, @intCast(uoff));
    }
};

/// Bounds-checked vector of fixed-width little-endian scalar elements.
pub fn ScalarVector(comptime T: type) type {
    return struct {
        buf: []const u8,
        data_pos: usize,
        length: usize,

        const Self = @This();

        pub fn len(self: Self) usize {
            return self.length;
        }

        pub fn get(self: Self, index: usize) Error!T {
            if (index >= self.length) return error.OutOfBounds;
            const elem_size = @sizeOf(T);
            const off = self.data_pos + index * elem_size;
            if (T == f32) {
                return readF32(self.buf, off);
            }
            if (T == bool) {
                return (try readInt(u8, self.buf, off)) != 0;
            }
            return readInt(T, self.buf, off);
        }
    };
}

/// Bounds-checked vector of FlatBuffer table uoffsets.
pub const TableVector = struct {
    buf: []const u8,
    data_pos: usize,
    length: usize,

    pub fn len(self: TableVector) usize {
        return self.length;
    }

    pub fn get(self: TableVector, index: usize) Error!Table {
        if (index >= self.length) return error.OutOfBounds;
        const slot_pos = self.data_pos + index * 4;
        const rel = try readInt(u32, self.buf, slot_pos);
        if (rel == 0) return error.InvalidOffset;
        const target = std.math.add(usize, slot_pos, @intCast(rel)) catch
            return error.InvalidOffset;
        return Table.init(self.buf, target);
    }
};

/// Validated FlatBuffer table with pre-checked vtable bounds.
pub const Table = struct {
    buf: []const u8,
    pos: usize,
    vtable_pos: usize,
    vtable_len: usize,
    table_len: usize,

    /// Construct and validate a table at byte offset `pos` in `buf`.
    pub fn init(buf: []const u8, pos: usize) Error!Table {
        if (pos >= buf.len or buf.len - pos < 4) return error.OutOfBounds;
        const soff = try readInt(i32, buf, pos);
        const vtable_pos: usize = blk: {
            if (soff >= 0) {
                const delta: usize = @intCast(soff);
                if (delta > pos) return error.InvalidVTable;
                break :blk pos - delta;
            } else {
                const mag: i64 = -@as(i64, soff);
                const delta: usize = std.math.cast(usize, mag) orelse
                    return error.InvalidVTable;
                break :blk std.math.add(usize, pos, delta) catch
                    return error.InvalidVTable;
            }
        };

        if (vtable_pos >= buf.len or buf.len - vtable_pos < 4) {
            return error.InvalidVTable;
        }
        const vt_len: usize = try readInt(u16, buf, vtable_pos);
        const tbl_len: usize = try readInt(u16, buf, vtable_pos + 2);
        if (vt_len < 4 or (vt_len & 1) != 0) return error.InvalidVTable;
        if (vt_len > buf.len - vtable_pos) return error.InvalidVTable;
        if (tbl_len < 4 or tbl_len > buf.len - pos) return error.InvalidVTable;

        return .{
            .buf = buf,
            .pos = pos,
            .vtable_pos = vtable_pos,
            .vtable_len = vt_len,
            .table_len = tbl_len,
        };
    }

    /// Resolve a vtable slot offset (`VT_*`, >= 4 and even) to a byte position
    /// inside this table, or `null` when the field is omitted.
    pub fn fieldPos(self: Table, vt_offset: u16) Error!?usize {
        if (vt_offset < 4 or (vt_offset & 1) != 0) return error.InvalidVTable;
        if (vt_offset >= self.vtable_len) return null;
        const rel: usize = try readInt(u16, self.buf, self.vtable_pos + vt_offset);
        if (rel == 0) return null;
        if (rel < 4 or rel >= self.table_len) return error.InvalidVTable;
        return self.pos + rel;
    }

    fn checkFieldExtent(self: Table, pos: usize, size: usize) Error!void {
        const rel = pos - self.pos;
        if (size > self.table_len - rel) return error.OutOfBounds;
    }

    /// Read an integer scalar field, returning `default` if absent.
    pub fn readScalar(self: Table, comptime T: type, vt_offset: u16, default: T) Error!T {
        const pos = (try self.fieldPos(vt_offset)) orelse return default;
        try self.checkFieldExtent(pos, @sizeOf(T));
        return readInt(T, self.buf, pos);
    }

    /// Read a boolean field, returning `default` if absent.
    pub fn readBool(self: Table, vt_offset: u16, default: bool) Error!bool {
        const pos = (try self.fieldPos(vt_offset)) orelse return default;
        try self.checkFieldExtent(pos, 1);
        return (try readInt(u8, self.buf, pos)) != 0;
    }

    /// Read an `f32` field, returning `default` if absent.
    pub fn readFloat32(self: Table, vt_offset: u16, default: f32) Error!f32 {
        const pos = (try self.fieldPos(vt_offset)) orelse return default;
        try self.checkFieldExtent(pos, 4);
        return readF32(self.buf, pos);
    }

    /// Follow a uoffset field to a nested table, or return `null` if absent.
    pub fn readTable(self: Table, vt_offset: u16) Error!?Table {
        const pos = (try self.fieldPos(vt_offset)) orelse return null;
        try self.checkFieldExtent(pos, 4);
        const rel = try readInt(u32, self.buf, pos);
        if (rel == 0) return error.InvalidOffset;
        const target = std.math.add(usize, pos, @intCast(rel)) catch
            return error.InvalidOffset;
        return try Table.init(self.buf, target);
    }

    /// Follow a uoffset field to a vector header, returning `(data_pos, len)`.
    fn readVectorHeader(self: Table, vt_offset: u16, elem_size: usize) Error!?struct {
        data_pos: usize,
        len: usize,
    } {
        const pos = (try self.fieldPos(vt_offset)) orelse return null;
        try self.checkFieldExtent(pos, 4);
        const rel = try readInt(u32, self.buf, pos);
        if (rel == 0) return error.InvalidOffset;
        const vec_pos = std.math.add(usize, pos, @intCast(rel)) catch
            return error.InvalidOffset;
        const count: usize = @intCast(try readInt(u32, self.buf, vec_pos));
        const data_pos = std.math.add(usize, vec_pos, 4) catch
            return error.OutOfBounds;
        const total_bytes = std.math.mul(usize, count, elem_size) catch
            return error.LengthOverflow;
        if (data_pos > self.buf.len or total_bytes > self.buf.len - data_pos) {
            return error.OutOfBounds;
        }
        return .{ .data_pos = data_pos, .len = count };
    }

    /// Read a FlatBuffer string field (zero-copy slice without NUL).
    pub fn readString(self: Table, vt_offset: u16) Error!?[]const u8 {
        const hdr = (try self.readVectorHeader(vt_offset, 1)) orelse return null;
        return try readSlice(self.buf, hdr.data_pos, hdr.len);
    }

    /// Read a byte vector (`[ubyte]`) zero-copy.
    pub fn readByteVector(self: Table, vt_offset: u16) Error!?[]const u8 {
        const hdr = (try self.readVectorHeader(vt_offset, 1)) orelse return null;
        return try readSlice(self.buf, hdr.data_pos, hdr.len);
    }

    /// Read a typed scalar vector (`[i32]`, `[f32]`, `[i64]`, etc.).
    pub fn readScalarVector(
        self: Table,
        comptime T: type,
        vt_offset: u16,
    ) Error!?ScalarVector(T) {
        const hdr = (try self.readVectorHeader(vt_offset, @sizeOf(T))) orelse return null;
        return .{
            .buf = self.buf,
            .data_pos = hdr.data_pos,
            .length = hdr.len,
        };
    }

    /// Read a vector of nested tables (`[Table]`).
    pub fn readTableVector(self: Table, vt_offset: u16) Error!?TableVector {
        const hdr = (try self.readVectorHeader(vt_offset, 4)) orelse return null;
        return .{
            .buf = self.buf,
            .data_pos = hdr.data_pos,
            .length = hdr.len,
        };
    }
};
