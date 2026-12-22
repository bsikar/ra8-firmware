//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU0 (Cortex-M85) cache-coherency validator against CPU1 (Cortex-M33).
//! [Ring 1 / app] {World: NS}

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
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

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

pub export var g_cache_coherency_match: u32 = 0;
pub export var g_cache_coherency_mismatch: u32 = 0;

extern var g_ra8_ls_cpu1_mram_start: u32;
extern var g_ra8_ls_cpu1_stack_top: u32;

extern fn ra8_log_init() callconv(.c) void;
extern fn ra8_log_emit_info(tag: ?[*:0]const u8, msg: ?[*:0]const u8) callconv(.c) void;
extern fn ra8_log_emit_info_val(tag: ?[*:0]const u8, label: ?[*:0]const u8, val: u32) callconv(.c) void;
inline fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: ?*const Ra8BoardBringupCfg, out: ?*Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_uart_console_flush() u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_flush() callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_flush());
}
inline fn ra8_board_led_init(id: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_init(id: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_init(id));
}
inline fn ra8_board_led_toggle(id: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(id: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(id));
}
extern fn ra8_cpu1_release(vtor_addr: ?*const u32, sp_addr: ?*const u32) callconv(.c) u16;

inline fn sharedBlock() *volatile CacheCoherencyShared {
    return @ptrFromInt(k_shared_addr);
}

fn consoleInit() bool {
    const cfg = Ra8BoardBringupCfg{ .console_baud = k_baud };
    var out = Ra8BoardBringupOut{};
    return ra8_board_bringup(&cfg, &out) == k_ra8_ok;
}

fn emitPass() void {
    _ = ra8_board_uart_console_write(s_pass_banner.ptr, s_pass_banner.len);
    _ = ra8_board_uart_console_flush();
    ra8_log_emit_info("M85", "cache_coherency_hil: 8 rounds PASS");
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
    ra8_log_init();
    ra8_log_emit_info("M85", "cache_coherency_hil: D-cache ON, non-cacheable shared SRAM");

    const shared = sharedBlock();
    shared.ping_seq = 0;
    shared.pong_seq = 0;
    shared.ping_payload = 0;
    shared.pong_payload = 0;
    asm volatile ("dsb" ::: .{ .memory = true });

    if (!consoleInit()) {
        ra8_log_emit_info("M85", "VCOM console init failed -- banner over ITM only");
    }
    const led_up = ra8_board_led_init(k_ra8_board_led1) == k_ra8_ok;

    const err = ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top);
    ra8_log_emit_info_val("M85", "ra8_cpu1_release rc (0 = ok)", err);
    if (err != k_ra8_ok) {
        ra8_log_emit_info("M85", "release FAILED -- halting");
        parkForever();
    }

    var next_seq: u32 = 1;
    var round: u32 = 0;
    var banner_sent = false;

    while (true) {
        if (led_up and round < k_rounds) {
            _ = ra8_board_led_toggle(k_ra8_board_led1);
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
