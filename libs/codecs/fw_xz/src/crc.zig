//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding table-driven CRC32 (IEEE 802.3) and CRC64 (ECMA-182) for XZ
//! stream/block/footer verification. Tables are computed at comptime so no
//! runtime initialization or dynamic memory is required.

const std = @import("std");

/// IEEE 802.3 reflected polynomial used by XZ headers, footers, index, and CRC32 check.
const crc32_poly: u32 = 0xEDB88320;

/// ECMA-182 reflected polynomial used by XZ CRC64 check.
const crc64_poly: u64 = 0xC96C5795D7870F42;

const crc32_table: [256]u32 = blk: {
    @setEvalBranchQuota(4096);
    var table: [256]u32 = undefined;
    for (&table, 0..) |*entry, i| {
        var c: u32 = @intCast(i);
        var bit: u4 = 0;
        while (bit < 8) : (bit += 1) {
            c = if ((c & 1) != 0) (c >> 1) ^ crc32_poly else (c >> 1);
        }
        entry.* = c;
    }
    break :blk table;
};

const crc64_table: [256]u64 = blk: {
    @setEvalBranchQuota(4096);
    var table: [256]u64 = undefined;
    for (&table, 0..) |*entry, i| {
        var c: u64 = @intCast(i);
        var bit: u4 = 0;
        while (bit < 8) : (bit += 1) {
            c = if ((c & 1) != 0) (c >> 1) ^ crc64_poly else (c >> 1);
        }
        entry.* = c;
    }
    break :blk table;
};

/// Incremental IEEE 802.3 CRC32 hasher.
pub const Crc32 = struct {
    state: u32 = 0xFFFFFFFF,

    pub fn init() Crc32 {
        return .{};
    }

    pub fn update(self: *Crc32, data: []const u8) void {
        var c = self.state;
        for (data) |b| {
            c = crc32_table[@as(u8, @truncate(c ^ b))] ^ (c >> 8);
        }
        self.state = c;
    }

    pub fn updateByte(self: *Crc32, b: u8) void {
        const c = self.state;
        self.state = crc32_table[@as(u8, @truncate(c ^ b))] ^ (c >> 8);
    }

    pub fn final(self: Crc32) u32 {
        return self.state ^ 0xFFFFFFFF;
    }

    pub fn hash(data: []const u8) u32 {
        var h = Crc32.init();
        h.update(data);
        return h.final();
    }
};

/// Incremental ECMA-182 CRC64 hasher.
pub const Crc64 = struct {
    state: u64 = 0xFFFFFFFFFFFFFFFF,

    pub fn init() Crc64 {
        return .{};
    }

    pub fn update(self: *Crc64, data: []const u8) void {
        var c = self.state;
        for (data) |b| {
            c = crc64_table[@as(u8, @truncate(c ^ b))] ^ (c >> 8);
        }
        self.state = c;
    }

    pub fn final(self: Crc64) u64 {
        return self.state ^ 0xFFFFFFFFFFFFFFFF;
    }

    pub fn hash(data: []const u8) u64 {
        var h = Crc64.init();
        h.update(data);
        return h.final();
    }
};

test "crc: Crc32 matches IEEE 802.3 check value across slice and byte updates" {
    const testing = std.testing;
    const check_vec = "123456789";
    try testing.expectEqual(@as(u32, 0xCBF43926), Crc32.hash(check_vec));

    var inc = Crc32.init();
    inc.update(check_vec[0..4]);
    for (check_vec[4..]) |b| inc.updateByte(b);
    try testing.expectEqual(@as(u32, 0xCBF43926), inc.final());
    try testing.expectEqual(@as(u32, 0x00000000), Crc32.hash(&.{}));
}

test "crc: Crc64 matches ECMA-182 check value incrementally" {
    const testing = std.testing;
    const check_vec = "123456789";
    try testing.expectEqual(@as(u64, 0x995DC9BBDF1939FA), Crc64.hash(check_vec));

    var inc = Crc64.init();
    inc.update(check_vec[0..3]);
    inc.update(check_vec[3..]);
    try testing.expectEqual(@as(u64, 0x995DC9BBDF1939FA), inc.final());
    try testing.expectEqual(@as(u64, 0x0000000000000000), Crc64.hash(&.{}));
}
