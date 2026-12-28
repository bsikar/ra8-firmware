// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
// RA8D2/RA8P1 silicon memory map & capacity constants (Renesas R01UH1090EJ).
const ra8_mem_mram_base: usize = 0x0200_0000;
const ra8_mem_itcm_base: usize = 0x0000_0000;
const ra8_mem_dtcm_base: usize = 0x2000_0000;
const ra8_mem_sram_base: usize = 0x2200_0000;
const ra8_mem_mram_size: u32 = 0x0010_0000;
const ra8_mem_sram_size: u32 = 0x001A_0000;
const ra8_mem_itcm_size: u32 = 0x0001_0000;
const ra8_mem_dtcm_size: u32 = 0x0001_0000;
const ra8_cap_mram_bytes: u32 = 0x0010_0000;
const ra8_cap_user_sram_bytes: u32 = 0x001A_0000;
const ra8_cap_m85_itcm_bytes: u32 = 0x0002_0000;
const ra8_cap_m85_dtcm_bytes: u32 = 0x0002_0000;
const ra8_cap_m85_icache_bytes: u32 = 0x0000_4000;
const ra8_cap_m85_dcache_bytes: u32 = 0x0000_4000;
const ra8_cap_m33_ctcm_bytes: u32 = 0x0001_0000;
const ra8_cap_m33_stcm_bytes: u32 = 0x0001_0000;
const ra8_cap_m33_ccache_bytes: u32 = 0x0000_4000;
const ra8_cap_m33_scache_bytes: u32 = 0x0000_4000;
const ra8_cap_sram_island_bytes: u32 = 0x0020_0000;

const geom_kib: u32 = 1024;
const geom_16_kib: u32 = 0x4000;
const geom_64_kib: u32 = 0x10000;
const geom_128_kib: u32 = 0x20000;
const geom_256_kib: u32 = 0x40000;
const geom_32_kib: u32 = 0x8000;
const geom_1664_kib: u32 = 0x1A0000;
const geom_1024_kib: u32 = 0x100000;
const geom_2048_kib: u32 = 0x200000;
const geom_1792_kib: u32 = 0x1C0000;
const geom_tcm_block_bytes: u32 = 0x2000;
const geom_tcm_block_count: u32 = 16;

test "capacity constants match their cited sources" {
    try std.testing.expectEqual(geom_1024_kib, @as(u32, ra8_cap_mram_bytes));
    try std.testing.expectEqual(geom_1664_kib, @as(u32, ra8_cap_user_sram_bytes));

    try std.testing.expectEqual(geom_128_kib, @as(u32, ra8_cap_m85_itcm_bytes));
    try std.testing.expectEqual(geom_128_kib, @as(u32, ra8_cap_m85_dtcm_bytes));
    try std.testing.expectEqual(geom_16_kib, @as(u32, ra8_cap_m85_icache_bytes));
    try std.testing.expectEqual(geom_16_kib, @as(u32, ra8_cap_m85_dcache_bytes));

    try std.testing.expectEqual(geom_64_kib, @as(u32, ra8_cap_m33_ctcm_bytes));
    try std.testing.expectEqual(geom_64_kib, @as(u32, ra8_cap_m33_stcm_bytes));
    try std.testing.expectEqual(geom_16_kib, @as(u32, ra8_cap_m33_ccache_bytes));
    try std.testing.expectEqual(geom_16_kib, @as(u32, ra8_cap_m33_scache_bytes));

    try std.testing.expectEqual(geom_2048_kib, @as(u32, ra8_cap_sram_island_bytes));
}

test "per-bank splits reproduce the datasheet per-core totals" {
    const m85_tcm_total: u32 =
        @as(u32, ra8_cap_m85_itcm_bytes) + @as(u32, ra8_cap_m85_dtcm_bytes);
    const m85_cache_total: u32 =
        @as(u32, ra8_cap_m85_icache_bytes) + @as(u32, ra8_cap_m85_dcache_bytes);
    const m33_tcm_total: u32 =
        @as(u32, ra8_cap_m33_ctcm_bytes) + @as(u32, ra8_cap_m33_stcm_bytes);
    const m33_cache_total: u32 =
        @as(u32, ra8_cap_m33_ccache_bytes) + @as(u32, ra8_cap_m33_scache_bytes);

    try std.testing.expectEqual(geom_256_kib, m85_tcm_total);
    try std.testing.expectEqual(geom_32_kib, m85_cache_total);
    try std.testing.expectEqual(geom_128_kib, m33_tcm_total);
    try std.testing.expectEqual(geom_32_kib, m33_cache_total);
}

test "SRAM island accounting counts each region exactly once" {
    const m85_tcm: u32 =
        @as(u32, ra8_cap_m85_itcm_bytes) + @as(u32, ra8_cap_m85_dtcm_bytes);
    const m33_tcm: u32 =
        @as(u32, ra8_cap_m33_ctcm_bytes) + @as(u32, ra8_cap_m33_stcm_bytes);

    try std.testing.expectEqual(
        @as(u32, ra8_cap_sram_island_bytes),
        @as(u32, ra8_cap_user_sram_bytes) + m85_tcm + m33_tcm,
    );

    // Single-core SKU corroboration: same island, no M33 TCM, more user SRAM.
    try std.testing.expectEqual(
        @as(u32, ra8_cap_sram_island_bytes),
        geom_1792_kib + m85_tcm,
    );

    // User SRAM is strictly smaller than the island: TCM is carved out of it.
    try std.testing.expect(
        @as(u32, ra8_cap_user_sram_bytes) < @as(u32, ra8_cap_sram_island_bytes),
    );
}

test "declared sizes never exceed silicon capacity" {
    try std.testing.expect(@as(u32, ra8_mem_mram_size) <= @as(u32, ra8_cap_mram_bytes));
    try std.testing.expect(@as(u32, ra8_mem_sram_size) <= @as(u32, ra8_cap_user_sram_bytes));
    try std.testing.expect(@as(u32, ra8_mem_itcm_size) <= @as(u32, ra8_cap_m85_itcm_bytes));
    try std.testing.expect(@as(u32, ra8_mem_dtcm_size) <= @as(u32, ra8_cap_m85_dtcm_bytes));

    // MRAM and user SRAM are declared at full capacity.
    try std.testing.expectEqual(@as(u32, ra8_cap_mram_bytes), @as(u32, ra8_mem_mram_size));
    try std.testing.expectEqual(@as(u32, ra8_cap_user_sram_bytes), @as(u32, ra8_mem_sram_size));
}

test "M85 TCM declaration is still the 64 KiB floor" {
    try std.testing.expectEqual(geom_64_kib, @as(u32, ra8_mem_itcm_size));
    try std.testing.expectEqual(geom_64_kib, @as(u32, ra8_mem_dtcm_size));

    // The floor is half of capacity, so exactly half of each bank is unused.
    try std.testing.expectEqual(@as(u32, ra8_cap_m85_itcm_bytes), @as(u32, ra8_mem_itcm_size) * 2);
    try std.testing.expectEqual(@as(u32, ra8_cap_m85_dtcm_bytes), @as(u32, ra8_mem_dtcm_size) * 2);
}

test "M85 TCM capacity and floor are whole 8 KiB ECC blocks" {
    try std.testing.expectEqual(
        @as(u32, ra8_cap_m85_itcm_bytes),
        geom_tcm_block_bytes * geom_tcm_block_count,
    );
    try std.testing.expectEqual(@as(u32, 0), @as(u32, ra8_cap_m85_dtcm_bytes) % geom_tcm_block_bytes);
    try std.testing.expectEqual(@as(u32, 0), @as(u32, ra8_mem_itcm_size) % geom_tcm_block_bytes);
    try std.testing.expectEqual(@as(u32, 0), @as(u32, ra8_mem_dtcm_size) % geom_tcm_block_bytes);
}

test "every geometry value is a whole number of KiB" {
    const values = [_]u32{
        @as(u32, ra8_cap_mram_bytes),
        @as(u32, ra8_cap_user_sram_bytes),
        @as(u32, ra8_cap_m85_itcm_bytes),
        @as(u32, ra8_cap_m85_dtcm_bytes),
        @as(u32, ra8_cap_m85_icache_bytes),
        @as(u32, ra8_cap_m85_dcache_bytes),
        @as(u32, ra8_cap_m33_ctcm_bytes),
        @as(u32, ra8_cap_m33_stcm_bytes),
        @as(u32, ra8_cap_m33_ccache_bytes),
        @as(u32, ra8_cap_m33_scache_bytes),
        @as(u32, ra8_cap_sram_island_bytes),
        @as(u32, ra8_mem_mram_size),
        @as(u32, ra8_mem_sram_size),
        @as(u32, ra8_mem_itcm_size),
        @as(u32, ra8_mem_dtcm_size),
    };

    for (values) |v| {
        try std.testing.expectEqual(@as(u32, 0), v % geom_kib);
        try std.testing.expect(v > 0);
    }
}

test "memory bases are unchanged" {
    try std.testing.expectEqual(@as(usize, 0x00000000), @as(usize, ra8_mem_itcm_base));
    try std.testing.expectEqual(@as(usize, 0x20000000), @as(usize, ra8_mem_dtcm_base));
    try std.testing.expectEqual(@as(usize, 0x22000000), @as(usize, ra8_mem_sram_base));
    try std.testing.expectEqual(@as(usize, 0x02000000), @as(usize, ra8_mem_mram_base));

    // The emulator maps DTCM base..base+64 KiB; the floor must still match it.
    try std.testing.expectEqual(
        @as(usize, 0x20010000),
        @as(usize, ra8_mem_dtcm_base) + @as(usize, ra8_mem_dtcm_size),
    );
}
