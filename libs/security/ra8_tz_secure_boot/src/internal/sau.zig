//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed five-region secure-boot SAU partition programmed at reset.
//! Region order is a published contract indexed by SWD SAU_RNR dumps.

const partition = @import("partition.zig");
const regs = @import("regs.zig");

/// Published contract. Do not reorder.
pub const Region = enum(u8) {
    code_nsc = 0,
    ns_mram = 1,
    /// Legacy published alias name: maps the MRAM NSC window at 0x12000000
    /// (bit-28 NS MRAM alias, NOT SRAM 0x32000000). Verify against RA8D2 HUM
    /// before altering region order or bounds.
    sram_nsc = 2,
    ns_sram = 3,
    /// Bit-28 NS peripheral alias (0x50000000..0x5FFFFFFF). CPU1 configures
    /// its own SAU for IPC at 0x40020000 (RA8FW-357 / RA8FW-510).
    ns_periph = 4,

    pub const count: usize = 5;
};

/// Base+size form; `ra8_sau_configure()` derives the `base + size - 32` RLAR limit.
pub const regions = [Region.count]partition.SauRegion{
    .{ .base = 0x10000000, .size = 0x00100000, .attr = .nsc },
    .{ .base = 0x12080000, .size = 0x00080000, .attr = .ns },
    .{ .base = 0x12000000, .size = 0x00010000, .attr = .nsc },
    .{ .base = 0x32100000, .size = 0x00100000, .attr = .ns },
    .{ .base = 0x50000000, .size = 0x10000000, .attr = .ns },
};

/// Unmapped memory stays Secure (default-deny).
pub const all_ns: bool = false;

pub fn supported(implemented: u8) bool {
    return implemented >= Region.count;
}

pub const descriptor: partition.Partition = .{
    .sau_regions = &regions,
    .sram_boundary = null,
    .sau_region_count = Region.count,
    .sau_all_ns = all_ns,
};

pub fn window(region: Region) partition.SauRegion {
    return regions[@backingInt(region)];
}

test "sau: the published region order is what the table actually holds" {
    const std = @import("std");
    try std.testing.expectEqual(@as(usize, 5), Region.count);
    try std.testing.expectEqual(@as(usize, 0x10000000), window(.code_nsc).base);
    try std.testing.expectEqual(@as(usize, 0x12080000), window(.ns_mram).base);
    try std.testing.expectEqual(@as(usize, 0x12000000), window(.sram_nsc).base);
    try std.testing.expectEqual(@as(usize, 0x32100000), window(.ns_sram).base);
    try std.testing.expectEqual(@as(usize, 0x50000000), window(.ns_periph).base);
}

test "sau: only the two veneer aliases are NSC" {
    const std = @import("std");
    try std.testing.expectEqual(partition.SauAttr.nsc, window(.code_nsc).attr);
    try std.testing.expectEqual(partition.SauAttr.nsc, window(.sram_nsc).attr);
    try std.testing.expectEqual(partition.SauAttr.ns, window(.ns_mram).attr);
    try std.testing.expectEqual(partition.SauAttr.ns, window(.ns_sram).attr);
    try std.testing.expectEqual(partition.SauAttr.ns, window(.ns_periph).attr);
}

test "sau: the reset path's own partition passes the validator that guards apply" {
    const std = @import("std");
    try std.testing.expectEqual(regs.Err.ok, partition.validate(&descriptor, Region.count));
}

test "sau: silicon short of five regions cannot hold this partition" {
    const std = @import("std");
    try std.testing.expect(!supported(4));
    try std.testing.expect(supported(5));
    try std.testing.expect(supported(8));
    try std.testing.expectEqual(
        regs.Err.not_supported,
        partition.validate(&descriptor, 4),
    );
}

test "sau: no two windows overlap" {
    const std = @import("std");
    for (regions, 0..) |mine, i| {
        const my_top = mine.base + mine.size;
        for (regions[i + 1 ..]) |theirs| {
            const their_top = theirs.base + theirs.size;
            try std.testing.expect(my_top <= theirs.base or their_top <= mine.base);
        }
    }
}

test "sau: unmapped memory stays Secure" {
    const std = @import("std");
    try std.testing.expect(!all_ns);
    try std.testing.expect(!descriptor.sau_all_ns);
}

test "sau: the NS image window is the upper half of MRAM, not the whole bank" {
    const std = @import("std");
    const ns_mram = window(.ns_mram);
    try std.testing.expectEqual(@as(u32, 0x80000), ns_mram.size);
    try std.testing.expect(ns_mram.base > 0x12000000);
}

test "sau: the NS windows sit at the bit-28 Non-secure aliases" {
    const std = @import("std");
    const alias_bit: u32 = 1 << 28;
    try std.testing.expect(window(.ns_mram).base & alias_bit != 0);
    try std.testing.expect(window(.ns_sram).base & alias_bit != 0);
    try std.testing.expect(window(.ns_periph).base & alias_bit != 0);
}

test "sau: the NS peripheral window covers IPC's NS alias, not its secure base" {
    const std = @import("std");
    const periph = window(.ns_periph);
    const in_window = 0x5002_0000 >= periph.base and 0x5002_0000 < periph.base + periph.size;
    const secure_base_in_window = 0x4002_0000 >= periph.base and 0x4002_0000 < periph.base + periph.size;
    try std.testing.expect(in_window);
    try std.testing.expect(!secure_base_in_window);
}
