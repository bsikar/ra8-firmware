//! Secondary Cortex-M33 hold-page supervisor for `ra8d2-ereader`.
//!
//! Copyright (c) 2026 Brighton Sikarskie
//! SPDX-License-Identifier: MIT

const t = @import("er_types");

extern const g_ra8_ls_cpu1_stack_top: u8;
extern var g_ra8_ls_cpu1_data_start: u32;
extern const g_ra8_ls_cpu1_data_end: u32;
extern const g_ra8_ls_cpu1_data_load: u32;
extern var g_ra8_ls_cpu1_bss_start: u32;
extern const g_ra8_ls_cpu1_bss_end: u32;

const k_c1_sau_mram_base: usize = 0x020C_0000;
const k_c1_sau_sram3_base: usize = 0x2218_0000;
const k_c1_sau_periph_base: usize = 0x4000_0000;
const k_c1_sau_sdram_base: usize = 0x6800_0000;
const k_c1_port0_pcntr2_ns: usize = 0x5040_0004;
const k_c1_port6_pcntr1_ns: usize = 0x5040_00C0;

const k_c1_sau_mram_size: u32 = 0x0004_0000;
const k_c1_sau_sram3_size: u32 = 0x0002_0000;
const k_c1_sau_periph_size: u32 = 0x2000_0000;
const k_c1_sau_sdram_size: u32 = 0x0400_0000;
const k_c1_led1_pdr_out: u32 = 0x0000_0001;
const k_c1_led1_podr_hi: u32 = 0x0001_0000;
const k_c1_sw1_bit_shift: u5 = 9;
const k_c1_sw2_bit_shift: u5 = 8;
const k_c1_poll_dwell_nops: u32 = 4096;
const k_c1_magic_wait_cap: u32 = 100000;
const k_c1_ipc_ch_tx: u8 = 0;
const k_c1_ipc_ch_rx: u8 = 2;

const k_ra8_sau_attr_ns: u8 = 0;
const k_ra8_ipc_event_none: u32 = 0;
const k_ra8_ipc_event_irq0: u32 = 1;
const k_ra8_ipc_irq_event_0: u8 = 0;

const ra8_sau_region_t = extern struct {
    base: usize,
    size: u32,
    attr: u8,
};

const ra8_sau_cfg_t = extern struct {
    regions: [*]const ra8_sau_region_t,
    region_count: u8,
    all_ns: bool,
};

const ra8_ipc_config_t = extern struct {
    channel: u8,
    reset_fifo: bool,
    clear_status: bool,
    event_mask: u32,
};

extern fn ra8_sau_configure(cfg: *const ra8_sau_cfg_t) callconv(.c) t.ra8_err_t;
extern fn ra8_ipc_init(cfg: *const ra8_ipc_config_t) callconv(.c) t.ra8_err_t;
extern fn ra8_ipc_send_event(channel: u8, event_id: u8) callconv(.c) t.ra8_err_t;
extern fn ra8_ipc_clear_event(channel: u8, event_id: u8) callconv(.c) t.ra8_err_t;

fn c1InitSau() void {
    const regions = [_]ra8_sau_region_t{
        .{ .base = k_c1_sau_mram_base, .size = k_c1_sau_mram_size, .attr = k_ra8_sau_attr_ns },
        .{ .base = k_c1_sau_sram3_base, .size = k_c1_sau_sram3_size, .attr = k_ra8_sau_attr_ns },
        .{ .base = k_c1_sau_periph_base, .size = k_c1_sau_periph_size, .attr = k_ra8_sau_attr_ns },
        .{ .base = k_c1_sau_sdram_base, .size = k_c1_sau_sdram_size, .attr = k_ra8_sau_attr_ns },
    };
    const cfg = ra8_sau_cfg_t{
        .regions = &regions,
        .region_count = @intCast(regions.len),
        .all_ns = false,
    };
    _ = ra8_sau_configure(&cfg);
}

fn c1InitRam() void {
    var dst_addr = @intFromPtr(&g_ra8_ls_cpu1_data_start);
    const dst_end = @intFromPtr(&g_ra8_ls_cpu1_data_end);
    var src_addr = @intFromPtr(&g_ra8_ls_cpu1_data_load);
    while (dst_addr < dst_end) {
        const dst_ptr: *volatile u32 = @ptrFromInt(dst_addr);
        const src_ptr: *const volatile u32 = @ptrFromInt(src_addr);
        dst_ptr.* = src_ptr.*;
        dst_addr += 4;
        src_addr += 4;
    }

    var bss_addr = @intFromPtr(&g_ra8_ls_cpu1_bss_start);
    const bss_end = @intFromPtr(&g_ra8_ls_cpu1_bss_end);
    while (bss_addr < bss_end) {
        const bss_ptr: *volatile u32 = @ptrFromInt(bss_addr);
        bss_ptr.* = 0;
        bss_addr += 4;
    }
}

fn c1InitIpc() void {
    const tx_cfg = ra8_ipc_config_t{
        .channel = k_c1_ipc_ch_tx,
        .reset_fifo = false,
        .clear_status = true,
        .event_mask = k_ra8_ipc_event_none,
    };
    const rx_cfg = ra8_ipc_config_t{
        .channel = k_c1_ipc_ch_rx,
        .reset_fifo = true,
        .clear_status = true,
        .event_mask = k_ra8_ipc_event_irq0,
    };
    _ = ra8_ipc_init(&tx_cfg);
    _ = ra8_ipc_init(&rx_cfg);
}

fn c1DriveLed1(on: bool) void {
    var val = k_c1_led1_pdr_out;
    if (on) val |= k_c1_led1_podr_hi;
    const reg: *volatile u32 = @ptrFromInt(k_c1_port6_pcntr1_ns);
    reg.* = val;
}

fn c1Dwell() void {
    var i: u32 = 0;
    while (i < k_c1_poll_dwell_nops) : (i += 1) {
        asm volatile ("nop");
    }
}

fn c1WakeM85(mbox: *volatile t.er_lp_mailbox_t, reason: t.er_lp_wake_reason_t) void {
    mbox.wake_reason = @backingInt(reason);
    mbox.turn_req = mbox.turn_req +% 1;
    asm volatile ("dsb" ::: .{ .memory = true });
    _ = ra8_ipc_send_event(k_c1_ipc_ch_tx, k_ra8_ipc_irq_event_0);
}

fn c1PollHolding(
    mbox: *volatile t.er_lp_mailbox_t,
    sw1_prev: *u32,
    sw2_prev: *u32,
    hold_polls: *u32,
    led_on: *bool,
) void {
    led_on.* = !led_on.*;
    c1DriveLed1(led_on.*);
    mbox.m33_heartbeat = mbox.m33_heartbeat +% 1;
    hold_polls.* +%= 1;

    if (mbox.turn_req != mbox.turn_ack) return;

    const pidr_ptr: *const volatile u32 = @ptrFromInt(k_c1_port0_pcntr2_ns);
    const pidr = pidr_ptr.*;
    const sw1_now = (pidr >> k_c1_sw1_bit_shift) & 1;
    const sw2_now = (pidr >> k_c1_sw2_bit_shift) & 1;

    var reason: t.er_lp_wake_reason_t = .none;
    if (sw1_prev.* != 0 and sw1_now == 0) {
        reason = .next_page;
    } else if (sw2_prev.* != 0 and sw2_now == 0) {
        reason = .toggle;
    } else if (mbox.auto_turn_polls != 0 and hold_polls.* >= mbox.auto_turn_polls) {
        reason = .auto_test;
    }

    sw1_prev.* = sw1_now;
    sw2_prev.* = sw2_now;

    if (reason != .none) {
        hold_polls.* = 0;
        c1WakeM85(mbox, reason);
    }
}

fn c1Run() noreturn {
    const mbox: *volatile t.er_lp_mailbox_t = @ptrFromInt(t.k_er_lp_mailbox_paddr);
    var w: u32 = 0;
    while (w < k_c1_magic_wait_cap) : (w += 1) {
        if (mbox.magic == t.k_er_lp_mailbox_magic) break;
        c1Dwell();
    }

    mbox.m33_sig = t.k_er_lp_m33_ready_sig;
    asm volatile ("dsb" ::: .{ .memory = true });

    var sw1_prev: u32 = 1;
    var sw2_prev: u32 = 1;
    var hold_polls: u32 = 0;
    var led_on: bool = false;

    while (true) {
        mbox.m33_loops = mbox.m33_loops +% 1;
        if (mbox.status == @backingInt(t.er_lp_mbox_status_t.holding)) {
            c1PollHolding(mbox, &sw1_prev, &sw2_prev, &hold_polls, &led_on);
        } else {
            hold_polls = 0;
            sw1_prev = 1;
            sw2_prev = 1;
            led_on = false;
            c1DriveLed1(false);
        }
        _ = ra8_ipc_clear_event(k_c1_ipc_ch_rx, k_ra8_ipc_irq_event_0);
        c1Dwell();
    }
}

pub export fn cpu1_reset_handler() callconv(.c) noreturn {
    c1InitRam();
    c1InitSau();
    c1InitIpc();
    c1Run();
}

pub export const g_cpu1_vector_table: [2]*const anyopaque linksection(".cpu1_vectors") = .{
    &g_ra8_ls_cpu1_stack_top,
    &cpu1_reset_handler,
};
