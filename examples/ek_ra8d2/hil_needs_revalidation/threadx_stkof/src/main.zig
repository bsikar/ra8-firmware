// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie
//
//! threadx_stkof: `ra8_zig_rtos` on CPU0 with one thread that overflows its PSPLIM-guarded stack (`RA8FW-503`).

const std = @import("std");
const rtos = @import("ra8_zig_rtos");

pub const panic = std.debug.no_panic;

const console_baud: u32 = 115200;
const overflow_stack_bytes = 1024;
const overflow_priority: rtos.Priority = 10;
const overflow_depth: u32 = 64;

const rtos_cfg = rtos.KernelConfig{
    .max_threads = 4,
    .max_timers = 2,
    .timer_wheel_slots = 4,
    .max_mutexes = 2,
    .max_mpu_regions = 4,
    .max_grants_per_module = 0,
    .max_modules = 1,
    .tick_hz = 1000,
};

const Kernel = rtos.Kernel(rtos_cfg);
const Port = rtos.Armv8mPort(rtos_cfg);

comptime {
    Port.exportHandlers();
}

extern fn ra8_cgc_init() u16;
extern fn ra8_board_uart_console_init(baud: u32) u32;
extern fn ra8_board_uart_console_write(data: ?[*]const u8, len: usize) u32;

var s_kernel: Kernel = undefined;
var overflow_tid: rtos.ThreadId = rtos.config.invalid_tid;
var overflow_stack: [overflow_stack_bytes]u8 align(8) = undefined;

fn say(line: []const u8) void {
    _ = ra8_board_uart_console_write(line.ptr, line.len);
}

fn park() noreturn {
    while (true) asm volatile ("wfi");
}

fn descend(depth: u32) u32 {
    var frame: [16]u32 = undefined;
    const live: *volatile [16]u32 = &frame;
    live[0] = depth;
    if (depth == 0) return live[0];
    return @call(.never_inline, descend, .{depth - 1}) +% live[0];
}

fn overflowEntry(_: usize) void {
    _ = descend(overflow_depth);
    say("stkof: FAIL (recursion returned without a stack fault)\r\n");
    park();
}

export fn ra8_rtos_on_stkof() callconv(.c) noreturn {
    if (s_kernel.currentThread() == overflow_tid) {
        say("stkof: thread=overflow caught\r\nstkof: PASS\r\n");
    } else {
        say("stkof: FAIL (stack error on an unexpected thread)\r\n");
    }
    park();
}

export fn main() void {
    if (ra8_cgc_init() != 0) park();
    _ = ra8_board_uart_console_init(console_baud);
    say("stkof: start\r\n");

    s_kernel.initInPlace();
    Port.bind(&s_kernel);
    Port.initLowLevel(1_000_000_000, rtos_cfg.tick_hz) catch park();
    overflow_tid = s_kernel.createThread(.{
        .name = "overflow",
        .entry = &overflowEntry,
        .priority = overflow_priority,
        .stack = &overflow_stack,
    }) catch {
        say("stkof: FAIL (thread create rejected)\r\n");
        park();
    };
    _ = s_kernel.start() catch park();
    Port.startFirstThread();
}

export fn UsageFault_Handler() callconv(.naked) void {
    asm volatile (
        \\ movw  r0, #0xED28
        \\ movt  r0, #0xE000
        \\ ldr   r1, [r0]
        \\ tst   r1, #0x100000
        \\ beq   1f
        \\ str   r1, [r0]
        \\ movw  r0, #0xEF34
        \\ movt  r0, #0xE000
        \\ ldr   r1, [r0]
        \\ bic   r1, r1, #1
        \\ str   r1, [r0]
        \\ b     ra8_rtos_on_stkof
        \\1:
        \\ tst   lr, #4
        \\ ite   eq
        \\ mrseq r0, msp
        \\ mrsne r0, psp
        \\ movs  r1, #6
        \\ b     ra8_exception_report
    );
}
