//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU1 (Cortex-M33) ping-pong responder for cpu1_pingpong_ipc.
//! [Ring 1 / app] {World: NS}

const core = @import("fw_core");
const hal = @import("ra8_hal");

const magic_ping: u32 = 0x1234;
const magic_pong: u32 = 0x4321;

const ipc_ch_tx: u8 = 0;
const ipc_ch_rx: u8 = 2;
const ipc_sta_rdy: u32 = hal.regs.ipc.ra8_ipc_sta_mask_rdy;
const ipc_ns_mmio = hal.mmio.FixedMmio(hal.regs.ipc.ra8_ipc_base_addr + 0x1000_0000){};

const sau_periph_ns_base: usize = 0x50000000;
const sau_periph_ns_size: u32 = 0x10000000;
const sau_periph_s_base: usize = 0x40000000;
const sau_periph_s_size: u32 = 0x10000000;
const sau_ns_sram_base: usize = 0x22100000;
const sau_ns_sram_size: u32 = 0x00100000;
const sau_mram_base: usize = 0x020C0000;
const sau_mram_size: u32 = 0x00040000;

const probe_reset_addr: usize = 0x32100200;
const probe_data_addr: usize = 0x32100204;
const probe_bss_addr: usize = 0x32100208;
const probe_main_addr: usize = 0x3210020C;
const probe_sau_addr: usize = 0x32100214;
const probe_iter_addr: usize = 0x32100220;
const probe_rxd_addr: usize = 0x32100224;
const probe_pong_addr: usize = 0x32100228;
const probe_preread_addr: usize = 0x32100230;
const probe_sta_addr: usize = 0x32100234;
const probe_sem_addr: usize = 0x32100238;
const probe_reset_s_addr: usize = 0x22190200;

const probe_reset_val: u32 = 0xC0DEDEAD;
const probe_data_val: u32 = 0xB055A55A;
const probe_bss_val: u32 = 0xBEEFCAFE;
const probe_main_val: u32 = 0x11111111;
const probe_sau_val: u32 = 0x33333333;
const probe_pre_val: u32 = 0xAAAAAAAA;

const Ra8SauRegion = hal.sau.Region;
const Ra8SauCfg = hal.sau.Cfg;

extern var g_ra8_ls_cpu1_stack_top: u32;
extern var g_ra8_ls_cpu1_data_start: u32;
extern var g_ra8_ls_cpu1_data_end: u32;
extern var g_ra8_ls_cpu1_data_load: u32;
extern var g_ra8_ls_cpu1_bss_start: u32;
extern var g_ra8_ls_cpu1_bss_end: u32;

inline fn write32(addr: usize, val: u32) void {
    @as(*volatile u32, @ptrFromInt(addr)).* = val;
}

const sau_regions = [4]Ra8SauRegion{
    .{ .base = sau_periph_ns_base, .size = sau_periph_ns_size, .attr = 0 },
    .{ .base = sau_periph_s_base, .size = sau_periph_s_size, .attr = 0 },
    .{ .base = sau_ns_sram_base, .size = sau_ns_sram_size, .attr = 0 },
    .{ .base = sau_mram_base, .size = sau_mram_size, .attr = 0 },
};

const sau_cfg = Ra8SauCfg{
    .regions = &sau_regions,
    .region_count = sau_regions.len,
    .all_ns = false,
};

fn cpu1SauInit() void {
    if (hal.abi.ra8_sau_configure(&sau_cfg) != core.err.ok) {
        return;
    }
    write32(probe_sau_addr, probe_sau_val);
}

fn cpu1Main() noreturn {
    write32(probe_main_addr, probe_main_val);
    cpu1SauInit();

    while (true) {
        const iter_ptr: *volatile u32 = @ptrFromInt(probe_iter_addr);
        iter_ptr.* += 1;
        write32(probe_preread_addr, probe_pre_val);

        const sem = ipc_ns_mmio.read32(hal.regs.ipc.ra8_ipc_offset_ipcsem0);
        write32(probe_sem_addr, sem);

        var sta: u32 = 0;
        _ = hal.ipc.getStatus(ipc_ch_rx, &sta);
        write32(probe_sta_addr, sta);
        if ((sta & ipc_sta_rdy) == 0) {
            continue;
        }
        var got: u32 = 0;
        if (hal.ipc.recvMessage(ipc_ch_rx, &got) != core.err.ok) {
            continue;
        }
        write32(probe_rxd_addr, got);
        if (got != magic_ping) {
            continue;
        }
        _ = hal.ipc.sendMessage(ipc_ch_tx, magic_pong);
        const pong_ptr: *volatile u32 = @ptrFromInt(probe_pong_addr);
        pong_ptr.* += 1;
    }
}

pub export fn cpu1_reset_handler() callconv(.c) noreturn {
    write32(probe_reset_addr, probe_reset_val);
    write32(probe_reset_s_addr, probe_reset_val);

    const data: [*]volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_data_start));
    const load: [*]const volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_data_load));
    const data_words = (@intFromPtr(&g_ra8_ls_cpu1_data_end) - @intFromPtr(&g_ra8_ls_cpu1_data_start)) / 4;
    for (0..data_words) |i| {
        data[i] = load[i];
    }
    write32(probe_data_addr, probe_data_val);

    const bss: [*]volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_bss_start));
    const bss_words = (@intFromPtr(&g_ra8_ls_cpu1_bss_end) - @intFromPtr(&g_ra8_ls_cpu1_bss_start)) / 4;
    for (0..bss_words) |i| {
        bss[i] = 0;
    }
    write32(probe_bss_addr, probe_bss_val);

    cpu1Main();
}

fn cpu1FaultHandler() callconv(.c) noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

pub export const g_cpu1_vector_table: [8]?*const anyopaque linksection(".cpu1_vectors") = .{
    @ptrCast(&g_ra8_ls_cpu1_stack_top),
    @ptrCast(&cpu1_reset_handler),
    @ptrCast(&cpu1FaultHandler),
    @ptrCast(&cpu1FaultHandler),
    @ptrCast(&cpu1FaultHandler),
    @ptrCast(&cpu1FaultHandler),
    @ptrCast(&cpu1FaultHandler),
    @ptrCast(&cpu1FaultHandler),
};
