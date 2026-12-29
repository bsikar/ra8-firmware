//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 concurrent workload memory and bus-bandwidth budget model.

pub const Err = @import("vocab.zig").Err;

pub const mem_m85_itcm_cap_bytes: u32 = 0x0002_0000;
pub const mem_m85_itcm_floor_bytes: u32 = 0x0001_0000;
pub const mem_m85_dtcm_cap_bytes: u32 = 0x0002_0000;
pub const mem_m85_dtcm_floor_bytes: u32 = 0x0001_0000;
pub const mem_m33_ctcm_cap_bytes: u32 = 0x0001_0000;
pub const mem_m33_stcm_cap_bytes: u32 = 0x0001_0000;

pub const mem_m85_icache_bytes: u32 = 0x0000_4000;
pub const mem_m85_dcache_bytes: u32 = 0x0000_4000;
pub const mem_m33_ccache_bytes: u32 = 0x0000_4000;
pub const mem_m33_scache_bytes: u32 = 0x0000_4000;

pub const mem_sram_island_bytes: u32 = 0x0020_0000;
pub const mem_user_sram_cap_bytes: u32 = 0x001A_0000;
pub const mem_sram0_limit_bytes: u32 = 0x000F_FF00;
pub const mem_noinit_bytes: u32 = 0x0000_0100;
pub const mem_sram1_limit_bytes: u32 = 0x000A_0000;

pub const mem_sdram_ek_base_bytes: u32 = 0x0400_0000;
pub const mem_sdram_max_cap_bytes: u32 = 0x0800_0000;
pub const mem_ospi_cs_max_bytes: u32 = 0x1000_0000;

pub const itcm_vector_table_bytes: u32 = 0x0000_0400;
pub const itcm_fast_raster_bytes: u32 = 0x0000_3C00;
pub const itcm_waveform_loop_bytes: u32 = 0x0000_2000;
pub const itcm_dsp_kernels_bytes: u32 = 0x0000_2000;
pub const itcm_allocated_bytes: u32 = 0x0000_8000;
pub const itcm_headroom_bytes: u32 = 0x0000_8000;

pub const dtcm_fast_stack_bytes: u32 = 0x0000_2000;
pub const dtcm_os_tick_state_bytes: u32 = 0x0000_1000;
pub const dtcm_touch_filter_bytes: u32 = 0x0000_1000;
pub const dtcm_ipc_ring_bytes: u32 = 0x0000_2000;
pub const dtcm_waveform_lut_bytes: u32 = 0x0000_2000;
pub const dtcm_allocated_bytes: u32 = 0x0000_8000;
pub const dtcm_headroom_bytes: u32 = 0x0000_8000;

pub const sram0_threadx_pools_bytes: u32 = 0x0001_0000;
pub const sram0_secure_data_bytes: u32 = 0x0000_C000;
pub const sram0_vfs_handles_bytes: u32 = 0x0000_8000;
pub const sram0_font_meta_bytes: u32 = 0x0000_8000;
pub const sram0_dynamic_heap_bytes: u32 = 0x0002_0000;
pub const sram0_allocated_bytes: u32 = 0x0004_C000;
pub const sram0_headroom_bytes: u32 = 0x000B_3F00;

pub const sram1_cpu1_m33_run_bytes: u32 = 0x0001_0000;
pub const sram1_ns_app_data_bytes: u32 = 0x0001_0000;
pub const sram1_ipc_mailbox_bytes: u32 = 0x0000_4000;
pub const sram1_npu_scratch_bytes: u32 = 0x0006_0000;
pub const sram1_dma_bounce_bytes: u32 = 0x0001_C000;
pub const sram1_allocated_bytes: u32 = 0x000A_0000;

pub const sdram_disp_front_bytes: u32 = 0x0021_0000;
pub const sdram_disp_back_bytes: u32 = 0x0021_0000;
pub const sdram_disp_overlay_bytes: u32 = 0x0021_0000;
pub const sdram_disp_staging_bytes: u32 = 0x001D_0000;
pub const sdram_display_total_bytes: u32 = 0x0080_0000;

pub const sdram_manga_page_cache_b: u32 = 0x0004_0000;
pub const sdram_manga_tile_cache_b: u32 = 0x0003_0000;
pub const sdram_img_strip_decomp_b: u32 = 0x0040_0000;
pub const sdram_canvas_double_buf_b: u32 = 0x0039_0000;
pub const sdram_image_total_bytes: u32 = 0x0080_0000;

pub const sdram_epub_zip_arena_b: u32 = 0x0040_0000;
pub const sdram_reflow_nodes_b: u32 = 0x0040_0000;
pub const sdram_glyph_cache_b: u32 = 0x0040_0000;
pub const sdram_vfs_cluster_buf_b: u32 = 0x0040_0000;
pub const sdram_book_total_bytes: u32 = 0x0100_0000;

pub const sdram_marian_act_arena_b: u32 = 0x0180_0000;
pub const sdram_npu_feature_maps_b: u32 = 0x0080_0000;
pub const sdram_ml_total_bytes: u32 = 0x0200_0000;

pub const sdram_allocated_bytes: u32 = 0x0400_0000;
pub const sdram_ceiling_expansion_b: u32 = 0x0400_0000;

pub const ospi_marian_weights_bytes: u32 = 0x0370_0000;
pub const ospi_npu_detect_blob_b: u32 = 0x0028_0000;
pub const ospi_npu_ocr_blob_bytes: u32 = 0x0048_0000;
pub const ospi_cjk_font_pack_bytes: u32 = 0x00C0_0000;
pub const ospi_latin_font_bytes: u32 = 0x0014_0000;
pub const ospi_ui_assets_bytes: u32 = 0x0020_0000;
pub const ospi_cs0_allocated_bytes: u32 = 0x04E5_0000;
pub const ospi_cs0_128m_headroom_b: u32 = 0x031B_0000;

pub const state_screen_off_hold: u8 = 0;
pub const state_reading_interactive: u8 = 1;
pub const state_manga_streaming: u8 = 2;
pub const state_background_translate: u8 = 3;
pub const state_concurrent_peak: u8 = 4;

pub const sdram_raw_bw_mbps: u32 = 532;
pub const ospi_raw_bw_mbps: u32 = 333;
pub const bw_disp_refresh_mbps: u32 = 45;
pub const bw_manga_pan_mbps: u32 = 110;
pub const bw_nmt_inference_mbps: u32 = 125;
pub const bw_concurrent_peak_mbps: u32 = 180;

pub fn getSram0Bytes() u32 {
    return sram0_allocated_bytes;
}

pub fn getSram1Bytes() u32 {
    return sram1_allocated_bytes;
}

pub fn getTotalUserSramBytes() u32 {
    return sram0_allocated_bytes + mem_noinit_bytes + sram1_allocated_bytes;
}

pub fn getSdramBytes() u32 {
    return sdram_display_total_bytes + sdram_image_total_bytes + sdram_book_total_bytes + sdram_ml_total_bytes;
}

pub fn getOspiCs0Bytes() u32 {
    return ospi_cs0_allocated_bytes;
}

pub fn validateBudget() u16 {
    if (itcm_allocated_bytes > mem_m85_itcm_floor_bytes) return Err.invalid_state;
    if (dtcm_allocated_bytes > mem_m85_dtcm_floor_bytes) return Err.invalid_state;
    if (getSram0Bytes() > mem_sram0_limit_bytes) return Err.invalid_state;
    if (getSram1Bytes() > mem_sram1_limit_bytes) return Err.invalid_state;
    if (getTotalUserSramBytes() > mem_user_sram_cap_bytes) return Err.invalid_state;
    if (getSdramBytes() > mem_sdram_ek_base_bytes) return Err.invalid_state;
    if (getOspiCs0Bytes() > mem_ospi_cs_max_bytes) return Err.invalid_state;
    if ((bw_concurrent_peak_mbps * 100) / sdram_raw_bw_mbps > 75) return Err.invalid_state;
    return Err.ok;
}

test "validateBudget returns ok" {
    try @import("std").testing.expectEqual(Err.ok, validateBudget());
}

const std = @import("std");

fn readLocal(path: []const u8) ![]u8 {
    return std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, std.testing.allocator, .limited(1 << 16));
}

fn expectAssigned(text: []const u8, sym: []const u8, val: []const u8) !void {
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, text, pos, sym)) |idx| {
        const after_sym = text[idx + sym.len ..];
        const trimmed = std.mem.trimStart(u8, after_sym, " \t");
        if (std.mem.startsWith(u8, trimmed, "=")) {
            const rhs = std.mem.trimStart(u8, trimmed[1..], " \t");
            try std.testing.expect(std.mem.startsWith(u8, rhs, val));
            return;
        }
        pos = idx + sym.len;
    }
    return error.MissingSymbol;
}

test "RA8P1 linker script keeps 64K TCM floor and single-precision FPU header" {
    const ld = try readLocal("ld/linker_script.ld");
    defer std.testing.allocator.free(ld);

    try std.testing.expect(std.mem.indexOf(u8, ld, "double-precision FPU") == null);
    try std.testing.expect(std.mem.indexOf(u8, ld, "single-precision FPU, fpv5-sp-d16") != null);
    try std.testing.expect(std.mem.indexOf(u8, ld, "ITCM (rwx) : ORIGIN = 0x00000000, LENGTH = 64K") != null);
    try std.testing.expect(std.mem.indexOf(u8, ld, "DTCM (rwx) : ORIGIN = 0x20000000, LENGTH = 64K") != null);
    try std.testing.expect(std.mem.indexOf(u8, ld, "128 KiB ECC capacity") != null);
    try std.testing.expect(std.mem.indexOf(u8, ld, "SRAM (rwx) : ORIGIN = 0x22000000, LENGTH = 1024K - 256") != null);
    try std.testing.expect(std.mem.indexOf(u8, ld, "NOINIT (rw) : ORIGIN = 0x220FFF00, LENGTH = 256") != null);
    try std.testing.expect(std.mem.indexOf(u8, ld, "NS_MRAM (rx) : ORIGIN = 0x12080000, LENGTH = 256K") != null);
    try std.testing.expect(std.mem.indexOf(u8, ld, "NS_SRAM (rwx) : ORIGIN = 0x32100000, LENGTH = 576K") != null);
    try std.testing.expect(std.mem.indexOf(u8, ld, "SDRAM (rwx) : ORIGIN = 0x68000000, LENGTH = 64M") != null);
    try std.testing.expect(std.mem.indexOf(u8, ld, "PROVIDE(g_ra8_ls_ssram_text = 0);") != null);
    try std.testing.expect(std.mem.indexOf(u8, ld, ".got : ALIGN(4)") != null);
    try std.testing.expect(std.mem.indexOf(u8, ld, "FATAL: .sram_text is not empty but its load address is 0") != null);
}

test "RA8P1 CPU1 linker script and memory map record M33 TCM and bus caches" {
    const cpu1_ld = try readLocal("ld/linker_script_cpu1.ld");
    defer std.testing.allocator.free(cpu1_ld);
    const cpu1_cmake = try readLocal("ld/cpu1_memory_map.zon");
    defer std.testing.allocator.free(cpu1_cmake);

    try std.testing.expect(std.mem.indexOf(u8, cpu1_ld, "MRAM_CPU1 (rx)  : ORIGIN = 0x020C0000, LENGTH = 256K") != null);
    try std.testing.expect(std.mem.indexOf(u8, cpu1_ld, "SRAM_CPU1 (rwx) : ORIGIN = 0x22190000, LENGTH = 64K") != null);
    try std.testing.expect(std.mem.indexOf(u8, cpu1_ld, "64 KiB CTCM + 64 KiB STCM") != null);
    try std.testing.expect(std.mem.indexOf(u8, cpu1_ld, "16 KiB C-Cache + 16 KiB S-Cache") != null);

    try std.testing.expect(std.mem.indexOf(u8, cpu1_cmake, ".RA8_CPU1_IMAGE_ORIGIN = \"0x020C0000\",") != null);
    try std.testing.expect(std.mem.indexOf(u8, cpu1_cmake, ".RA8_CPU1_IMAGE_LENGTH = \"256K\",") != null);
    try std.testing.expect(std.mem.indexOf(u8, cpu1_cmake, ".RA8_CPU1_SRAM_ORIGIN = \"0x22190000\",") != null);
    try std.testing.expect(std.mem.indexOf(u8, cpu1_cmake, ".RA8_CPU1_SRAM_LENGTH = \"64K\",") != null);
    try std.testing.expect(std.mem.indexOf(u8, cpu1_cmake, "64 KiB CTCM + 64 KiB STCM") != null);
}

test "RA8P1 board workloads module publishes reconciled geometry constants" {
    const workloads = try readLocal("src/internal/workloads.zig");
    defer std.testing.allocator.free(workloads);

    try expectAssigned(workloads, "mem_m85_itcm_floor_bytes: u32", "0x0001_0000");
    try expectAssigned(workloads, "mem_m85_dtcm_floor_bytes: u32", "0x0001_0000");
    try expectAssigned(workloads, "mem_sram0_limit_bytes: u32", "0x000F_FF00");
    try expectAssigned(workloads, "mem_noinit_bytes: u32", "0x0000_0100");
    try expectAssigned(workloads, "mem_sram1_limit_bytes: u32", "0x000A_0000");

    try expectAssigned(workloads, "mem_m85_itcm_cap_bytes: u32", "0x0002_0000");
    try expectAssigned(workloads, "mem_m85_dtcm_cap_bytes: u32", "0x0002_0000");
    try expectAssigned(workloads, "mem_m85_icache_bytes: u32", "0x0000_4000");
    try expectAssigned(workloads, "mem_m85_dcache_bytes: u32", "0x0000_4000");
    try expectAssigned(workloads, "mem_m33_ctcm_cap_bytes: u32", "0x0001_0000");
    try expectAssigned(workloads, "mem_m33_stcm_cap_bytes: u32", "0x0001_0000");
    try expectAssigned(workloads, "mem_m33_ccache_bytes: u32", "0x0000_4000");
    try expectAssigned(workloads, "mem_m33_scache_bytes: u32", "0x0000_4000");
}

test "Shared RA8 system_init removes stale cacheless M33 claim and cites HUM geometry" {
    const sys_init = try readLocal("../../../libs/hal/ra8_hal/src/boot/system_init.zig");
    defer std.testing.allocator.free(sys_init);

    try std.testing.expect(std.mem.indexOf(u8, sys_init, "M33 is cacheless") == null);
    try std.testing.expect(std.mem.indexOf(u8, sys_init, "16 KiB C-Cache + 16 KiB S-Cache") != null);
    try std.testing.expect(std.mem.indexOf(u8, sys_init, "16 KiB I-cache + 16 KiB D-cache") != null);
}

test "RA8P1 concurrent workload module pins memory tiers and headroom" {
    const workloads = try readLocal("src/internal/workloads.zig");
    defer std.testing.allocator.free(workloads);

    try expectAssigned(workloads, "mem_m85_itcm_floor_bytes: u32", "0x0001_0000");
    try expectAssigned(workloads, "mem_m85_dtcm_floor_bytes: u32", "0x0001_0000");
    try expectAssigned(workloads, "mem_sram0_limit_bytes: u32", "0x000F_FF00");
    try expectAssigned(workloads, "mem_noinit_bytes: u32", "0x0000_0100");
    try expectAssigned(workloads, "mem_sram1_limit_bytes: u32", "0x000A_0000");
    try expectAssigned(workloads, "mem_sdram_ek_base_bytes: u32", "0x0400_0000");
    try expectAssigned(workloads, "mem_sdram_max_cap_bytes: u32", "0x0800_0000");
    try expectAssigned(workloads, "itcm_allocated_bytes: u32", "0x0000_8000");
    try expectAssigned(workloads, "dtcm_allocated_bytes: u32", "0x0000_8000");
    try expectAssigned(workloads, "sram1_allocated_bytes: u32", "0x000A_0000");
    try expectAssigned(workloads, "sdram_allocated_bytes: u32", "0x0400_0000");
}
