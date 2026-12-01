//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host parity tests pinning the pure-Zig `ra8_target_model` package to the
//! existing C headers (`ra8_board_memmap.h`, `ra8_device.h`,
//! `ra8_seam_symbols.h`, `ra8_target_model.h`, `ra8_system_regs.h`, and
//! `ra8_reset_regs.h`) so the two cannot drift while C consumers remain.

const std = @import("std");
const tm = @import("ra8_target_model");

const ek_ra8d2_memmap_h = @embedFile("ek_ra8d2_memmap_h");
const ra8p1_memmap_h = @embedFile("ra8p1_memmap_h");
const ra8_device_h = @embedFile("ra8_device_h");
const ra8_seam_symbols_h = @embedFile("ra8_seam_symbols_h");
const ra8_target_model_h = @embedFile("ra8_target_model_h");
const ra8_system_regs_h = @embedFile("ra8_system_regs_h");
const ra8_reset_regs_h = @embedFile("ra8_reset_regs_h");

/// Parse a C23 enum assignment `<ident> = 0x<hex>[U|UL]` from a header.
fn parseHexEnum(source: []const u8, ident: []const u8) !u32 {
    var lines = std.mem.splitScalar(u8, source, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r");
        if (!std.mem.startsWith(u8, line, ident)) continue;
        const after_ident = line[ident.len..];
        if (after_ident.len == 0 or (after_ident[0] != ' ' and after_ident[0] != '=')) continue;
        const eq_idx = std.mem.indexOfScalar(u8, after_ident, '=') orelse continue;
        const rhs = std.mem.trimStart(u8, after_ident[eq_idx + 1 ..], " \t");
        if (!std.mem.startsWith(u8, rhs, "0x") and !std.mem.startsWith(u8, rhs, "0X")) continue;
        const hex_start = rhs[2..];
        var len: usize = 0;
        while (len < hex_start.len and std.ascii.isHex(hex_start[len])) : (len += 1) {}
        if (len == 0) continue;
        return std.fmt.parseInt(u32, hex_start[0..len], 16);
    }
    return error.EnumConstantNotFound;
}

/// Parse a C `#define <macro> "<value>"` string literal from a header.
fn parseStringMacro(source: []const u8, macro: []const u8) ![]const u8 {
    var lines = std.mem.splitScalar(u8, source, '\n');
    while (lines.next()) |raw_line| {
        const line = std.mem.trim(u8, raw_line, " \t\r");
        if (!std.mem.startsWith(u8, line, "#define ")) continue;
        const rest = std.mem.trimStart(u8, line["#define ".len..], " \t");
        if (!std.mem.startsWith(u8, rest, macro)) continue;
        const after = rest[macro.len..];
        if (after.len == 0 or (after[0] != ' ' and after[0] != '\t')) continue;
        const first_q = std.mem.indexOfScalar(u8, after, '"') orelse continue;
        const tail = after[first_q + 1 ..];
        const second_q = std.mem.indexOfScalar(u8, tail, '"') orelse continue;
        return tail[0..second_q];
    }
    return error.MacroNotFound;
}

fn expectBoardMemmapMatches(header: []const u8, memmap: tm.board.BoardMemmap) !void {
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_mram_base"), memmap.mram.base);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_mram_size"), memmap.mram.size);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_ofs_cfg_base"), memmap.ofs_cfg.base);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_ofs_cfg_size"), memmap.ofs_cfg.size);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_ofs_otp_base"), memmap.ofs_otp.base);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_ofs_otp_size"), memmap.ofs_otp.size);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_itcm_base"), memmap.itcm.base);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_itcm_size"), memmap.itcm.size);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_dtcm_base"), memmap.dtcm.base);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_dtcm_size"), memmap.dtcm.size);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_sram_base"), memmap.sram.base);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_sram_size"), memmap.sram.size);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_noinit_base"), memmap.noinit.base);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_noinit_size"), memmap.noinit.size);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_sdram_base"), memmap.sdram.base);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_sdram_size"), memmap.sdram.size);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_ns_mram_base"), memmap.ns_mram.base);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_ns_mram_size"), memmap.ns_mram.size);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_ns_sram_base"), memmap.ns_sram.base);
    try std.testing.expectEqual(try parseHexEnum(header, "k_ra8_board_ns_sram_size"), memmap.ns_sram.size);
}

test "ra8_target_model board memory maps match C board headers" {
    try expectBoardMemmapMatches(ek_ra8d2_memmap_h, tm.board.ek_ra8d2);
    try expectBoardMemmapMatches(ra8p1_memmap_h, tm.board.ra8p1);
}

test "ra8_target_model device geometry matches ra8_device.h" {
    try std.testing.expectEqual(
        try parseHexEnum(ra8_device_h, "k_ra8_device_ra8d2"),
        @backingInt(tm.device.DeviceId.ra8d2),
    );
    try std.testing.expectEqual(
        try parseHexEnum(ra8_device_h, "k_ra8_device_ra8p1"),
        @backingInt(tm.device.DeviceId.ra8p1),
    );
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_mem_mram_base"), tm.device.mem.mram_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_mem_itcm_base"), tm.device.mem.itcm_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_mem_dtcm_base"), tm.device.mem.dtcm_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_mem_sram_base"), tm.device.mem.sram_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_mem_sdram_base"), tm.device.mem.sdram_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_mem_ospi_cs0_base"), tm.device.mem.ospi_cs0_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_mem_ospi_cs1_base"), tm.device.mem.ospi_cs1_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_mem_mram_size"), tm.device.mem.mram_size);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_mem_sram_size"), tm.device.mem.sram_size);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_mem_itcm_size"), tm.device.mem.itcm_size);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_mem_dtcm_size"), tm.device.mem.dtcm_size);

    const cap = tm.device.capacity;
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_cap_mram_bytes"), cap.mram_bytes);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_cap_user_sram_bytes"), cap.user_sram_bytes);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_cap_m85_itcm_bytes"), cap.m85_itcm_bytes);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_cap_m85_dtcm_bytes"), cap.m85_dtcm_bytes);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_cap_m85_icache_bytes"), cap.m85_icache_bytes);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_cap_m85_dcache_bytes"), cap.m85_dcache_bytes);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_cap_m33_ctcm_bytes"), cap.m33_ctcm_bytes);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_cap_m33_stcm_bytes"), cap.m33_stcm_bytes);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_cap_m33_ccache_bytes"), cap.m33_ccache_bytes);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_cap_m33_scache_bytes"), cap.m33_scache_bytes);
    try std.testing.expectEqual(try parseHexEnum(ra8_device_h, "k_ra8_cap_sram_island_bytes"), cap.sram_island_bytes);
}

test "ra8_target_model bus and PPB bases match ra8_target_model.h" {
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_periph_bus_base_addr"), tm.bus.periph_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_idau_ns_alias_offset"), tm.bus.idau_ns_alias_offset);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_periph_bus_ns_base_addr"), tm.bus.periph_ns_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_cpscu_base_addr"), tm.bus.cpscu_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_pscu_base_addr"), tm.bus.pscu_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_pscu_psarb_addr"), tm.bus.pscu_psarb);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_pscu_psarc_addr"), tm.bus.pscu_psarc);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_pscu_psard_addr"), tm.bus.pscu_psard);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_pscu_psare_addr"), tm.bus.pscu_psare);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_samon_cms_addr"), tm.bus.samon_cms);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_samon_sfs_addr"), tm.bus.samon_sfs);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_core_ppb_base_addr"), tm.bus.core_ppb_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_core_itm_base_addr"), tm.bus.core_itm_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_core_dwt_base_addr"), tm.bus.core_dwt_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_core_fpb_base_addr"), tm.bus.core_fpb_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_core_scs_base_addr"), tm.bus.core_scs_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_core_itns_base_addr"), tm.bus.core_itns_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_core_scb_base_addr"), tm.bus.core_scb_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_core_dcb_base_addr"), tm.bus.core_dcb_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_core_scs_ns_base_addr"), tm.bus.core_scs_ns_base);
    try std.testing.expectEqual(try parseHexEnum(ra8_target_model_h, "k_ra8_core_scb_ns_base_addr"), tm.bus.core_scb_ns_base);
}

test "ra8_target_model SYSC base and offsets match C register headers" {
    const sys_base = try parseHexEnum(ra8_system_regs_h, "k_ra8_system_base_addr");
    try std.testing.expectEqual(sys_base, tm.sysc.base);
    try std.testing.expectEqual(try parseHexEnum(ra8_system_regs_h, "k_ra8_sys_off_vscr"), tm.sysc.offset.vscr);
    try std.testing.expectEqual(try parseHexEnum(ra8_system_regs_h, "k_ra8_sys_off_sckdivcr"), tm.sysc.offset.sckdivcr);
    try std.testing.expectEqual(try parseHexEnum(ra8_system_regs_h, "k_ra8_sys_off_pllcr"), tm.sysc.offset.pllcr);
    try std.testing.expectEqual(try parseHexEnum(ra8_system_regs_h, "k_ra8_sys_off_oscsf"), tm.sysc.offset.oscsf);
    try std.testing.expectEqual(try parseHexEnum(ra8_system_regs_h, "k_ra8_sys_off_pllccr2"), tm.sysc.offset.pllccr2);
    try std.testing.expectEqual(try parseHexEnum(ra8_system_regs_h, "k_ra8_sys_off_scickdivcr"), tm.sysc.offset.scickdivcr);
    try std.testing.expectEqual(try parseHexEnum(ra8_system_regs_h, "k_ra8_sys_off_octackcr"), tm.sysc.offset.octackcr);
    try std.testing.expectEqual(try parseHexEnum(ra8_system_regs_h, "k_ra8_sys_off_moscwtcr"), tm.sysc.offset.moscwtcr);
    try std.testing.expectEqual(try parseHexEnum(ra8_system_regs_h, "k_ra8_sys_off_pllccr"), tm.sysc.offset.pllccr);
    try std.testing.expectEqual(try parseHexEnum(ra8_system_regs_h, "k_ra8_sys_off_rstsr1"), tm.sysc.offset.rstsr1);
    try std.testing.expectEqual(try parseHexEnum(ra8_system_regs_h, "k_ra8_sys_off_prcr"), tm.sysc.offset.prcr);
    try std.testing.expectEqual(try parseHexEnum(ra8_system_regs_h, "k_ra8_sys_off_lococr"), tm.sysc.offset.lococr);
    try std.testing.expectEqual(try parseHexEnum(ra8_system_regs_h, "k_ra8_sys_off_rstsr0"), tm.sysc.offset.rstsr0);
    try std.testing.expectEqual(try parseHexEnum(ra8_reset_regs_h, "k_ra8_reset_off_syrstmsk0"), tm.sysc.offset.syrstmsk0);
    try std.testing.expectEqual(try parseHexEnum(ra8_system_regs_h, "k_ra8_sys_off_sosccr"), tm.sysc.offset.sosccr);
}

test "ra8_target_model seam symbols match ra8_seam_symbols.h" {
    const s = tm.seam_symbols;
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_RESET_HANDLER"), s.reset_handler);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_STACK_TOP"), s.stack_top);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_STACK_SIZE"), s.stack_size);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_NS_BSS_START"), s.ns_bss_start);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_NS_BSS_END"), s.ns_bss_end);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_NS_STACK_TOP"), s.ns_stack_top);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_NS_RUN_START"), s.ns_run_start);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_SGSTUBS_START"), s.sgstubs_start);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_SGSTUBS_END"), s.sgstubs_end);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_DFU_TRIGGER"), s.dfu_trigger);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_WIDGET_DEBUG_TREE"), s.widget_debug_tree);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_TX_THREAD_CURRENT_PTR"), s.tx_thread_current_ptr);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_TX_THREAD_CREATED_PTR"), s.tx_thread_created_ptr);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_TX_THREAD_CREATED_COUNT"), s.tx_thread_created_count);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_TXM_LOADED_LIST_PTR"), s.txm_loaded_list_ptr);
    try std.testing.expectEqualStrings(try parseStringMacro(ra8_seam_symbols_h, "K_RA8_SEAM_SYM_TXM_MEMORY_FAULT_INFO"), s.txm_memory_fault_info);
}
