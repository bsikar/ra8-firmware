//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware GPT0 -> ELC/DELSR -> DMAC0 event-link demo for EK-RA8D2.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const gpt0_channel: u8 = 0;
const dmac_channel: u8 = 0;
const elc_slot: u8 = 0;
const gpt0_ovf_elc_event: u16 = 0x0C1;

const elc_demo_baud: u32 = 115_200;
const elc_demo_period_ms: u32 = 1000;
const gpt_period_ticks: u32 = 0x03FF;
const xfer_words: usize = 16;
const dmac_wait_budget: u32 = 200_000;

var src_buf: [xfer_words]u32 align(32) = @splat(0);
var dst_buf: [xfer_words]u32 align(32) = @splat(0);

export var g_elc_hw_cycles: u32 = 0;
export var g_elc_hw_match: u32 = 0;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn writeStr(s: []const u8) void {
    _ = board.console.write(s);
}

fn writeDec(val_in: u32) void {
    var val = val_in;
    var buf: [10]u8 = undefined;
    var n: usize = 0;
    if (val == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (val > 0 and n < buf.len) : (n += 1) {
        buf[n] = @intCast('0' + (val % 10));
        val /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        writeStr(buf[n - 1 - i ..][0..1]);
    }
}

fn setupOrHalt() void {
    const cfg = board.bringup.Cfg{
        .console_baud = elc_demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var out = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &out) != ok) panicHalt();
    if (hal.sys.elc.ra8_elc_init() != ok) panicHalt();
    if (hal.sys.elc.ra8_elc_link(elc_slot, gpt0_ovf_elc_event) != ok) panicHalt();
    if (hal.abi.ra8_dma_init() != ok) panicHalt();

    const gpt_cfg = hal.gpt.Cfg{
        .mode = hal.gpt.Mode.saw_pwm,
        .prescaler = hal.gpt.Prescaler.div_1,
        .period = gpt_period_ticks,
        .duty_a = 0,
        .duty_b = 0,
        .auto_start = false,
    };
    if (hal.abi.ra8_gpt_init(gpt0_channel, &gpt_cfg) != ok) panicHalt();
}

fn runHardwareTriggeredCycle(cycle: u32) bool {
    for (0..xfer_words) |i| {
        src_buf[i] = 0xE1C0_0000 +% (cycle *% 0x101) +% @as(u32, @intCast(i));
        dst_buf[i] = 0;
    }
    _ = hal.abi.ra8_cache_dcache_clean_by_addr(&src_buf, @sizeOf(@TypeOf(src_buf)));
    _ = hal.abi.ra8_cache_dcache_clean_invalidate_by_addr(&dst_buf, @sizeOf(@TypeOf(dst_buf)));
    asm volatile ("dsb" ::: .{ .memory = true });

    const dmac_cfg = hal.dmac.Config{
        .src = @intFromPtr(&src_buf[0]),
        .dst = @intFromPtr(&dst_buf[0]),
        .count = xfer_words,
        .width = 2,
        .src_inc = true,
        .dst_inc = true,
        .mode = 2,
        .block_count = 1,
        .repeat_area = 0,
        .irq_each = false,
        .enable_dtie = false,
    };
    if (hal.direct.dmac.ra8_dmac_start_triggered(dmac_channel, &dmac_cfg, gpt0_ovf_elc_event) != ok) {
        return false;
    }

    if (hal.direct.ra8_gpt_start_free_run(gpt0_channel, gpt_period_ticks) != ok) {
        _ = hal.abi.ra8_dmac_stop(dmac_channel);
        return false;
    }

    const dst_tail: *const volatile u32 = &dst_buf[xfer_words - 1];
    const expected_tail = src_buf[xfer_words - 1];
    var spin: u32 = 0;
    while (spin < dmac_wait_budget) : (spin += 1) {
        _ = hal.abi.ra8_cache_dcache_invalidate_by_addr(&dst_buf, @sizeOf(@TypeOf(dst_buf)));
        if (dst_tail.* == expected_tail) break;
        asm volatile ("nop");
    }

    _ = hal.abi.ra8_gpt_stop(gpt0_channel);
    _ = hal.abi.ra8_dmac_wait_idle(dmac_channel, 10_000);
    _ = hal.abi.ra8_dmac_stop(dmac_channel);

    asm volatile ("dsb" ::: .{ .memory = true });
    return std.mem.eql(u32, &src_buf, &dst_buf);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    var trig_count: u32 = 0;
    while (true) {
        var enabled = false;
        const en_rc = hal.sys.elc.ra8_elc_is_enabled(&enabled);
        const hw_ok = (en_rc == ok) and enabled and runHardwareTriggeredCycle(trig_count + 1);
        if (hw_ok) {
            trig_count +%= 1;
            @as(*volatile u32, &g_elc_hw_cycles).* = trig_count;
            @as(*volatile u32, &g_elc_hw_match).* = 1;
            writeStr("elc: en=1 trig=");
            writeDec(trig_count);
            writeStr(" hw_dmac=PASS\r\n");
            if (board.leds.toggle(board.leds.led1) != ok) break;
        } else {
            @as(*volatile u32, &g_elc_hw_match).* = 0;
            _ = board.leds.on(board.leds.led2);
            writeStr("elc: FAIL hw_dmac\r\n");
        }
        core.time.delayMs(elc_demo_period_ms);
    }
    panicHalt();
}
