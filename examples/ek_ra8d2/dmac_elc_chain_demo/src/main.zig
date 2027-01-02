//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hardware GPT0 -> ELC/DELSR -> DMAC0 zero-CPU transfer chain demo
//! for EK-RA8D2.

const std = @import("std");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const uart_baud: u32 = 115_200;
const gpt0_channel: u8 = 0;
const dmac_channel: u8 = 0;
const elc_slot: u8 = 0;
const gpt0_ovf_elc_event: u16 = 0x0C1;
const gpt_period_ticks: u32 = 0x03FF;

const stage_count: u32 = 4;
const block_words: usize = 32;
const block_bytes: usize = block_words * @sizeOf(u32);
const total_bytes: u32 = stage_count * block_bytes;
const wait_budget: u32 = 250_000;

const fnv_offset: u32 = 2166136261;
const fnv_prime: u32 = 16777619;
const hex_digits = "0123456789ABCDEF";

var src_block: [block_words]u32 align(32) = @splat(0);
var dst_block: [block_words]u32 align(32) = @splat(0);

export var g_chain_blocks: u32 = 0;
export var g_chain_crc: u32 = 0;
export var g_chain_pass: u32 = 0;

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

fn writeHex32(val: u32) void {
    var buf: [8]u8 = undefined;
    for (0..8) |i| {
        const shift: u5 = @intCast((7 - i) * 4);
        buf[i] = hex_digits[@intCast((val >> shift) & 0xF)];
    }
    writeStr(&buf);
}

fn fnvUpdate(hash_in: u32, words: []const u32) u32 {
    var h = hash_in;
    const bytes = std.mem.sliceAsBytes(words);
    for (bytes) |b| {
        h = (h ^ b) *% fnv_prime;
    }
    return h;
}

fn runChain(out_crc: *u32) bool {
    if (hal.sys.elc.ra8_elc_init() != ok) return false;
    defer _ = hal.sys.elc.ra8_elc_deinit();

    var elc_en = false;
    if (hal.sys.elc.ra8_elc_is_enabled(&elc_en) != ok or !elc_en) return false;
    if (hal.sys.elc.ra8_elc_link(elc_slot, gpt0_ovf_elc_event) != ok) return false;
    defer _ = hal.sys.elc.ra8_elc_unlink(elc_slot);

    if (hal.abi.ra8_dma_init() != ok) return false;
    defer _ = hal.abi.ra8_dma_deinit();

    const gpt_cfg = hal.gpt.Cfg{
        .mode = hal.gpt.Mode.saw_pwm,
        .prescaler = hal.gpt.Prescaler.div_1,
        .period = gpt_period_ticks,
        .duty_a = 0,
        .duty_b = 0,
        .auto_start = false,
    };
    if (hal.abi.ra8_gpt_init(gpt0_channel, &gpt_cfg) != ok) return false;
    defer _ = hal.abi.ra8_gpt_deinit(gpt0_channel);

    var running_crc: u32 = fnv_offset;
    var stage: u32 = 0;
    while (stage < stage_count) : (stage += 1) {
        for (0..block_words) |i| {
            src_block[i] = 0xD4AC_0000 +% (stage *% 0x1000) +% @as(u32, @intCast(i * 17 + 3));
            dst_block[i] = 0;
        }
        _ = hal.abi.ra8_cache_dcache_clean_by_addr(&src_block, @sizeOf(@TypeOf(src_block)));
        _ = hal.abi.ra8_cache_dcache_clean_invalidate_by_addr(&dst_block, @sizeOf(@TypeOf(dst_block)));
        asm volatile ("dsb" ::: .{ .memory = true });

        const dmac_cfg = hal.dmac.Config{
            .src = @intFromPtr(&src_block[0]),
            .dst = @intFromPtr(&dst_block[0]),
            .count = block_words,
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

        const dst_tail: *const volatile u32 = &dst_block[block_words - 1];
        const expected_tail = src_block[block_words - 1];
        var spin: u32 = 0;
        while (spin < wait_budget) : (spin += 1) {
            _ = hal.abi.ra8_cache_dcache_invalidate_by_addr(&dst_block, @sizeOf(@TypeOf(dst_block)));
            if (dst_tail.* == expected_tail) break;
            asm volatile ("nop");
        }

        _ = hal.abi.ra8_gpt_stop(gpt0_channel);
        _ = hal.abi.ra8_dmac_wait_idle(dmac_channel, 10_000);
        _ = hal.abi.ra8_dmac_stop(dmac_channel);

        asm volatile ("dsb" ::: .{ .memory = true });
        if (!std.mem.eql(u32, &src_block, &dst_block)) return false;

        running_crc = fnvUpdate(running_crc, &dst_block);
        @as(*volatile u32, &g_chain_blocks).* = stage + 1;
    }

    out_crc.* = running_crc;
    return true;
}

pub fn main() void {
    const bcfg = board.bringup.Cfg{
        .console_baud = uart_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var bout = board.bringup.Rates{};
    if (board.bringup.run(&bcfg, &bout) != ok) panicHalt();
    hal.isr.enableGlobals();

    writeStr("dmac_elc_chain_demo: boot\r\n");

    var crc: u32 = 0;
    if (!runChain(&crc)) {
        _ = board.leds.on(board.leds.led2);
        writeStr("dmac_elc_chain_demo: FAIL\r\n");
        _ = board.console.flush();
        panicHalt();
    }

    @as(*volatile u32, &g_chain_crc).* = crc;
    @as(*volatile u32, &g_chain_pass).* = 1;
    _ = board.leds.on(board.leds.led1);

    writeStr("dmac_elc_chain_demo: PASS blocks=");
    writeDec(stage_count);
    writeStr(" bytes=");
    writeDec(total_bytes);
    writeStr(" crc=0x");
    writeHex32(crc);
    writeStr("\r\n");
    _ = board.console.flush();
    panicHalt();
}
