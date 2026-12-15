//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! IEEE 802.3 / ISO 3309 CRC-32 (reflected polynomial 0xEDB88320).
//! Freestanding, zero-heap, 1 KiB comptime lookup table in .rodata.

pub const polynomial: u32 = 0xEDB8_8320;

const lookup_table: [256]u32 = blk: {
    @setEvalBranchQuota(10_000);
    var table: [256]u32 = undefined;
    for (0..256) |i| {
        var crc: u32 = @intCast(i);
        for (0..8) |_| {
            if ((crc & 1) != 0) {
                crc = (crc >> 1) ^ polynomial;
            } else {
                crc >>= 1;
            }
        }
        table[i] = crc;
    }
    break :blk table;
};

/// Incremental IEEE CRC-32 accumulator.
pub const Crc32 = struct {
    state: u32 = 0xFFFF_FFFF,

    pub fn init() Crc32 {
        return .{ .state = 0xFFFF_FFFF };
    }

    pub fn reset(self: *Crc32) void {
        self.state = 0xFFFF_FFFF;
    }

    pub fn update(self: *Crc32, bytes: []const u8) void {
        var crc = self.state;
        for (bytes) |byte| {
            const idx: u8 = @truncate(crc ^ byte);
            crc = (crc >> 8) ^ lookup_table[idx];
        }
        self.state = crc;
    }

    pub fn final(self: Crc32) u32 {
        return self.state ^ 0xFFFF_FFFF;
    }
};

/// Compute IEEE CRC-32 of a contiguous byte slice in one call.
pub fn checksum(bytes: []const u8) u32 {
    var crc = Crc32.init();
    crc.update(bytes);
    return crc.final();
}
