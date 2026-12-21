//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Minimal bootable RISC-V RV32IMC firmware demo for QEMU `virt` (RA8FW-1831).

const fw_if_api = @import("fw_if_api");
const board = @import("fw_board_rv32_virt");

const sifive_test_finisher: usize = 0x0010_0000;
const finisher_pass: u32 = 0x5555;
const demo_tick_delta: u64 = 100_000;
const demo_target_ticks: u64 = 4;

extern var __bss_start: u8;
extern var __bss_end: u8;

var g_sched: board.context_switch.Scheduler = board.context_switch.Scheduler.init();
var g_clint: board.clint.Controller = board.clint.Controller.init(board.clint.default_timebase_hz, true);
var g_uart: board.uart16550.Controller = board.uart16550.Controller.init(true);
var g_stack_a: [1024]u8 align(16) = @splat(0);
var g_stack_b: [1024]u8 align(16) = @splat(0);

fn poweroffPass() noreturn {
    if (comptime board.trap.is_riscv32_target) {
        @as(*volatile u32, @ptrFromInt(sifive_test_finisher)).* = finisher_pass;
    }
    while (true) {
        if (comptime board.trap.is_riscv32_target) {
            asm volatile ("wfi");
        }
    }
}

fn trapDispatch(frame: *board.trap.TrapFrame) callconv(.c) *board.trap.TrapFrame {
    const next = g_sched.handleTrap(frame, &g_clint, demo_tick_delta);
    if (g_sched.ticks >= demo_target_ticks) {
        g_uart.writeSlice("fw_board_rv32_virt: scheduler ticks complete, shutting down\r\n");
        poweroffPass();
    }
    return next;
}

fn workerA(arg: usize) callconv(.c) void {
    _ = arg;
    while (true) {
        g_uart.writeSlice("[rv32] task A tick\r\n");
        board.trap.ecallYield();
        if (comptime board.trap.is_riscv32_target) {
            asm volatile ("wfi");
        }
    }
}

fn workerB(arg: usize) callconv(.c) void {
    _ = arg;
    while (true) {
        g_uart.writeSlice("[rv32] task B tick\r\n");
        board.trap.ecallYield();
        if (comptime board.trap.is_riscv32_target) {
            asm volatile ("wfi");
        }
    }
}

export fn rv32Reset() callconv(.c) noreturn {
    if (comptime board.trap.is_riscv32_target) {
        const bss_start: [*]u8 = @ptrCast(&__bss_start);
        const bss_end: [*]u8 = @ptrCast(&__bss_end);
        const bss_len = @intFromPtr(bss_end) - @intFromPtr(bss_start);
        @memset(bss_start[0..bss_len], 0);
    }

    var uart_h: fw_if_api.uart.Uart = .{ .iface = null, .ctx = null, .bound = false };
    _ = g_uart.bind(&uart_h);
    _ = fw_if_api.uart.configure(&uart_h, 0, .{
        .baud = 115_200,
        .data_bits = fw_if_api.uart.DataBits.eight,
        .parity = fw_if_api.uart.Parity.none,
        .stop_bits = fw_if_api.uart.StopBits.one,
    });
    const banner = "fw_board_rv32_virt: RV32IMC M-mode boot OK (CLINT+UART16550+trap)\r\n";
    _ = fw_if_api.uart.write(&uart_h, 0, banner.ptr, banner.len);

    _ = g_sched.addTask(&g_stack_a, @intFromPtr(&workerA), 1, @intFromPtr(&poweroffPass)) catch {};
    _ = g_sched.addTask(&g_stack_b, @intFromPtr(&workerB), 2, @intFromPtr(&poweroffPass)) catch {};

    board.trap.setDispatcher(&trapDispatch);
    board.trap.installMtvec(@intFromPtr(&board.trap.rv32TrapEntry));
    _ = g_clint.scheduleNextTick(demo_tick_delta);
    board.trap.enableTimerInterrupt();
    board.trap.enableGlobalInterrupts();

    board.trap.ecallYield();
    poweroffPass();
}

pub export fn _start() linksection(".text.init") callconv(.naked) noreturn {
    if (comptime board.trap.is_riscv32_target) {
        asm volatile (
            \\.option push
            \\.option norelax
            \\la gp, __global_pointer$
            \\.option pop
            \\la sp, __stack_top
            \\tail rv32Reset
        );
    } else {
        asm volatile ("");
    }
}
