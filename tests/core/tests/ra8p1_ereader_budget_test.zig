//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Automated unit tests for RA8P1 e-reader concurrent workload memory budget (RA8FW-259).
//! Ported from `tests/core/src/test_ra8p1_ereader_budget.c`.

const std = @import("std");
const c = @import("c");

test "TCM allocations stay within 64 KiB supported floors" {
    // Silicon capacities
    try std.testing.expectEqual(
        @as(u32, c.k_ra8p1_mem_m85_itcm_cap_bytes),
        @as(u32, c.k_ra8p1_board_cap_m85_itcm_bytes),
    );
    try std.testing.expectEqual(
        @as(u32, c.k_ra8p1_mem_m85_dtcm_cap_bytes),
        @as(u32, c.k_ra8p1_board_cap_m85_dtcm_bytes),
    );

    // Supported linker floors
    try std.testing.expectEqual(
        @as(u32, c.k_ra8p1_mem_m85_itcm_floor_bytes),
        @as(u32, c.k_ra8_board_itcm_size),
    );
    try std.testing.expectEqual(
        @as(u32, c.k_ra8p1_mem_m85_dtcm_floor_bytes),
        @as(u32, c.k_ra8_board_dtcm_size),
    );

    // Allocations strictly <= floor
    try std.testing.expect(@as(u32, c.k_ra8p1_itcm_allocated_bytes) <= @as(u32, c.k_ra8p1_mem_m85_itcm_floor_bytes));
    try std.testing.expect(@as(u32, c.k_ra8p1_dtcm_allocated_bytes) <= @as(u32, c.k_ra8p1_mem_m85_dtcm_floor_bytes));

    // Exact headroom checks (32 KiB allocated, 32 KiB free)
    try std.testing.expectEqual(@as(u32, 0x8000), @as(u32, c.k_ra8p1_itcm_allocated_bytes));
    try std.testing.expectEqual(@as(u32, 0x8000), @as(u32, c.k_ra8p1_itcm_headroom_bytes));
    try std.testing.expectEqual(@as(u32, 0x8000), @as(u32, c.k_ra8p1_dtcm_allocated_bytes));
    try std.testing.expectEqual(@as(u32, 0x8000), @as(u32, c.k_ra8p1_dtcm_headroom_bytes));
}

test "On-chip SRAM partitions match hardware limits exactly" {
    // Island accounting: User SRAM + M85 TCMs (256 KiB) + M33 TCMs (128 KiB) = 2048 KiB
    const m85_tcm_total: u32 = @as(u32, c.k_ra8p1_board_cap_m85_itcm_bytes) +
        @as(u32, c.k_ra8p1_board_cap_m85_dtcm_bytes);
    const m33_tcm_total: u32 = @as(u32, c.k_ra8p1_board_cap_m33_ctcm_bytes) +
        @as(u32, c.k_ra8p1_board_cap_m33_stcm_bytes);
    try std.testing.expectEqual(
        @as(u32, c.k_ra8p1_mem_sram_island_bytes),
        @as(u32, c.k_ra8p1_mem_user_sram_cap_bytes) + m85_tcm_total + m33_tcm_total,
    );

    // SRAM0 + NOINIT + SRAM1 = 1664 KiB user SRAM
    const sram0_full: u32 = @as(u32, c.k_ra8p1_mem_sram0_limit_bytes) +
        @as(u32, c.k_ra8p1_mem_noinit_bytes);
    try std.testing.expectEqual(@as(u32, 0x100000), sram0_full); // 1 MiB
    try std.testing.expectEqual(
        @as(u32, c.k_ra8p1_mem_user_sram_cap_bytes),
        sram0_full + @as(u32, c.k_ra8p1_mem_sram1_limit_bytes),
    );

    // SRAM0 working set fit
    const sram0_used: u32 = c.ra8p1_workload_get_sram0_bytes();
    try std.testing.expect(sram0_used <= @as(u32, c.k_ra8p1_mem_sram0_limit_bytes));
    try std.testing.expectEqual(
        @as(u32, c.k_ra8p1_mem_sram0_limit_bytes),
        sram0_used + @as(u32, c.k_ra8p1_sram0_headroom_bytes),
    );

    // SRAM1 aperture fit: 64 KiB M33 + 64 KiB NS + 16 KiB IPC + 384 KiB NPU + 112 KiB DMA = 640 KiB
    const sram1_used: u32 = c.ra8p1_workload_get_sram1_bytes();
    try std.testing.expectEqual(@as(u32, c.k_ra8p1_mem_sram1_limit_bytes), sram1_used);

    // Total user SRAM working set fit
    const total_sram: u32 = c.ra8p1_workload_get_total_user_sram_bytes();
    try std.testing.expect(total_sram <= @as(u32, c.k_ra8p1_mem_user_sram_cap_bytes));
}

test "External SDRAM working memory satisfies 64 MiB baseline budget" {
    // Sum of all four subsystems: Display (8M) + Image (8M) + Book (16M) + ML (32M) = 64M
    try std.testing.expectEqual(@as(u32, 0x00800000), @as(u32, c.k_ra8p1_sdram_display_total_bytes));
    try std.testing.expectEqual(@as(u32, 0x00800000), @as(u32, c.k_ra8p1_sdram_image_total_bytes));
    try std.testing.expectEqual(@as(u32, 0x01000000), @as(u32, c.k_ra8p1_sdram_book_total_bytes));
    try std.testing.expectEqual(@as(u32, 0x02000000), @as(u32, c.k_ra8p1_sdram_ml_total_bytes));

    const sdram_total: u32 = c.ra8p1_workload_get_sdram_bytes();
    try std.testing.expectEqual(@as(u32, c.k_ra8p1_mem_sdram_ek_base_bytes), sdram_total);
    try std.testing.expectEqual(@as(u32, 0x04000000), sdram_total); // 64 MiB

    // Verify controller maximum headroom (128 MiB ceiling)
    try std.testing.expectEqual(
        @as(u32, c.k_ra8p1_mem_sdram_max_cap_bytes),
        sdram_total + @as(u32, c.k_ra8p1_sdram_ceiling_expansion_b),
    );
}

test "External OSPI NOR Flash assets fit within 128 MiB target package" {
    // Check CS0 asset total: weights (55M) + NPU (7M) + CJK font (12M) + Latin font (1.25M) + UI (2M)
    const ospi_total: u32 = c.ra8p1_workload_get_ospi_cs0_bytes();
    try std.testing.expectEqual(@as(u32, c.k_ra8p1_ospi_cs0_allocated_bytes), ospi_total);

    // Proves 78.31 MiB fits comfortably inside standard 128 MiB Octal NOR with >= 35% headroom
    try std.testing.expect(ospi_total < @as(u32, 0x08000000)); // < 128 MiB
    try std.testing.expectEqual(
        @as(u32, 0x08000000),
        ospi_total + @as(u32, c.k_ra8p1_ospi_cs0_128m_headroom_b),
    );

    // Proves fits inside hardware controller 256 MiB window
    try std.testing.expect(ospi_total <= @as(u32, c.k_ra8p1_mem_ospi_cs_max_bytes));
}

test "Concurrent peak workload maintains >= 25% memory bandwidth headroom" {
    // Check full budget validation function
    const err = c.ra8p1_workload_validate_budget();
    try std.testing.expectEqual(c.k_ra8_ok, err);

    // Bandwidth headroom: 180 MB/s peak on 532 MB/s raw bus -> 66.1% headroom (well above 25%)
    const raw_bw: u32 = @as(u32, c.k_ra8p1_sdram_raw_bw_mbps);
    const peak_bw: u32 = @as(u32, c.k_ra8p1_bw_concurrent_peak_mbps);
    const bus_utilization_pct: u32 = (peak_bw * 100) / raw_bw;
    try std.testing.expect(bus_utilization_pct <= 75); // Headroom >= 25%
    try std.testing.expect(bus_utilization_pct >= 30); // Realistic load
}
