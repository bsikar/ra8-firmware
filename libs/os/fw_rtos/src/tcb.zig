//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static Thread Control Block (TCB), ARMv8-M exception stack frame builder,
//! and ABI-pinned hardware switch context layout.

const std = @import("std");
const cfg_mod = @import("config.zig");

const ThreadId = cfg_mod.ThreadId;
const MutexId = cfg_mod.MutexId;
const ModuleId = cfg_mod.ModuleId;
const Priority = cfg_mod.Priority;
const RtosError = cfg_mod.RtosError;
const WaitResult = cfg_mod.WaitResult;
/// Thread execution privilege level (`CONTROL.nPRIV`).
pub const Privilege = enum(u32) {
    privileged = 0,
    unprivileged = 1,
};

/// ARMv8-M TrustZone security domain associated with a thread.
pub const SecurityWorld = enum(u8) {
    non_secure = 0,
    secure = 1,
};

/// Thread scheduling state machine.
pub const ThreadState = enum(u8) {
    unused = 0,
    ready = 1,
    running = 2,
    suspended = 3,
    sleeping = 4,
    blocked_mutex = 5,
    blocked_semaphore = 6,
    blocked_event_flags = 7,
    blocked_queue_send = 8,
    blocked_queue_recv = 9,
    terminated = 10,
};

/// ARMv8-M `EXC_RETURN` bit definitions (Armv8-M ARM B3.19).
pub const ExcReturn = struct {
    /// Prefix bits [31:7] are all 1s.
    pub const prefix: u32 = 0xFFFF_FF80;
    /// S bit [6]: 1 = Secure stack used, 0 = Non-Secure stack used.
    pub const bit_s: u32 = 1 << 6;
    /// DCRS bit [5]: 1 = Default callee register stacking rules.
    pub const bit_dcrs: u32 = 1 << 5;
    /// FType bit [4]: 1 = standard frame (no FP), 0 = extended FP frame.
    pub const bit_ftype_basic: u32 = 1 << 4;
    /// Mode bit [3]: 1 = return to Thread mode, 0 = Handler mode.
    pub const bit_mode_thread: u32 = 1 << 3;
    /// SPSEL bit [2]: 1 = PSP, 0 = MSP.
    pub const bit_spsel_psp: u32 = 1 << 2;
    /// ES bit [0]: 1 = Secure exception state, 0 = Non-Secure.
    pub const bit_es_secure: u32 = 1 << 0;

    /// Non-Secure Thread mode on PSP, no active FP context (`0xFFFFFFFD` with S=0/ES=0 -> `0xFFFFFFBC` for NS-from-S or `0xFFFFFFFD` in single-world).
    pub const thread_psp_basic: u32 = 0xFFFF_FFFD;
    /// Thread mode on PSP with extended FP frame (`S0-S15, FPSCR` stacked).
    pub const thread_psp_fp: u32 = 0xFFFF_FFED;

    /// Construct an architectural `EXC_RETURN` word for Thread mode on PSP.
    pub fn buildThreadPsp(use_fp: bool, secure_stack: bool, secure_state: bool) u32 {
        var val: u32 = prefix | bit_dcrs | bit_mode_thread | bit_spsel_psp;
        if (!use_fp) val |= bit_ftype_basic;
        if (secure_stack) val |= bit_s;
        if (secure_state) val |= bit_es_secure;
        return val;
    }

    /// True if the `EXC_RETURN` word indicates an extended FP frame (bit 4 == 0).
    pub fn hasExtendedFpFrame(exc_return: u32) bool {
        return (exc_return & bit_ftype_basic) == 0;
    }
};

/// Architectural initial `xPSR` value: Thumb state bit (T = bit 24) set.
pub const initial_xpsr: u32 = 0x0100_0000;

/// Hardware-stacked exception frame on Cortex-M85 / Cortex-M33 (8 words).
pub const HardwareFrame = extern struct {
    r0: u32,
    r1: u32,
    r2: u32,
    r3: u32,
    r12: u32,
    lr: u32,
    pc: u32,
    xpsr: u32,
};

/// Callee-saved software frame pushed/popped by `PendSV_Handler` (9 words).
pub const SoftwareFrame = extern struct {
    r4: u32,
    r5: u32,
    r6: u32,
    r7: u32,
    r8: u32,
    r9: u32,
    r10: u32,
    r11: u32,
    exc_return: u32,
};

/// Combined initial thread stack frame (`sp` points to `sw.r4`).
pub const InitialFrame = extern struct {
    sw: SoftwareFrame,
    hw: HardwareFrame,
};

comptime {
    std.debug.assert(@sizeOf(HardwareFrame) == 32);
    std.debug.assert(@sizeOf(SoftwareFrame) == 36);
    std.debug.assert(@sizeOf(InitialFrame) == 68);
}

/// Minimum usable thread stack size in bytes (covers initial frame + guard headroom).
pub const min_stack_bytes: usize = 128;

/// Result of preparing a static thread stack for first dispatch.
pub const StackInitResult = struct {
    sp: usize,
    stack_limit: usize,
};

/// Prepare an initial ARMv8-M exception + software context frame at the top
/// of `stack` (descending stack, 8-byte aligned top per AAPCS).
///
/// Pure memory write over the caller-owned slice: runs identically on host
/// tests and on Cortex-M85/M33 targets.
pub fn initStackFrame(
    stack: []u8,
    entry_addr: usize,
    arg: usize,
    exit_trampoline_addr: usize,
    use_fp: bool,
) RtosError!StackInitResult {
    return initStackFrameWithPic(stack, entry_addr, arg, exit_trampoline_addr, use_fp, 0);
}

pub fn initStackFrameWithPic(
    stack: []u8,
    entry_addr: usize,
    arg: usize,
    exit_trampoline_addr: usize,
    use_fp: bool,
    pic_base: usize,
) RtosError!StackInitResult {
    if (stack.len < min_stack_bytes) return RtosError.InvalidStack;

    const base_addr = @intFromPtr(stack.ptr);
    if (base_addr > std.math.maxInt(usize) - 7) return RtosError.InvalidStack;
    const limit_addr = std.mem.alignForward(usize, base_addr, 8);
    const raw_top = std.math.add(usize, base_addr, stack.len) catch return RtosError.InvalidStack;
    const aligned_top = raw_top & ~@as(usize, 7);

    if (aligned_top <= limit_addr) return RtosError.InvalidStack;
    const usable = aligned_top - limit_addr;
    if (usable < @sizeOf(InitialFrame) + 32) return RtosError.InvalidStack;

    // Zero stack memory for deterministic debugging / watermark inspection.
    @memset(stack, 0);

    const frame_addr = aligned_top - @sizeOf(InitialFrame);
    const frame_offset = frame_addr - base_addr;

    // Thumb bit cleared in stacked PC per Armv8-M exception return semantics
    // (xPSR.T = 1 selects Thumb state).
    const pc32: u32 = @truncate(entry_addr & ~@as(usize, 1));
    const lr32: u32 = @truncate(exit_trampoline_addr | 1);
    const r0_32: u32 = @truncate(arg);
    _ = use_fp;
    const exc_ret: u32 = ExcReturn.thread_psp_basic;

    const frame = InitialFrame{
        .sw = .{
            .r4 = 0x0404_0404,
            .r5 = 0x0505_0505,
            .r6 = 0x0606_0606,
            .r7 = 0x0707_0707,
            .r8 = 0x0808_0808,
            .r9 = if (pic_base != 0) @truncate(pic_base) else 0x0909_0909,
            .r10 = 0x1010_1010,
            .r11 = 0x1111_1111,
            .exc_return = exc_ret,
        },
        .hw = .{
            .r0 = r0_32,
            .r1 = 0,
            .r2 = 0,
            .r3 = 0,
            .r12 = 0,
            .lr = lr32,
            .pc = pc32,
            .xpsr = initial_xpsr,
        },
    };

    const bytes = std.mem.asBytes(&frame);
    @memcpy(stack[frame_offset .. frame_offset + @sizeOf(InitialFrame)], bytes);

    return .{
        .sp = frame_addr,
        .stack_limit = limit_addr,
    };
}

/// ABI-pinned prefix of every TCB read and written directly by `PendSV_Handler`
/// inline assembly on Cortex-M85 and Cortex-M33.
///
/// Field offsets on 32-bit ARMv8-M:
/// +0: `sp` (saved PSP)
/// +4: `stack_limit` (hardware `PSPLIM`)
/// +8: `control_npriv` (0 = privileged, 1 = unprivileged)
/// +12: `mpu_table_ptr` (pointer to encoded `[N]EncodedRegion`, or 0 for board map)
/// +16: `mpu_region_count` (number of regions in `mpu_table_ptr`)
pub const ArchContext = extern struct {
    sp: usize = 0,
    stack_limit: usize = 0,
    control_npriv: u32 = 0,
    mpu_table_ptr: usize = 0,
    mpu_region_count: u32 = 0,
};

comptime {
    const ptr = @sizeOf(usize);
    std.debug.assert(@offsetOf(ArchContext, "sp") == 0);
    std.debug.assert(@offsetOf(ArchContext, "stack_limit") == ptr);
    std.debug.assert(@offsetOf(ArchContext, "control_npriv") == ptr * 2);
    if (ptr == 4) {
        std.debug.assert(@offsetOf(ArchContext, "mpu_table_ptr") == 12);
        std.debug.assert(@offsetOf(ArchContext, "mpu_region_count") == 16);
    }
}

/// Thread creation descriptor.
pub const ThreadDesc = struct {
    name: []const u8 = "thread",
    entry: ?*const fn (usize) void = null,
    entry_addr: usize = 0,
    arg: usize = 0,
    priority: Priority = cfg_mod.prio_normal,
    time_slice_ticks: u32 = 0,
    stack: ?[]u8 = null,
    privilege: Privilege = .privileged,
    world: SecurityWorld = .non_secure,
    module_id: ModuleId = cfg_mod.kernel_module_id,
    mpu_table_ptr: usize = 0,
    mpu_region_count: u32 = 0,
    pic_base: usize = 0,
    use_fp: bool = false,
    auto_start: bool = true,
};

/// Static Thread Control Block parameterized by `KernelConfig`.
pub fn Tcb(comptime cfg: cfg_mod.KernelConfig) type {
    return struct {
        /// Must stay at offset 0 for direct assembly indexing.
        arch: ArchContext = .{},

        id: ThreadId = cfg_mod.invalid_tid,
        state: ThreadState = .unused,
        base_priority: Priority = cfg_mod.prio_idle,
        effective_priority: Priority = cfg_mod.prio_idle,

        time_slice_ticks: u32 = 0,
        slice_remaining: u32 = 0,

        stack_base: usize = 0,
        stack_size: u32 = 0,

        entry: ?*const fn (usize) void = null,
        arg: usize = 0,
        name_buf: [16]u8 = @splat(0),
        name_len: u8 = 0,

        // Intrusive doubly-linked ready queue links.
        ready_prev: ThreadId = cfg_mod.invalid_tid,
        ready_next: ThreadId = cfg_mod.invalid_tid,

        // Intrusive doubly-linked sync wait queue links.
        wait_prev: ThreadId = cfg_mod.invalid_tid,
        wait_next: ThreadId = cfg_mod.invalid_tid,

        // Intrusive sleep / timeout wheel links.
        sleep_prev: ThreadId = cfg_mod.invalid_tid,
        sleep_next: ThreadId = cfg_mod.invalid_tid,
        wake_tick: u64 = 0,
        in_sleep_wheel: bool = false,

        wait_result: WaitResult = .none,

        // EventFlags wait predicate stored directly in TCB (zero heap).
        wait_event_mask: u32 = 0,
        wait_event_all: bool = false,
        wait_event_clear: bool = false,
        wait_event_matched: u32 = 0,

        // Mutex priority-inheritance bookkeeping.
        blocked_on_mutex: MutexId = cfg_mod.invalid_mutex_id,
        held_mutexes: [cfg.max_held_mutexes_per_thread]MutexId =
            @splat(cfg_mod.invalid_mutex_id),
        held_mutex_count: u8 = 0,

        // Isolation & TrustZone metadata.
        privilege: Privilege = .privileged,
        world: SecurityWorld = .non_secure,
        module_id: ModuleId = cfg_mod.kernel_module_id,
        tz_secure_context_id: u32 = 0,
        use_fp: bool = false,

        // Deterministic scheduler accounting.
        dispatch_count: u64 = 0,

        pub fn name(self: *const @This()) []const u8 {
            const n = @min(@as(usize, self.name_len), self.name_buf.len);
            return self.name_buf[0..n];
        }

        pub fn setName(self: *@This(), src: []const u8) void {
            const n = @min(src.len, self.name_buf.len);
            @memcpy(self.name_buf[0..n], src[0..n]);
            self.name_len = @intCast(n);
        }

        pub fn addHeldMutex(self: *@This(), mid: MutexId) RtosError!void {
            const count = @min(@as(usize, self.held_mutex_count), cfg.max_held_mutexes_per_thread);
            for (self.held_mutexes[0..count]) |existing| {
                if (existing == mid) return;
            }
            if (count >= cfg.max_held_mutexes_per_thread) {
                return RtosError.OutOfSlots;
            }
            self.held_mutexes[count] = mid;
            self.held_mutex_count = @intCast(count + 1);
        }

        pub fn removeHeldMutex(self: *@This(), mid: MutexId) void {
            const count = @min(@as(usize, self.held_mutex_count), cfg.max_held_mutexes_per_thread);
            var i: usize = 0;
            while (i < count) : (i += 1) {
                if (self.held_mutexes[i] == mid) {
                    const new_count = count - 1;
                    self.held_mutexes[i] = self.held_mutexes[new_count];
                    self.held_mutexes[new_count] = cfg_mod.invalid_mutex_id;
                    self.held_mutex_count = @intCast(new_count);
                    return;
                }
            }
        }
    };
}

test "Tcb clamps corrupted name_len and held_mutex_count without trapping" {
    const TestTcb = Tcb(.{});
    var t: TestTcb = .{};
    t.setName("worker");
    try std.testing.expectEqualStrings("worker", t.name());
    t.name_len = 255;
    try std.testing.expectEqual(@as(usize, t.name_buf.len), t.name().len);

    try t.addHeldMutex(1);
    t.held_mutex_count = 200;
    try std.testing.expectError(RtosError.OutOfSlots, t.addHeldMutex(2));
    t.removeHeldMutex(1);
    try std.testing.expectEqual(@as(u8, @intCast(t.held_mutexes.len - 1)), t.held_mutex_count);
}
