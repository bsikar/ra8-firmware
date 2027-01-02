//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Compile-time configuration, priority bands, and error types for the
//! freestanding static Zig RTOS kernel (`RA8FW-1619` / `RA8FW-1620`).

const std = @import("std");
const builtin = @import("builtin");

/// True when compiling for freestanding Armv8-M Thumb (Cortex-M85 / Cortex-M33).
pub const is_armv8m_target: bool =
    (builtin.cpu.arch == .thumb or builtin.cpu.arch == .thumbeb) and
    builtin.os.tag == .freestanding;

/// Save `PRIMASK` and disable interrupts; returns previous `PRIMASK`.
///
/// Armv8-M / ARM AN321 (section 4.6): `isb` after `cpsid i` ensures the
/// interrupt mask takes effect before subsequent critical-section instructions
/// execute on pipelined/superscalar cores (Cortex-M85 / Cortex-M33).
pub fn enterCritical() u32 {
    if (comptime is_armv8m_target) {
        return asm volatile (
            \\mrs %[r], primask
            \\cpsid i
            \\isb
            : [r] "=r" (-> u32),
            :
            : .{ .memory = true });
    }
    return 0;
}

/// Restore `PRIMASK` returned by `enterCritical()`.
///
/// Armv8-M / ARM AN321 (sections 4.6, 4.10): `dsb sy` completes prior
/// critical-section and `SCB.ICSR` writes before unmasking, and `isb` after
/// `msr primask` synchronizes the pipeline so a pended `PendSV` is taken
/// before post-critical-section loads (e.g. `wait_result`) execute on
/// superscalar cores such as Cortex-M85.
pub fn exitCritical(saved_primask: u32) void {
    if (comptime is_armv8m_target) {
        asm volatile (
            \\dsb sy
            \\msr primask, %[s]
            \\isb
            :
            : [s] "r" (saved_primask),
            : .{ .memory = true });
    }
}

/// Sentinel thread identifier representing "no thread".
pub const ThreadId = u8;
pub const invalid_tid: ThreadId = 0xFF;

/// Sentinel timer identifier representing "no timer".
pub const TimerId = u8;
pub const invalid_timer_id: TimerId = 0xFF;

/// Sentinel mutex slot identifier representing "no mutex".
pub const MutexId = u8;
pub const invalid_mutex_id: MutexId = 0xFF;

/// Sentinel module identifier representing kernel privilege (not a module).
pub const ModuleId = u8;
pub const kernel_module_id: ModuleId = 0xFF;

/// Number of priority levels supported by the single-word `@clz` bitmap.
/// Level 0 is highest priority; level 31 is lowest (idle).
pub const priority_levels: usize = 32;
pub const Priority = u5;

/// Portable priority bands
/// so existing `fw_os` callers map cleanly with priorities 0..7 reserved
/// for the composition root.
pub const prio_highest: Priority = 0;
pub const prio_high: Priority = 8;
pub const prio_normal: Priority = 16;
pub const prio_low: Priority = 24;
pub const prio_idle: Priority = 31;

/// Timeout sentinels matching `fw_os` / `fw_rtos` ABI conventions.
pub const no_wait: u32 = 0;
pub const wait_forever: u32 = 0xFFFF_FFFF;

/// Static sizing limits for a kernel instantiation. Every structure is
/// sized at compile time so the kernel performs zero heap allocation.
pub const KernelConfig = struct {
    max_threads: usize = 32,
    max_timers: usize = 32,
    timer_wheel_slots: usize = 64,
    max_mutexes: usize = 16,
    max_held_mutexes_per_thread: usize = 8,
    max_mpu_regions: usize = 8,
    max_grants_per_module: usize = 4,
    max_modules: usize = 8,
    tick_hz: u32 = 1000,
    default_time_slice_ticks: u32 = 0,

    pub fn validate(comptime self: KernelConfig) void {
        if (self.max_threads < 2 or self.max_threads >= invalid_tid) {
            @compileError("max_threads must be in [2, 254]");
        }
        if (self.max_timers < 1 or self.max_timers >= invalid_timer_id) {
            @compileError("max_timers must be in [1, 254]");
        }
        if (self.timer_wheel_slots == 0 or (self.timer_wheel_slots & (self.timer_wheel_slots - 1)) != 0) {
            @compileError("timer_wheel_slots must be a non-zero power of two");
        }
        if (self.max_mutexes < 1 or self.max_mutexes >= invalid_mutex_id) {
            @compileError("max_mutexes must be in [1, 254]");
        }
        if (self.max_held_mutexes_per_thread < 1) {
            @compileError("max_held_mutexes_per_thread must be >= 1");
        }
        if (self.max_mpu_regions < 4 or self.max_mpu_regions > 16) {
            @compileError("max_mpu_regions must be in [4, 16]");
        }
        if (self.max_modules < 1 or self.max_modules >= kernel_module_id) {
            @compileError("max_modules must be in [1, 254]");
        }
        if (self.tick_hz == 0) {
            @compileError("tick_hz must be > 0");
        }
    }
};

/// Unified RTOS kernel error set.
pub const RtosError = error{
    InvalidArg,
    OutOfSlots,
    OutOfRange,
    AlreadyStarted,
    NotStarted,
    WouldBlock,
    TimedOut,
    WaitAborted,
    NotOwner,
    Deadlock,
    QueueFull,
    QueueEmpty,
    InvalidState,
    InvalidStack,
    PermissionDenied,
    NotSupported,
};

/// Result recorded in a TCB when it wakes from a blocking wait.
pub const WaitResult = enum(u8) {
    none = 0,
    ok = 1,
    timed_out = 2,
    aborted = 3,
};

/// Convert a millisecond timeout into kernel ticks (ceiling division so a
/// non-zero millisecond bound never rounds down to `no_wait`).
pub fn msToTicks(timeout_ms: u32, tick_hz: u32) u32 {
    if (timeout_ms == no_wait) return no_wait;
    if (timeout_ms == wait_forever) return wait_forever;
    if (tick_hz == 0) return no_wait;

    const scaled: u64 = @as(u64, timeout_ms) * @as(u64, tick_hz);
    const ticks: u64 = (scaled + 999) / 1000;
    if (ticks == 0) return 1;
    if (ticks >= wait_forever) return wait_forever - 1;
    return @intCast(ticks);
}

/// Convert kernel ticks into milliseconds (truncating floor, saturating).
pub fn ticksToMs(ticks: u32, tick_hz: u32) u32 {
    if (tick_hz == 0) return 0;
    const ms: u64 = (@as(u64, ticks) * 1000) / @as(u64, tick_hz);
    if (ms > std.math.maxInt(u32)) return std.math.maxInt(u32);
    return @intCast(ms);
}

/// Priority bit position in the 32-bit `@clz` ready bitmap.
/// Priority 0 maps to bit 31 (MSB) so `@clz(bitmap)` yields the highest
/// ready priority directly.
pub inline fn priorityMask(prio: Priority) u32 {
    return @as(u32, 0x8000_0000) >> prio;
}
