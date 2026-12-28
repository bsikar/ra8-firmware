//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Self-contained Non-Secure image at 0x12080000 for the IPC ping-pong demo.
//! [Ring 1 / app] {World: NS}

const ns_ipc_ch0_addr: usize = 0x500200C0;
const ns_ipc_ch2_addr: usize = 0x50020100;

const ns_ipc_off_sta: usize = 0x00;
const ns_ipc_off_txd: usize = 0x08;
const ns_ipc_off_rxd: usize = 0x0C;
const ns_ipc_off_clr: usize = 0x10;

const ns_ipc_sta_rdy: u32 = 0x00010000;
const ns_ipc_clr_all: u32 = 0x030100FF;

const ns_magic_ping: u32 = 0x1234;
const ns_magic_pong: u32 = 0x4321;
const ns_recv_poll_max: u32 = 1000000;
const ns_entry_marker: u32 = 0xCAFEBABE;

const ns_step_bss_zeroed: u32 = 1;
const ns_step_channels_up: u32 = 2;
const ns_step_tx_start: u32 = 3;
const ns_step_round_trip: u32 = 4;
const ns_step_tx_done: u32 = 5;
const ns_step_rx_timeout: u32 = 6;
const ns_step_rx_word: u32 = 7;

export var g_ns_pingpong_match: u32 linksection(".ns_bss") = 0;
export var g_ns_pingpong_mismatch: u32 linksection(".ns_bss") = 0;
export var g_ns_pingpong_step: u32 linksection(".ns_bss") = 0;
export var g_ns_pingpong_last_rxd: u32 linksection(".ns_bss") = 0;
export var g_ns_pingpong_entry_marker: u32 linksection(".ns_bss") = 0;

extern var g_ra8_ls_ns_bss_start: u32;
extern var g_ra8_ls_ns_bss_end: u32;
extern var g_ra8_ls_ns_stack_top: u32;

inline fn nsWrite32(addr: usize, value: u32) void {
    @as(*volatile u32, @ptrFromInt(addr)).* = value;
}

inline fn nsRead32(addr: usize) u32 {
    return @as(*volatile u32, @ptrFromInt(addr)).*;
}

fn nsIpcChannelReset(ch_base: usize) linksection(".ns_text") void {
    nsWrite32(ch_base + ns_ipc_off_clr, ns_ipc_clr_all);
}

fn nsIpcSend(ch_base: usize, msg: u32) linksection(".ns_text") void {
    nsWrite32(ch_base + ns_ipc_off_txd, msg);
}

fn nsIpcRecv(ch_base: usize, out_word: *u32) linksection(".ns_text") bool {
    var i: u32 = 0;
    while (i < ns_recv_poll_max) : (i += 1) {
        const sta = nsRead32(ch_base + ns_ipc_off_sta);
        if ((sta & ns_ipc_sta_rdy) != 0) {
            out_word.* = nsRead32(ch_base + ns_ipc_off_rxd);
            return true;
        }
    }
    return false;
}

pub export fn ns_reset_handler() linksection(".ns_text") callconv(.c) noreturn {
    const bss_start = @intFromPtr(&g_ra8_ls_ns_bss_start);
    const bss_end = @intFromPtr(&g_ra8_ls_ns_bss_end);
    var a: usize = bss_start;
    while (a < bss_end) : (a += @sizeOf(u32)) {
        nsWrite32(a, 0);
    }

    const marker: *volatile u32 = &g_ns_pingpong_entry_marker;
    const step: *volatile u32 = &g_ns_pingpong_step;
    const match_cnt: *volatile u32 = &g_ns_pingpong_match;
    const mismatch_cnt: *volatile u32 = &g_ns_pingpong_mismatch;
    const last_rxd: *volatile u32 = &g_ns_pingpong_last_rxd;

    marker.* = ns_entry_marker;
    step.* = ns_step_bss_zeroed;

    nsIpcChannelReset(ns_ipc_ch0_addr);
    nsIpcChannelReset(ns_ipc_ch2_addr);
    step.* = ns_step_channels_up;

    while (true) {
        step.* = ns_step_tx_start;
        nsIpcSend(ns_ipc_ch2_addr, ns_magic_ping);
        step.* = ns_step_tx_done;

        var got: u32 = 0;
        if (!nsIpcRecv(ns_ipc_ch0_addr, &got)) {
            step.* = ns_step_rx_timeout;
            mismatch_cnt.* += 1;
            continue;
        }
        step.* = ns_step_rx_word;
        last_rxd.* = got;
        if (got != ns_magic_pong) {
            mismatch_cnt.* += 1;
            continue;
        }
        step.* = ns_step_round_trip;
        match_cnt.* += 1;
    }
}

pub export const g_ra8_ns_vector_table: [8]?*const anyopaque linksection(".ns_vectors") = .{
    @ptrCast(&g_ra8_ls_ns_stack_top),
    @ptrCast(&ns_reset_handler),
    null,
    null,
    null,
    null,
    null,
    null,
};
