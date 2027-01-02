//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 SEGGER RTT logging verification (`rtt_scrape` over `s_rtt_up_buf`).

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const rtt_up_buf_bytes: usize = 1024;
const rtt_down_buf_bytes: usize = 32;
const rtt_period_ms: u32 = 500;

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

export var s_rtt_up_buf: [rtt_up_buf_bytes]u8 = @splat(0);
var rtt_down_buf: [rtt_down_buf_bytes]u8 = @splat(0);
export var _SEGGER_RTT: RttCb = .{};

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn rttInit() void {
    const magic = "SEGGER RTT\x00";
    for (magic, 0..) |b, i| _SEGGER_RTT.id[i] = b;
    _SEGGER_RTT.max_up = 1;
    _SEGGER_RTT.max_down = 1;
    _SEGGER_RTT.up[0] = .{
        .name = "Terminal",
        .buf = &s_rtt_up_buf,
        .size = rtt_up_buf_bytes,
        .wr_off = 0,
        .rd_off = 0,
        .flags = 0,
    };
    _SEGGER_RTT.down[0] = .{
        .name = "Terminal",
        .buf = &rtt_down_buf,
        .size = rtt_down_buf_bytes,
        .wr_off = 0,
        .rd_off = 0,
        .flags = 0,
    };
}

fn rttWrite(data: []const u8) void {
    const up = &_SEGGER_RTT.up[0];
    const rd_ptr: *const volatile u32 = &up.rd_off;
    const wr_ptr: *volatile u32 = &up.wr_off;
    for (data) |b| {
        var next = wr_ptr.* + 1;
        if (next == up.size) next = 0;
        if (next == rd_ptr.*) break;
        s_rtt_up_buf[wr_ptr.*] = b;
        wr_ptr.* = next;
    }
}

fn formatLine(counter: u32, buf: []u8) usize {
    const prefix = "rtt_log_fpb_ra8e1: ";
    var n: usize = 0;
    for (prefix) |ch| {
        buf[n] = ch;
        n += 1;
    }
    var dig: [10]u8 = undefined;
    var d: usize = 0;
    var tmp = counter;
    while (true) {
        dig[d] = @as(u8, @intCast('0' + (tmp % 10)));
        d += 1;
        tmp /= 10;
        if (tmp == 0 or d >= dig.len) break;
    }
    while (d > 0) {
        d -= 1;
        buf[n] = dig[d];
        n += 1;
    }
    buf[n] = '\r';
    n += 1;
    buf[n] = '\n';
    n += 1;
    return n;
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .leds_mask = board.bringup.Leds.led1,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) panicHalt();
    rttInit();
    hal.isr.enableGlobals();

    var counter: u32 = 0;
    while (true) {
        var line: [40]u8 = undefined;
        const n = formatLine(counter, &line);
        rttWrite(line[0..n]);
        _ = board.leds.toggle(board.leds.led1);
        counter +%= 1;
        core.time.delayMs(rtt_period_ms);
    }
}
