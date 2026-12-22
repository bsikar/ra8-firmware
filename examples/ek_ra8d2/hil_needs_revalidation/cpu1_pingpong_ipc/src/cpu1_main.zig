//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU1 (Cortex-M33) ping-pong responder for cpu1_pingpong_ipc.
//! [Ring 1 / app] {World: NS}

const k_ra8_ok: u32 = 0;

const k_magic_ping: u32 = 0x1234;
const k_magic_pong: u32 = 0x4321;

const k_ipc_ch0_addr: usize = 0x500200C0;
const k_ipc_ch2_addr: usize = 0x50020100;
const k_ipc_off_sta: usize = 0x00;
const k_ipc_off_txd: usize = 0x08;
const k_ipc_off_rxd: usize = 0x0C;
const k_ipc_sta_rdy: u32 = 0x00010000;

const k_sau_periph_ns_base: usize = 0x50000000;
const k_sau_periph_ns_size: u32 = 0x10000000;
const k_sau_periph_s_base: usize = 0x40000000;
const k_sau_periph_s_size: u32 = 0x10000000;
const k_sau_ns_sram_base: usize = 0x22100000;
const k_sau_ns_sram_size: u32 = 0x00100000;
const k_sau_mram_base: usize = 0x020C0000;
const k_sau_mram_size: u32 = 0x00040000;

const k_probe_reset_addr: usize = 0x32100200;
const k_probe_data_addr: usize = 0x32100204;
const k_probe_bss_addr: usize = 0x32100208;
const k_probe_main_addr: usize = 0x3210020C;
const k_probe_sau_addr: usize = 0x32100214;
const k_probe_iter_addr: usize = 0x32100220;
const k_probe_rxd_addr: usize = 0x32100224;
const k_probe_pong_addr: usize = 0x32100228;
const k_probe_preread_addr: usize = 0x32100230;
const k_probe_sta_addr: usize = 0x32100234;
const k_probe_sem_addr: usize = 0x32100238;
const k_probe_reset_s_addr: usize = 0x22190200;
const k_ipcsem0_ns_addr: usize = 0x50020000;

const k_probe_reset_val: u32 = 0xC0DEDEAD;
const k_probe_data_val: u32 = 0xB055A55A;
const k_probe_bss_val: u32 = 0xBEEFCAFE;
const k_probe_main_val: u32 = 0x11111111;
const k_probe_sau_val: u32 = 0x33333333;
const k_probe_pre_val: u32 = 0xAAAAAAAA;

const Ra8SauRegion = extern struct {
    base: usize,
    size: u32,
    attr: u8,
};

const Ra8SauCfg = extern struct {
    regions: [*]const Ra8SauRegion,
    region_count: u8,
    all_ns: bool,
};

extern var g_ra8_ls_cpu1_stack_top: u32;
extern var g_ra8_ls_cpu1_data_start: u32;
extern var g_ra8_ls_cpu1_data_end: u32;
extern var g_ra8_ls_cpu1_data_load: u32;
extern var g_ra8_ls_cpu1_bss_start: u32;
extern var g_ra8_ls_cpu1_bss_end: u32;

inline fn ra8_sau_configure(cfg: *const Ra8SauCfg) u32 {
    const Abi = struct {
        extern fn ra8_sau_configure(cfg: *const Ra8SauCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sau_configure(cfg));
}

inline fn write32(addr: usize, val: u32) void {
    @as(*volatile u32, @ptrFromInt(addr)).* = val;
}

inline fn read32(addr: usize) u32 {
    return @as(*volatile u32, @ptrFromInt(addr)).*;
}

inline fn ipcReg(ch: usize, off: usize) *volatile u32 {
    return @ptrFromInt(ch + off);
}

const sau_regions = [4]Ra8SauRegion{
    .{ .base = k_sau_periph_ns_base, .size = k_sau_periph_ns_size, .attr = 0 },
    .{ .base = k_sau_periph_s_base, .size = k_sau_periph_s_size, .attr = 0 },
    .{ .base = k_sau_ns_sram_base, .size = k_sau_ns_sram_size, .attr = 0 },
    .{ .base = k_sau_mram_base, .size = k_sau_mram_size, .attr = 0 },
};

const sau_cfg = Ra8SauCfg{
    .regions = &sau_regions,
    .region_count = sau_regions.len,
    .all_ns = false,
};

fn cpu1SauInit() void {
    if (ra8_sau_configure(&sau_cfg) != k_ra8_ok) {
        return;
    }
    write32(k_probe_sau_addr, k_probe_sau_val);
}

fn cpu1Main() noreturn {
    write32(k_probe_main_addr, k_probe_main_val);
    cpu1SauInit();

    while (true) {
        const iter_ptr: *volatile u32 = @ptrFromInt(k_probe_iter_addr);
        iter_ptr.* += 1;
        write32(k_probe_preread_addr, k_probe_pre_val);

        const sem = read32(k_ipcsem0_ns_addr);
        write32(k_probe_sem_addr, sem);

        const sta = ipcReg(k_ipc_ch2_addr, k_ipc_off_sta).*;
        write32(k_probe_sta_addr, sta);
        if ((sta & k_ipc_sta_rdy) == 0) {
            continue;
        }
        const got = ipcReg(k_ipc_ch2_addr, k_ipc_off_rxd).*;
        write32(k_probe_rxd_addr, got);
        if (got != k_magic_ping) {
            continue;
        }
        ipcReg(k_ipc_ch0_addr, k_ipc_off_txd).* = k_magic_pong;
        const pong_ptr: *volatile u32 = @ptrFromInt(k_probe_pong_addr);
        pong_ptr.* += 1;
    }
}

pub export fn cpu1_reset_handler() callconv(.c) noreturn {
    write32(k_probe_reset_addr, k_probe_reset_val);
    write32(k_probe_reset_s_addr, k_probe_reset_val);

    const data: [*]volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_data_start));
    const load: [*]const volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_data_load));
    const data_words = (@intFromPtr(&g_ra8_ls_cpu1_data_end) - @intFromPtr(&g_ra8_ls_cpu1_data_start)) / 4;
    for (0..data_words) |i| {
        data[i] = load[i];
    }
    write32(k_probe_data_addr, k_probe_data_val);

    const bss: [*]volatile u32 = @ptrCast(@alignCast(&g_ra8_ls_cpu1_bss_start));
    const bss_words = (@intFromPtr(&g_ra8_ls_cpu1_bss_end) - @intFromPtr(&g_ra8_ls_cpu1_bss_start)) / 4;
    for (0..bss_words) |i| {
        bss[i] = 0;
    }
    write32(k_probe_bss_addr, k_probe_bss_val);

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
