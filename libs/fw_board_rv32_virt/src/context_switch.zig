//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RISC-V RV32IMC preemptive (CLINT timer) & cooperative (`ecall`) task
//! context switcher and trap dispatcher for `libs/fw_board_rv32_virt`
//! (RA8FW-1830, RA8FW-1831).

const std = @import("std");
const trap = @import("trap.zig");
const clint = @import("clint.zig");

pub const max_tasks: usize = 8;

pub const TaskState = enum(u8) {
    unused = 0,
    ready = 1,
    running = 2,
};

pub const TaskControlBlock = struct {
    frame_ptr: ?*trap.TrapFrame = null,
    stack_base: usize = 0,
    state: TaskState = .unused,
    run_count: u32 = 0,
};

pub const Scheduler = struct {
    tasks: [max_tasks]TaskControlBlock = @splat(.{}),
    task_count: usize = 0,
    current_idx: usize = 0,
    started: bool = false,
    ticks: u64 = 0,
    ecalls: u64 = 0,
    switches: u64 = 0,
    faults: u64 = 0,
    last_fault_mcause: u32 = 0,
    last_fault_mepc: u32 = 0,
    last_fault_mtval: u32 = 0,

    pub fn init() Scheduler {
        return .{};
    }

    pub fn addTask(
        self: *Scheduler,
        stack: []align(16) u8,
        entry_addr: usize,
        arg: usize,
        exit_trap_addr: usize,
    ) error{ TooManyTasks, StackTooSmall }!usize {
        if (self.task_count >= max_tasks) return error.TooManyTasks;
        if (stack.len < @sizeOf(trap.TrapFrame) + 32) return error.StackTooSmall;

        const base = @intFromPtr(stack.ptr);
        const top = (base + stack.len) & ~@as(usize, 15);
        const frame_addr = (top - @sizeOf(trap.TrapFrame)) & ~@as(usize, 15);
        const frame: *trap.TrapFrame = @ptrFromInt(frame_addr);

        frame.* = .{
            .mepc = @truncate(entry_addr),
            .mstatus = trap.csr.mstatus_mpp_m | trap.csr.mstatus_mpie,
        };
        frame.regs[1] = @truncate(exit_trap_addr);
        frame.regs[2] = @truncate(top);
        frame.regs[10] = @truncate(arg);

        const idx = self.task_count;
        self.tasks[idx] = .{
            .frame_ptr = frame,
            .stack_base = base,
            .state = .ready,
            .run_count = 0,
        };
        self.task_count += 1;
        return idx;
    }

    pub fn switchNext(self: *Scheduler, current_frame: *trap.TrapFrame) *trap.TrapFrame {
        if (self.task_count == 0) return current_frame;
        if (!self.started) {
            self.started = true;
            self.current_idx = 0;
            self.tasks[0].state = .running;
            self.tasks[0].run_count += 1;
            self.switches += 1;
            return self.tasks[0].frame_ptr orelse current_frame;
        }
        self.tasks[self.current_idx].frame_ptr = current_frame;
        self.tasks[self.current_idx].state = .ready;

        const next = (self.current_idx + 1) % self.task_count;
        self.current_idx = next;
        self.tasks[next].state = .running;
        self.tasks[next].run_count += 1;
        self.switches += 1;
        return self.tasks[next].frame_ptr orelse current_frame;
    }

    pub fn handleTrap(
        self: *Scheduler,
        frame: *trap.TrapFrame,
        clint_ctrl: ?*clint.Controller,
        tick_delta: u64,
    ) *trap.TrapFrame {
        const cause = trap.Mcause.decode(frame.mcause);

        if (cause.is_interrupt and cause.code == trap.Mcause.irq_machine_timer) {
            self.ticks += 1;
            if (clint_ctrl) |c| {
                _ = c.scheduleNextTick(tick_delta);
            }
            return self.switchNext(frame);
        }

        if (!cause.is_interrupt and cause.code == trap.Mcause.exc_ecall_m) {
            frame.mepc +%= 4;
            self.ecalls += 1;
            return self.switchNext(frame);
        }

        self.faults += 1;
        self.last_fault_mcause = frame.mcause;
        self.last_fault_mepc = frame.mepc;
        self.last_fault_mtval = frame.mtval;
        return frame;
    }
};

// --- tests ---

test "RV32 Scheduler handles CLINT timer preemption, ecall yield, and fault capture" {
    var sched = Scheduler.init();
    var clint_dev = clint.Controller.init(clint.default_timebase_hz, false);
    const tick_delta: u64 = 100_000;

    var stack_a: [512]u8 align(16) = @splat(0);
    var stack_b: [512]u8 align(16) = @splat(0);
    _ = try sched.addTask(&stack_a, 0x8000_1000, 11, 0x8000_0000);
    _ = try sched.addTask(&stack_b, 0x8000_2000, 22, 0x8000_0000);

    var boot_frame: trap.TrapFrame = .{
        .mepc = 0x8000_0100,
        .mcause = trap.Mcause.encode(false, trap.Mcause.exc_ecall_m),
    };
    const f0 = sched.handleTrap(&boot_frame, &clint_dev, tick_delta);
    try std.testing.expectEqual(@as(u32, 0x8000_0104), boot_frame.mepc);
    try std.testing.expectEqual(@as(u32, 0x8000_1000), f0.mepc);
    try std.testing.expectEqual(@as(u32, 11), f0.regs[10]);

    f0.mcause = trap.Mcause.encode(true, trap.Mcause.irq_machine_timer);
    const f1 = sched.handleTrap(f0, &clint_dev, tick_delta);
    try std.testing.expectEqual(@as(u64, 1), sched.ticks);
    try std.testing.expectEqual(tick_delta, clint_dev.shadow_mtimecmp);
    try std.testing.expectEqual(@as(u32, 0x8000_2000), f1.mepc);
    try std.testing.expectEqual(@as(u32, 22), f1.regs[10]);

    f1.mcause = trap.Mcause.encode(false, trap.Mcause.exc_ecall_m);
    const back0 = sched.handleTrap(f1, &clint_dev, tick_delta);
    try std.testing.expectEqual(f0, back0);
    try std.testing.expectEqual(@as(u32, 0x8000_2004), f1.mepc);
    try std.testing.expectEqual(@as(u64, 2), sched.ecalls);
    try std.testing.expectEqual(@as(u64, 3), sched.switches);

    var fault_frame: trap.TrapFrame = .{
        .mepc = 0x8000_3334,
        .mcause = trap.Mcause.encode(false, trap.Mcause.exc_illegal_insn),
        .mtval = 0xDEAD_BEEF,
    };
    _ = sched.handleTrap(&fault_frame, &clint_dev, tick_delta);
    try std.testing.expectEqual(@as(u64, 1), sched.faults);
    try std.testing.expectEqual(@as(u32, 0xDEAD_BEEF), sched.last_fault_mtval);
}
