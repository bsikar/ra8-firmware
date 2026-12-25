//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU0 (Cortex-M85) cache-coherency validator against CPU1 (Cortex-M33).
//! [Ring 1 / app] {World: NS}

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const k_baud: u32 = 115200;
const k_shared_addr: usize = 0x22100000;
const k_ping_base: u32 = 0x1234;
const k_pong_base: u32 = 0x4321;
const k_rounds: u32 = 8;
const k_poll_budget: u32 = 2000000;
const s_pass_banner = "cache_coherency_hil: 8 rounds PASS\r\n";

const CacheCoherencyShared = extern struct {
    ping_seq: u32,
    pong_seq: u32,
    ping_payload: u32,
    pong_payload: u32,
};

pub export var g_cache_coherency_match: u32 = 0;
pub export var g_cache_coherency_mismatch: u32 = 0;

extern var g_ra8_ls_cpu1_mram_start: u32;
extern var g_ra8_ls_cpu1_stack_top: u32;

inline fn sharedBlock() *volatile CacheCoherencyShared {
    return @ptrFromInt(k_shared_addr);
}

fn consoleInit() bool {
    const cfg: board.bringup.Cfg = .{ .console_baud = k_baud };
    var out: board.bringup.Rates = .{};
    return board.bringup.run(&cfg, &out) == core.err.ok;
}

fn emitPass() void {
    _ = board.console.write(s_pass_banner);
    _ = board.console.flush();
    core.log.emitInfo("M85", "cache_coherency_hil: 8 rounds PASS");
}

fn parkForever() noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

fn waitForPong(shared: *const volatile CacheCoherencyShared, target: u32) bool {
    var i: u32 = 0;
    while (i < k_poll_budget) : (i += 1) {
        if (shared.pong_seq == target) return true;
    }
    return false;
}

fn doRound(shared: *volatile CacheCoherencyShared, round: u32, next_seq: *u32) void {
    const expect = k_pong_base +% round;
    shared.ping_payload = k_ping_base +% round;
    asm volatile ("dsb" ::: .{ .memory = true });
    shared.ping_seq = next_seq.*;

    var ok = waitForPong(shared, next_seq.*);
    if (ok) {
        ok = shared.pong_payload == expect;
    }
    if (ok) {
        const p: *volatile u32 = @ptrCast(&g_cache_coherency_match);
        p.* +%= 1;
    } else {
        const p: *volatile u32 = @ptrCast(&g_cache_coherency_mismatch);
        p.* +%= 1;
    }
    next_seq.* +%= 1;
}

pub fn main() void {
    core.log.init();
    core.log.emitInfo("M85", "cache_coherency_hil: D-cache ON, non-cacheable shared SRAM");

    const shared = sharedBlock();
    shared.ping_seq = 0;
    shared.pong_seq = 0;
    shared.ping_payload = 0;
    shared.pong_payload = 0;
    asm volatile ("dsb" ::: .{ .memory = true });

    if (!consoleInit()) {
        core.log.emitInfo("M85", "VCOM console init failed -- banner over ITM only");
    }
    const led_up = board.leds.init(board.leds.led1) == core.err.ok;

    const err = hal.abi.ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top);
    core.log.emitInfoVal("M85", "ra8_cpu1_release rc (0 = ok)", err);
    if (err != core.err.ok) {
        core.log.emitInfo("M85", "release FAILED -- halting");
        parkForever();
    }

    var next_seq: u32 = 1;
    var round: u32 = 0;
    var banner_sent = false;

    while (true) {
        if (led_up and round < k_rounds) {
            _ = board.leds.toggle(board.leds.led1);
        }
        doRound(shared, round, &next_seq);
        const matches = @as(*const volatile u32, @ptrCast(&g_cache_coherency_match)).*;
        if (!banner_sent and matches >= k_rounds) {
            emitPass();
            banner_sent = true;
        }
        round +%= 1;
    }
}
