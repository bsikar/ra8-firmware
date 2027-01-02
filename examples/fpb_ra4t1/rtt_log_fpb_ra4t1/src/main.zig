//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 SEGGER RTT SRAM logging with CPUID and Factory Flash part verification.

const board = @import("ra8_board");
const hal = @import("ra8_hal");

const rtt_up_buf_bytes: usize = 256;
const rtt_down_buf_bytes: usize = 32;

const RttBuf = extern struct {
    name: ?[*:0]const u8 = null,
    buf: ?[*]u8 = null,
    size: u32 = 0,
    wr_off: u32 = 0,
    rd_off: u32 = 0,
    flags: u32 = 0,
};

const RttCb = extern struct {
    id: [16]u8 = @splat(0),
    max_up: u32 = 0,
    max_down: u32 = 0,
    up: [1]RttBuf = @splat(.{}),
    down: [1]RttBuf = @splat(.{}),
};

const factory_pnr_mmio = hal.mmio.FixedMmio(0x0100_80F0){};

export var s_rtt_up_buf: [rtt_up_buf_bytes]u8 = @splat(0);
var rtt_down_buf: [rtt_down_buf_bytes]u8 = @splat(0);
export var s_rtt_cb: RttCb = .{};

fn rttInit() void {
    const magic = "SEGGER RTT";
    for (magic, 0..) |b, i| s_rtt_cb.id[i] = b;
    s_rtt_cb.id[magic.len] = 0;
    s_rtt_cb.max_up = 1;
    s_rtt_cb.max_down = 1;
    s_rtt_cb.up[0] = .{
        .name = "Terminal",
        .buf = &s_rtt_up_buf,
        .size = rtt_up_buf_bytes,
        .wr_off = 0,
        .rd_off = 0,
        .flags = 0,
    };
    s_rtt_cb.down[0] = .{
        .name = "Terminal",
        .buf = &rtt_down_buf,
        .size = rtt_down_buf_bytes,
        .wr_off = 0,
        .rd_off = 0,
        .flags = 0,
    };
}

fn rttWrite(data: []const u8) void {
    const up = &s_rtt_cb.up[0];
    const wr_ptr: *volatile u32 = &up.wr_off;
    const rd_ptr: *const volatile u32 = &up.rd_off;
    for (data) |b| {
        const cur = wr_ptr.*;
        var next = cur + 1;
        if (next == up.size) next = 0;
        if (next == rd_ptr.*) break;
        const slot: *volatile u8 = &s_rtt_up_buf[cur];
        slot.* = b;
        wr_ptr.* = next;
    }
}

fn verifyPartPrefix() bool {
    const expected = "R7FA4T1";
    for (expected, 0..) |exp_b, i| {
        if (factory_pnr_mmio.read8(i) != exp_b) return false;
    }
    return true;
}

pub fn main() void {
    const cfg = board.bringup.Cfg{
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates = board.bringup.Rates{};
    rttInit();

    if (board.bringup.run(&cfg, &rates) != board.Err.ok) {
        rttWrite("rtt_log_fpb_ra4t1: FAIL bringup\r\n");
        while (true) asm volatile ("wfi");
    }

    const cpuid = board.ra8_board_fpb_ra4t1_cpuid();
    const partno = (cpuid >> 4) & 0x0FFF;
    const part_ok = verifyPartPrefix();

    rttWrite("rtt_log_fpb_ra4t1: boot\r\n");
    if (partno == 0xD21 and part_ok) {
        rttWrite("rtt_log_fpb_ra4t1: cm33 part=R7FA4T1\r\n");
        rttWrite("rtt_log_fpb_ra4t1: PASS\r\n");
    } else {
        rttWrite("rtt_log_fpb_ra4t1: FAIL identity\r\n");
    }

    _ = board.leds.toggle(board.leds.led1);
    while (true) {
        asm volatile ("wfi");
    }
}
