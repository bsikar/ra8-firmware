//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Generic Armv8-M (Cortex-M33) SysTick timer setup, PendSV/SVC context switch
//! assembly, initial task stack frame layout, and deterministic round-robin
//! scheduler for `libs/boards/fw_board_rp2350` (RA8FW-1828).
//!
//! Pure freestanding Zig: inline assembly is gated on `is_cortex_m33` so the
//! entire frame builder, SysTick math, and scheduler run natively under host
//! `zig test`.

const std = @import("std");
const builtin = @import("builtin");

pub const is_cortex_m33: bool =
    builtin.target.cpu.arch == .thumb and builtin.target.os.tag == .freestanding;

/// Armv8-M System Control Space registers (SysTick + SCB).
pub const scs = struct {
    pub const syst_csr: usize = 0xE000_E010;
    pub const syst_rvr: usize = 0xE000_E014;
    pub const syst_cvr: usize = 0xE000_E018;
    pub const icsr: usize = 0xE000_ED04;
    pub const shpr2: usize = 0xE000_ED1C;
    pub const shpr3: usize = 0xE000_ED20;

    pub const icsr_pendsvset: u32 = 1 << 28;
    pub const syst_csr_enable_tick: u32 = 0x0000_0007;
    pub const syst_max_reload: u32 = 0x00FF_FFFF;

    /// SVC=0xE0 (above PendSV), PendSV=0xFF (lowest), SysTick=0x40.
    pub const shpr2_svc_prio: u32 = 0xE000_0000;
    pub const shpr3_systick_pendsv_prio: u32 = 0x40FF_0000;
};

/// Architectural Cortex-M33 Thread-mode PSP non-FP EXC_RETURN sentinel.
pub const exc_return_thread_psp: u32 = 0xFFFF_FFFD;

/// Initial xPSR with Thumb state bit (bit 24) set.
pub const initial_xpsr_thumb: u32 = 0x0100_0000;

/// Default RP2350 system clock (150 MHz) and 1 kHz OS tick.
pub const default_sysclk_hz: u32 = 150_000_000;
pub const default_tick_hz: u32 = 1_000;

pub const TimerError = error{
    InvalidFrequency,
    ReloadOutOfRange,
};

/// Compute the 24-bit `SYST_RVR` reload value for `cpuclk_hz` at `tick_hz`.
pub fn systickReloadFor(cpuclk_hz: u32, tick_hz: u32) TimerError!u32 {
    if (cpuclk_hz == 0 or tick_hz == 0 or tick_hz > cpuclk_hz) {
        return TimerError.InvalidFrequency;
    }
    const ticks = cpuclk_hz / tick_hz;
    if (ticks < 2 or ticks - 1 > scs.syst_max_reload) {
        return TimerError.ReloadOutOfRange;
    }
    return ticks - 1;
}

/// Hardware-stacked Armv8-M basic exception frame (32 bytes, 8 words).
pub const HwFrame = extern struct {
    r0: u32 = 0,
    r1: u32 = 0,
    r2: u32 = 0,
    r3: u32 = 0,
    r12: u32 = 0,
    lr: u32 = 0,
    pc: u32 = 0,
    xpsr: u32 = initial_xpsr_thumb,
};

/// Full saved Cortex-M33 task frame on PSP: software callee-saved `r4`-`r11` +
/// `exc_return` followed by the hardware-stacked `HwFrame` (68 bytes).
pub const SavedFrame = extern struct {
    r4: u32 = 0,
    r5: u32 = 0,
    r6: u32 = 0,
    r7: u32 = 0,
    r8: u32 = 0,
    r9: u32 = 0,
    r10: u32 = 0,
    r11: u32 = 0,
    exc_return: u32 = exc_return_thread_psp,
    hw: HwFrame = .{},
};

comptime {
    std.debug.assert(@sizeOf(HwFrame) == 32);
    std.debug.assert(@sizeOf(SavedFrame) == 68);
}

pub const TaskState = enum(u8) {
    unused = 0,
    ready = 1,
    running = 2,
};

pub const TaskEntry = *const fn (usize) void;

pub const TaskControlBlock = struct {
    sp: usize = 0,
    stack_limit: usize = 0,
    state: TaskState = .unused,
    run_count: u32 = 0,
};

pub const max_tasks: usize = 8;

/// Static round-robin Cortex-M33 task scheduler (zero heap).
pub const Scheduler = struct {
    tasks: [max_tasks]TaskControlBlock = @splat(.{}),
    task_count: usize = 0,
    current_idx: usize = 0,
    started: bool = false,
    ticks: u64 = 0,
    switches: u64 = 0,

    pub fn init() Scheduler {
        return .{};
    }

    /// Initialize a task's stack with a Cortex-M33 `SavedFrame` (8-byte aligned)
    /// ready for first dispatch via `PendSV`.
    pub fn addTask(
        self: *Scheduler,
        stack: []align(8) u8,
        entry_addr: usize,
        arg: usize,
        exit_trap_addr: usize,
    ) error{ TooManyTasks, StackTooSmall }!usize {
        if (self.task_count >= max_tasks) return error.TooManyTasks;
        if (stack.len < @sizeOf(SavedFrame) + 16) return error.StackTooSmall;

        const base = @intFromPtr(stack.ptr);
        const top = (base + stack.len) & ~@as(usize, 7);
        const sp = (top - @sizeOf(SavedFrame)) & ~@as(usize, 7);

        const frame: *SavedFrame = @ptrFromInt(sp);
        frame.* = .{
            .exc_return = exc_return_thread_psp,
            .hw = .{
                .r0 = @truncate(arg),
                .lr = @truncate(exit_trap_addr),
                .pc = @truncate(entry_addr),
                .xpsr = initial_xpsr_thumb,
            },
        };

        const idx = self.task_count;
        self.tasks[idx] = .{
            .sp = sp,
            .stack_limit = base,
            .state = .ready,
            .run_count = 0,
        };
        self.task_count += 1;
        return idx;
    }

    /// Advance tick counter; returns true when preemption should pend `PendSV`.
    pub fn onTick(self: *Scheduler) bool {
        self.ticks += 1;
        return self.task_count > 1;
    }

    /// Perform one round-robin context switch: saves `current_sp` into the
    /// active TCB and returns the next ready task's `sp` and `stack_limit`.
    pub fn switchFrom(self: *Scheduler, current_sp: usize) struct { sp: usize, limit: usize } {
        if (self.task_count == 0) return .{ .sp = current_sp, .limit = 0 };
        if (self.tasks[self.current_idx].state == .running) {
            self.tasks[self.current_idx].sp = current_sp;
            self.tasks[self.current_idx].state = .ready;
        }
        const next = (self.current_idx + 1) % self.task_count;
        self.current_idx = next;
        self.tasks[next].state = .running;
        self.tasks[next].run_count += 1;
        self.switches += 1;
        return .{ .sp = self.tasks[next].sp, .limit = self.tasks[next].stack_limit };
    }

    /// Return the first task's `(sp, stack_limit)` and mark it running once.
    /// Returns `null` if no tasks exist or the scheduler has already started.
    pub fn startFirst(self: *Scheduler) ?struct { sp: usize, limit: usize } {
        if (self.task_count == 0 or self.started) return null;
        self.started = true;
        self.current_idx = 0;
        self.tasks[0].state = .running;
        self.tasks[0].run_count += 1;
        return .{ .sp = self.tasks[0].sp, .limit = self.tasks[0].stack_limit };
    }
};

var g_active_sched: ?*Scheduler = null;

pub fn bindScheduler(sched: *Scheduler) void {
    g_active_sched = sched;
}

inline fn mmioWrite(addr: usize, val: u32) void {
    @as(*volatile u32, @ptrFromInt(addr)).* = val;
}

/// Program SysTick and SCB exception priorities (SVC, PendSV, SysTick).
pub fn initSysTick(cpuclk_hz: u32, tick_hz: u32) TimerError!void {
    const reload = try systickReloadFor(cpuclk_hz, tick_hz);
    if (comptime is_cortex_m33) {
        mmioWrite(scs.shpr2, scs.shpr2_svc_prio);
        mmioWrite(scs.shpr3, scs.shpr3_systick_pendsv_prio);
        mmioWrite(scs.syst_rvr, reload);
        mmioWrite(scs.syst_cvr, 0);
        mmioWrite(scs.syst_csr, scs.syst_csr_enable_tick);
        asm volatile ("dsb sy\nisb" ::: .{ .memory = true });
    }
}

/// Request a deferred context switch via `SCB.ICSR.PENDSVSET`.
pub fn pendContextSwitch() void {
    if (comptime is_cortex_m33) {
        mmioWrite(scs.icsr, scs.icsr_pendsvset);
        asm volatile ("dsb sy\nisb" ::: .{ .memory = true });
    }
}

/// `SysTick_Handler` for Cortex-M33 vector table.
pub export fn rp2350SysTickHandler() callconv(.c) void {
    if (g_active_sched) |sched| {
        if (sched.onTick()) {
            pendContextSwitch();
        }
    }
}

/// Bootstrap the first task on RP2350 by setting `PSP = 0` and pending `PendSV`.
/// `rp2350PendSvSelect(0)` invokes `Scheduler.startFirst()` once and arms `PSPLIM`.
pub fn startFirstThread() noreturn {
    if (comptime is_cortex_m33) {
        asm volatile (
            \\cpsid i
            \\movs r0, #0
            \\msr psp, r0
            \\msr psplim, r0
            \\dsb sy
            \\isb
            ::: .{ .r0 = true, .memory = true });
        pendContextSwitch();
        asm volatile (
            \\cpsie i
            \\isb
            ::: .{ .memory = true });
    }
    while (true) {
        if (comptime is_cortex_m33) {
            asm volatile ("wfi");
        }
    }
}

/// Helper invoked from `PendSV` assembly to select the next PSP and program `PSPLIM`.
export fn rp2350PendSvSelect(saved_psp: usize) callconv(.c) usize {
    const sched = g_active_sched orelse return saved_psp;
    var next_sp: usize = 0;
    var next_limit: usize = 0;
    if (saved_psp == 0) {
        const first = sched.startFirst() orelse return 0;
        next_sp = first.sp;
        next_limit = first.limit;
    } else {
        const switched = sched.switchFrom(saved_psp);
        next_sp = switched.sp;
        next_limit = switched.limit;
    }
    if (comptime is_cortex_m33) {
        asm volatile ("msr psplim, %[lim]\ndsb sy\nisb"
            :
            : [lim] "r" (next_limit),
            : .{ .memory = true });
    }
    return next_sp;
}

/// Pure-Zig Armv8-M `PendSV` naked context-switch handler.
pub export fn rp2350PendSvHandler() callconv(.naked) void {
    if (comptime is_cortex_m33) {
        asm volatile (
            \\cpsid i
            \\mrs r0, psp
            \\cbz r0, 1f
            \\tst lr, #0x10
            \\it eq
            \\vstmdbeq r0!, {s16-s31}
            \\stmdb r0!, {r4-r11, lr}
            \\1:
            \\push {r4, lr}
            \\bl rp2350PendSvSelect
            \\pop {r4, lr}
            \\cbz r0, 2f
            \\ldmia r0!, {r4-r11, lr}
            \\tst lr, #0x10
            \\it eq
            \\vldmiaeq r0!, {s16-s31}
            \\msr psp, r0
            \\dsb sy
            \\isb
            \\2:
            \\cpsie i
            \\bx lr
        );
    } else {
        asm volatile ("");
    }
}

/// Pure-Zig `SVC` handler (triggers cooperative yield via `PendSV`).
pub export fn rp2350SvcHandler() callconv(.c) void {
    pendContextSwitch();
}

test "systickReloadFor validates frequencies and computes 150 MHz 1 kHz reload" {
    try std.testing.expectEqual(@as(u32, 149_999), try systickReloadFor(default_sysclk_hz, default_tick_hz));
    try std.testing.expectEqual(@as(u32, 11_999), try systickReloadFor(12_000_000, 1_000));
    try std.testing.expectError(TimerError.InvalidFrequency, systickReloadFor(0, 1_000));
    try std.testing.expectError(TimerError.InvalidFrequency, systickReloadFor(12_000_000, 0));
    try std.testing.expectError(TimerError.ReloadOutOfRange, systickReloadFor(150_000_000, 1));
}

test "Scheduler builds Cortex-M33 SavedFrame and round-robins tasks" {
    var sched = Scheduler.init();
    var stack_a: [256]u8 align(8) = @splat(0);
    var stack_b: [256]u8 align(8) = @splat(0);

    const id_a = try sched.addTask(&stack_a, 0x1000_0201, 0xA1, 0x1000_0001);
    const id_b = try sched.addTask(&stack_b, 0x1000_0301, 0xB2, 0x1000_0001);
    try std.testing.expectEqual(@as(usize, 0), id_a);
    try std.testing.expectEqual(@as(usize, 1), id_b);

    const first = sched.startFirst().?;
    try std.testing.expectEqual(@as(usize, 0), first.sp & 7);
    const frame_a: *const SavedFrame = @ptrFromInt(first.sp);
    try std.testing.expectEqual(exc_return_thread_psp, frame_a.exc_return);
    try std.testing.expectEqual(initial_xpsr_thumb, frame_a.hw.xpsr);
    try std.testing.expectEqual(@as(u32, 0xA1), frame_a.hw.r0);
    try std.testing.expectEqual(@as(u32, 0x1000_0201), frame_a.hw.pc);

    try std.testing.expect(sched.onTick());
    const to_b = sched.switchFrom(first.sp - 16);
    try std.testing.expectEqual(@as(usize, 1), sched.current_idx);
    try std.testing.expectEqual(first.sp - 16, sched.tasks[0].sp);
    const frame_b: *const SavedFrame = @ptrFromInt(to_b.sp);
    try std.testing.expectEqual(@as(u32, 0xB2), frame_b.hw.r0);

    const back_a = sched.switchFrom(to_b.sp);
    try std.testing.expectEqual(@as(usize, 0), sched.current_idx);
    try std.testing.expectEqual(first.sp - 16, back_a.sp);
    try std.testing.expectEqual(@as(u64, 2), sched.switches);
}

test "startFirst and rp2350PendSvSelect guard against double start" {
    var sched = Scheduler.init();
    var stack_a: [256]u8 align(8) = @splat(0);
    var stack_b: [256]u8 align(8) = @splat(0);

    _ = try sched.addTask(&stack_a, 0x1000_0201, 0xA1, 0x1000_0001);
    _ = try sched.addTask(&stack_b, 0x1000_0301, 0xB2, 0x1000_0001);

    defer g_active_sched = null;
    g_active_sched = null;
    try std.testing.expectEqual(@as(usize, 0), rp2350PendSvSelect(0));

    bindScheduler(&sched);
    const first_sp = rp2350PendSvSelect(0);
    try std.testing.expect(first_sp != 0);
    try std.testing.expectEqual(@as(u32, 1), sched.tasks[0].run_count);
    try std.testing.expectEqual(TaskState.running, sched.tasks[0].state);

    // Duplicate initial PendSV must not double-count run_count or restart task 0.
    try std.testing.expectEqual(@as(usize, 0), rp2350PendSvSelect(0));
    try std.testing.expectEqual(@as(u32, 1), sched.tasks[0].run_count);
    try std.testing.expect(sched.startFirst() == null);
}
