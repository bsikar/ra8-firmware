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
