//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! cpu1_routed_irq, M85 half (RA8FW-809). Brings up the clock and the SCI8
//! VCOM console, clears the shared block, releases CPU1 and waits for it to
//! arm, hands GPT0's overflow event to CPU1 in INTSELR, starts GPT0, and
//! prints PASS once CPU1's handler has reported. Any failed step prints FAIL.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const shared = @import("shared.zig");

pub const baud: u32 = 115_200;
/// Polls of the shared block before giving up: about two seconds at 1 GHz.
pub const spin_limit: u32 = 400_000_000;
pub const pass_line = "cpu1_routed_irq: CPU1 handled GPT0 PASS\r\n";
pub const fail_line = "cpu1_routed_irq: FAIL\r\n";
/// GPT0's period in PCLKD cycles.
pub const period: u32 = 0x1000;

const GptCfg = hal.gpt.Cfg;
const saw_pwm: u8 = 0;
const div_1: u8 = 0;
const gpt0: u8 = 0;

const ok: u16 = core.err.ok;
const ok_err: u16 = core.err.ok;
const ra8_gpt_start_free_run = hal.direct.ra8_gpt_start_free_run;
extern const g_ra8_ls_cpu1_mram_start: u8;
extern const g_ra8_ls_cpu1_stack_top: u8;

fn say(line: []const u8) void {
    _ = board.console.write(line);
    _ = board.console.flush();
}

fn waitSet(word: *volatile u32) bool {
    var polls: u32 = 0;
    while (polls < spin_limit) : (polls += 1) {
        if (word.* != 0) return true;
    }
    return false;
}

fn park() noreturn {
    while (true) asm volatile ("wfi");
}

/// Hands the event to CPU1 and starts GPT0; false if the timer refused.
fn fire() bool {
    shared.intselr().* |= shared.intselrBit();
    const cfg = GptCfg{ .mode = saw_pwm, .prescaler = div_1, .period = period, .duty_a = 0, .duty_b = 0, .auto_start = false };
    if (hal.abi.ra8_gpt_init(gpt0, &cfg) != ok_err) return false;
    return ra8_gpt_start_free_run(gpt0, period) == ok_err;
}

fn run(block: *volatile shared.Block) bool {
    if (hal.abi.ra8_cpu1_release(@constCast(&g_ra8_ls_cpu1_mram_start), @constCast(&g_ra8_ls_cpu1_stack_top)) != ok) return false;
    if (!waitSet(&block.armed)) return false;
    if (!fire()) return false;
    return waitSet(&block.irq_count);
}

pub fn main() void {
    const block = shared.block();
    block.* = .{ .armed = 0, .irq_count = 0 };
    asm volatile ("dsb" ::: .{ .memory = true });
    if (hal.abi.ra8_cgc_init() != ok) park();
    const console = board.console.init(baud) == ok;
    const passed = run(block);
    if (console) say(if (passed) pass_line else fail_line);
    park();
}
