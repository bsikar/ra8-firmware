//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host parity tests pinning the Zig `ra8_target_model` package to `ra8_regs`
//! and board linker-script memory geometry (`ek_ra8d2`, `ra8p1`, `fpb_ra8e1`, `fpb_ra4t1`).

const std = @import("std");
const tm = @import("ra8_target_model");
const soc = @import("ra8_regs");
const build_graph = @import("build_graph");

test "ra8_target_model SYSC base and offsets match ra8_regs" {
    try std.testing.expectEqual(soc.system.ra8_system_base_addr, tm.sysc.base);
    try std.testing.expectEqual(soc.system.ra8_sys_off_vscr, tm.sysc.offset.vscr);
    try std.testing.expectEqual(soc.system.ra8_sys_off_sckdivcr, tm.sysc.offset.sckdivcr);
    try std.testing.expectEqual(soc.system.ra8_sys_off_pllcr, tm.sysc.offset.pllcr);
    try std.testing.expectEqual(soc.system.ra8_sys_off_oscsf, tm.sysc.offset.oscsf);
    try std.testing.expectEqual(soc.system.ra8_sys_off_pllccr2, tm.sysc.offset.pllccr2);
    try std.testing.expectEqual(soc.system.ra8_sys_off_scickdivcr, tm.sysc.offset.scickdivcr);
    try std.testing.expectEqual(soc.system.ra8_sys_off_octackcr, tm.sysc.offset.octackcr);
    try std.testing.expectEqual(soc.system.ra8_sys_off_moscwtcr, tm.sysc.offset.moscwtcr);
    try std.testing.expectEqual(soc.system.ra8_sys_off_pllccr, tm.sysc.offset.pllccr);
    try std.testing.expectEqual(soc.system.ra8_sys_off_rstsr1, tm.sysc.offset.rstsr1);
    try std.testing.expectEqual(soc.system.ra8_sys_off_prcr, tm.sysc.offset.prcr);
    try std.testing.expectEqual(soc.system.ra8_sys_off_lococr, tm.sysc.offset.lococr);
    try std.testing.expectEqual(soc.system.ra8_sys_off_rstsr0, tm.sysc.offset.rstsr0);
    try std.testing.expectEqual(soc.reset.ra8_reset_off_syrstmsk0, tm.sysc.offset.syrstmsk0);
    try std.testing.expectEqual(soc.system.ra8_sys_off_sosccr, tm.sysc.offset.sosccr);
}

test "ra8_target_model fpb_ra8e1 single-core geometry matches FPB-RA8E1 board contract" {
    const dev = tm.device.DeviceId.ra8e1;
    try std.testing.expectEqual(@as(u16, 0x8E1), dev.raw());
    try std.testing.expectEqual(@as(u8, 1), dev.coreCount());
    try std.testing.expect(dev.hasM85());
    try std.testing.expect(!dev.hasM33());
    try std.testing.expect(!dev.hasNpu());
    try std.testing.expectEqual(@as(?tm.board.BoardMemmap, null), tm.board.BoardMemmap.fromDeviceId(dev));

    const b = tm.board.SingleCoreBoardMemmap.fromDeviceId(dev) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(tm.board.fpb_ra8e1, b);
    try b.validate();

    // Code Flash: 0x0200_0000, 1024 KiB (matches libs/boards/ra8_board_fpb_ra8e1/ld/linker_script.ld)
    try std.testing.expectEqual(@as(u32, 0x0200_0000), b.code_flash.base);
    try std.testing.expectEqual(@as(u32, 1024 * 1024), b.code_flash.size);

    // SRAM: 0x2206_0000, 512 KiB (no SRAM0 at 0x2200_0000)
    try std.testing.expectEqual(@as(u32, 0x2206_0000), b.sram.base);
    try std.testing.expectEqual(@as(u32, 512 * 1024), b.sram.size);
    try std.testing.expect(!b.sram.contains(0x2200_0000));

    // ITCM / DTCM: 16 KiB each
    const itcm = b.itcm orelse return error.TestUnexpectedResult;
    const dtcm = b.dtcm orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(@as(u32, 0x0000_0000), itcm.base);
    try std.testing.expectEqual(@as(u32, 16 * 1024), itcm.size);
    try std.testing.expectEqual(@as(u32, 0x2000_0000), dtcm.base);
    try std.testing.expectEqual(@as(u32, 16 * 1024), dtcm.size);

    // Data Flash: 12 KiB
    try std.testing.expectEqual(@as(u32, 0x2700_0000), b.data_flash.base);
    try std.testing.expectEqual(@as(u32, 12 * 1024), b.data_flash.size);
}

test "ra8_target_model fpb_ra4t1 single-core geometry matches FPB-RA4T1 board contract" {
    const dev = tm.device.DeviceId.ra4t1;
    try std.testing.expectEqual(@as(u16, 0x471), dev.raw());
    try std.testing.expectEqual(@as(u8, 1), dev.coreCount());
    try std.testing.expect(!dev.hasM85());
    try std.testing.expect(dev.hasM33());
    try std.testing.expect(!dev.hasNpu());
    try std.testing.expectEqual(@as(?tm.board.BoardMemmap, null), tm.board.BoardMemmap.fromDeviceId(dev));

    const b = tm.board.SingleCoreBoardMemmap.fromDeviceId(dev) orelse return error.TestUnexpectedResult;
    try std.testing.expectEqual(tm.board.fpb_ra4t1, b);
    try b.validate();

    // Code Flash: 0x0000_0000, 256 KiB (matches libs/boards/ra8_board_fpb_ra4t1/ld/linker_script.ld)
    try std.testing.expectEqual(@as(u32, 0x0000_0000), b.code_flash.base);
    try std.testing.expectEqual(@as(u32, 256 * 1024), b.code_flash.size);

    // SRAM: 0x2000_0000, 40 KiB
    try std.testing.expectEqual(@as(u32, 0x2000_0000), b.sram.base);
    try std.testing.expectEqual(@as(u32, 40 * 1024), b.sram.size);

    // Data Flash: 4 KiB; no ITCM/DTCM
    try std.testing.expectEqual(@as(u32, 0x0800_0000), b.data_flash.base);
    try std.testing.expectEqual(@as(u32, 4 * 1024), b.data_flash.size);
    try std.testing.expectEqual(@as(?tm.board.Region, null), b.itcm);
    try std.testing.expectEqual(@as(?tm.board.Region, null), b.dtcm);
}

test "build/device.zig CPU derivation matches ra8_target_model" {
    const dev = build_graph.device;
    const Cpu = build_graph.cross_image.lld_toolchain.Cpu;

    const cases = [_]struct {
        board: []const u8,
        id: tm.device.DeviceId,
    }{
        .{ .board = "libs/boards/ra8_board_ek_ra8d2", .id = .ra8d2 },
        .{ .board = "libs/boards/ra8_board_ra8p1", .id = .ra8p1 },
        .{ .board = "libs/boards/ra8_board_fpb_ra8e1", .id = .ra8e1 },
        .{ .board = "libs/boards/ra8_board_fpb_ra4t1", .id = .ra4t1 },
    };

    for (cases) |c| {
        const entry = dev.forBoard(c.board);
        const expect_m33 = c.id.hasM33() and !c.id.hasM85();
        try std.testing.expectEqual(if (expect_m33) Cpu.cortex_m33 else Cpu.cortex_m85, entry.rt_cpu);
        const q = dev.zigTargetQuery(c.board);
        const expected_model = if (expect_m33) &std.Target.arm.cpu.cortex_m33 else &std.Target.arm.cpu.cortex_m85;
        try std.testing.expectEqual(expected_model, q.cpu_model.explicit);
    }
}

test "ra8_target_model v0.1.5 native fw_rtos and fw_mod seam symbols" {
    try std.testing.expectEqualStrings("g_ra8_ls_cpu1_mod_start", tm.seam_symbols.cpu1_mod_start);
    try std.testing.expectEqualStrings("g_fw_rtos_current_thread", tm.seam_symbols.fw_rtos_current_thread);
    try std.testing.expectEqualStrings("g_fw_rtos_created_threads", tm.seam_symbols.fw_rtos_created_threads);
    try std.testing.expectEqualStrings("g_fw_rtos_created_count", tm.seam_symbols.fw_rtos_created_count);
    try std.testing.expectEqualStrings("g_fw_mod_loaded_list", tm.seam_symbols.fw_mod_loaded_list);
    try std.testing.expectEqualStrings("g_fw_mod_memory_fault_info", tm.seam_symbols.fw_mod_memory_fault_info);
}
