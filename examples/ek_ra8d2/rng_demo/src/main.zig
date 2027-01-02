//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RSIP TRNG probe (fail-closed verified) + labeled software DRBG self-test
//! for EK-RA8D2.

const std = @import("std");
const crypto = @import("fw_crypto");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const core = @import("fw_core");

const ok: u16 = 0;
const hw_error: u16 = 0x204;

const rng_demo_baud: u32 = 115_200;
const rng_demo_period_ms: u32 = 1000;
const rng_demo_bytes_per_line: usize = 32;

var prev_block: [rng_demo_bytes_per_line]u8 = @splat(0);
var have_prev: bool = false;
var sw_counter: u32 = 0;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn nibbleToHex(nibble: u8) u8 {
    const n = nibble & 0x0F;
    return if (n < 10) '0' + n else 'a' + (n - 10);
}

fn setupOrHalt() void {
    const cfg: board.bringup.Cfg = .{
        .console_baud = rng_demo_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var out: board.bringup.Rates = .{};
    if (board.bringup.run(&cfg, &out) != ok) panicHalt();
    if (crypto.abi.fw_crypto_init() != ok) panicHalt();
}

fn isAllSame(buf: []const u8) bool {
    for (buf[1..]) |b| {
        if (b != buf[0]) return false;
    }
    return true;
}

fn isAllZero(buf: []const u8) bool {
    for (buf) |b| {
        if (b != 0) return false;
    }
    return true;
}

fn fillSwSelfTestBlock(out: *[rng_demo_bytes_per_line]u8) u16 {
    var seed: [16]u8 = "RA8D2-DRBG-KAT00".*;
    sw_counter +%= 1;
    std.mem.writeInt(u32, seed[12..16], sw_counter, .little);
    return hal.rsip.sha256(&seed, out);
}

fn emitOneLine() u16 {
    var rng: [rng_demo_bytes_per_line]u8 = @splat(0xAA);
    var hex: [rng_demo_bytes_per_line * 2]u8 = @splat(0);

    var hw_trng = false;
    if (hal.rsip.trngRead(&rng) == ok) {
        hw_trng = true;
    } else if (crypto.abi.fw_crypto_random(&rng, rng.len) == ok) {
        hw_trng = true;
    } else {
        // Verify fail-closed guarantee: buffer must have been scrubbed to zero.
        if (!isAllZero(&rng)) {
            _ = board.console.write("rng_demo: FAIL not-zeroed-on-fail-closed\r\n");
            return hw_error;
        }
        if (fillSwSelfTestBlock(&rng) != ok) return hw_error;
    }

    if (isAllSame(&rng)) {
        _ = board.console.write("rng_demo: FAIL stuck\r\n");
        return hw_error;
    }
    if (have_prev and std.mem.eql(u8, &prev_block, &rng)) {
        _ = board.console.write("rng_demo: FAIL repeat\r\n");
        return hw_error;
    }
    prev_block = rng;
    have_prev = true;

    for (rng, 0..) |b, i| {
        hex[i * 2] = nibbleToHex(b >> 4);
        hex[i * 2 + 1] = nibbleToHex(b);
    }
    if (board.console.write("rng: ") != ok) return hw_error;
    if (board.console.write(&hex) != ok) return hw_error;
    if (board.console.write("\r\n") != ok) return hw_error;

    if (hw_trng) {
        _ = board.console.write("rng: RSIP TRNG OK (hardware entropy)\r\n");
    } else {
        _ = board.console.write("rng: PRNG stub OK (fail-closed RSIP verified, deterministic NOT entropy)\r\n");
    }
    return ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    while (true) {
        if (emitOneLine() != ok) {
            _ = board.leds.on(board.leds.led2);
            break;
        }
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(rng_demo_period_ms);
    }
    panicHalt();
}
