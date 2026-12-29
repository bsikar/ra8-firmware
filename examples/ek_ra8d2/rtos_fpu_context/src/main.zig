//! First-party Zig RTOS FPU context switch verification (`RA8FW-624` / `RA8FW-1621`).

const std = @import("std");
const rtos = @import("fw_rtos");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

pub const panic = std.debug.no_panic;

const console_baud: u32 = 115200;
const register_count: usize = 32;
const rounds: u32 = 32;
const round_stride: u32 = 0x100;
const seed_a: u32 = 0xA000_0000;
const seed_b: u32 = 0xB000_0000;

const thread_stack_bytes: usize = 2048;
const thread_priority: rtos.Priority = 10;
const completion_all: u32 = 0b11;
const completion_waits: u32 = 10000;

const fpccr_address: usize = 0xE000_EF34;
const fpccr_aspen: u32 = 1 << 31;
const fpccr_lspen: u32 = 1 << 30;
const control_fpca: u32 = 1 << 2;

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

var kernel: Kernel = undefined;
var stack_a: [thread_stack_bytes]u8 align(8) = undefined;
var stack_b: [thread_stack_bytes]u8 align(8) = undefined;
var completion_mask: u32 = 0;
var final_printed: u32 = 0;

noinline fn yieldCurrentThread() void {
    kernel.yield() catch {};
}

noinline fn fpctxSwitch(expected: *const [register_count]u32, observed: *[register_count]u32, control: *u32) void {
    asm volatile (
        \\    vstmdb sp!, {s16-s31}
        \\    mov r8, sp
        \\    bic r3, r8, #7
        \\    mov sp, r3
        \\    vldmia %[expected], {s0-s31}
        \\    mrs r3, control
        \\    str r3, [%[control]]
        \\    blx %[yield_fn]
        \\    vstmia %[observed], {s0-s31}
        \\    mov sp, r8
        \\    vldmia sp!, {s16-s31}
        :
        : [expected] "r" (expected),
          [observed] "r" (observed),
          [control] "r" (control),
          [yield_fn] "r" (&yieldCurrentThread),
        : .{
          .r0 = true,
          .r1 = true,
          .r2 = true,
          .r3 = true,
          .r8 = true,
          .r12 = true,
          .lr = true,
          .s0 = true,
          .s1 = true,
          .s2 = true,
          .s3 = true,
          .s4 = true,
          .s5 = true,
          .s6 = true,
          .s7 = true,
          .s8 = true,
          .s9 = true,
          .s10 = true,
          .s11 = true,
          .s12 = true,
          .s13 = true,
          .s14 = true,
          .s15 = true,
          .memory = true,
          .apsr = true,
        });
}

fn say(line: []const u8) void {
    _ = board.console.write(line);
}

fn park() noreturn {
    while (true) asm volatile ("wfi");
}

fn volatileLoad(word: *u32) u32 {
    return @as(*volatile u32, @ptrCast(word)).*;
}

fn volatileStore(word: *u32, value: u32) void {
    @as(*volatile u32, @ptrCast(word)).* = value;
}

fn mismatch(thread: u8, round: u32, reg: u32) noreturn {
    var buffer: [64]u8 = undefined;
    const line = std.fmt.bufPrint(&buffer, "fpctx: thread={c} FAIL round={d} reg={d}\r\n", .{ thread, round, reg }) catch "fpctx: FAIL format\r\n";
    say(line);
    park();
}

fn peerTimeout(thread: u8) noreturn {
    say(if (thread == 'A') "fpctx: thread=A FAIL peer timeout\r\n" else "fpctx: thread=B FAIL peer timeout\r\n");
    park();
}

fn worker(thread: u8, seed: u32, completion_bit: u32) noreturn {
    var expected: [register_count]u32 align(8) = undefined;
    var observed: [register_count]u32 align(8) = undefined;
    var round: u32 = 0;
    while (round < rounds) : (round += 1) {
        var reg: u32 = 0;
        while (reg < register_count) : (reg += 1) {
            expected[reg] = seed + round * round_stride + reg;
            observed[reg] = 0;
        }
        var control: u32 = 0;
        fpctxSwitch(&expected, &observed, &control);
        if (control & control_fpca == 0) mismatch(thread, round, 0);
        reg = 0;
        while (reg < register_count) : (reg += 1) {
            if (observed[reg] != expected[reg]) mismatch(thread, round, reg);
        }
    }

    say(if (thread == 'A') "fpctx: thread=A PASS\r\n" else "fpctx: thread=B PASS\r\n");
    volatileStore(&completion_mask, volatileLoad(&completion_mask) | completion_bit);

    var wait_count: u32 = 0;
    while (volatileLoad(&completion_mask) != completion_all and wait_count < completion_waits) : (wait_count += 1) {
        kernel.yield() catch {};
    }
    if (volatileLoad(&completion_mask) != completion_all) peerTimeout(thread);

    if (volatileLoad(&final_printed) == 0) {
        volatileStore(&final_printed, 1);
        say("fpctx: PASS\r\n");
    }
    park();
}

fn threadA(_: usize) void {
    worker('A', seed_a, 1);
}

fn threadB(_: usize) void {
    worker('B', seed_b, 2);
}

pub fn main() void {
    if (hal.abi.ra8_cgc_init() != 0) park();
    if (board.console.init(console_baud) != 0) park();

    const fpccr: *volatile u32 = @ptrFromInt(fpccr_address);
    fpccr.* |= fpccr_aspen | fpccr_lspen;
    if (fpccr.* & (fpccr_aspen | fpccr_lspen) != fpccr_aspen | fpccr_lspen) {
        say("fpctx: FAIL fpccr\r\n");
        park();
    }

    say("fpctx: start\r\n");
    kernel.initInPlace();
    Port.bind(&kernel);
    Port.initLowLevel(1_000_000_000, rtos_cfg.tick_hz) catch park();
    _ = kernel.createThread(.{ .name = "fpctx_a", .entry = &threadA, .priority = thread_priority, .stack = &stack_a, .use_fp = true }) catch {
        say("fpctx: FAIL create A\r\n");
        park();
    };
    _ = kernel.createThread(.{ .name = "fpctx_b", .entry = &threadB, .priority = thread_priority, .stack = &stack_b, .use_fp = true }) catch {
        say("fpctx: FAIL create B\r\n");
        park();
    };
    _ = kernel.start() catch park();
    Port.startFirstThread();
}
