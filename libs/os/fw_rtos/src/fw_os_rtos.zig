//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_os` binding backed by `fw_rtos`
//! (`RA8FW-1621`).
//!
//! Provides both:
//! - Pure, host-testable mapping helpers (`ticksForMs`, `msForTicks`,
//! `priorityForBand`, `errForRtos`).
//! - `FwOsRuntime(cfg)`: caller-owned `fw_os_*_t` control-block placement and
//! forwarding onto a `Kernel(cfg)`.

const std = @import("std");
const cfg_mod = @import("config.zig");
const sched_mod = @import("scheduler.zig");
const sync_mod = @import("sync.zig");

pub const Err = struct {
    pub const ok: u16 = 0;
    pub const no_mem: u16 = 0x102;
    pub const invalid_arg: u16 = 0x103;
    pub const invalid_state: u16 = 0x104;
    pub const invalid_size: u16 = 0x105;
    pub const not_supported: u16 = 0x107;
    pub const timeout: u16 = 0x108;
    pub const busy: u16 = 0x109;
    pub const would_block: u16 = 0x10B;
    pub const not_initialized: u16 = 0x10F;
    pub const access_denied: u16 = 0x112;
    pub const rtos_error: u16 = 0x301;
};

pub const no_wait: u32 = cfg_mod.no_wait;
pub const wait_forever: u32 = cfg_mod.wait_forever;

pub const thread_storage_words: usize = 32;
pub const mutex_storage_words: usize = 16;
pub const sem_storage_words: usize = 16;
pub const queue_storage_words: usize = 16;

pub const ThreadStorage = extern struct {
    storage: [thread_storage_words]u64 = @splat(0),
};
pub const MutexStorage = extern struct {
    storage: [mutex_storage_words]u64 = @splat(0),
};
pub const SemStorage = extern struct {
    storage: [sem_storage_words]u64 = @splat(0),
};

pub const ThreadCfgC = extern struct {
    name: ?[*:0]const u8 = null,
    entry: ?*const fn (?*anyopaque) void = null,
    arg: ?*anyopaque = null,
    stack: ?*anyopaque = null,
    stack_bytes: usize = 0,
    priority: u32 = 2,
};

/// Convert an `fw_os` millisecond bound into `fw_rtos` ticks (ceiling,
/// clamped below `wait_forever`).
pub fn ticksForMs(timeout_ms: u32, tick_hz: u32) u32 {
    return cfg_mod.msToTicks(timeout_ms, tick_hz);
}

/// Convert a kernel tick count into wrapping 32-bit milliseconds.
pub fn msForTicks(ticks: u64, tick_hz: u32) u32 {
    if (tick_hz == 0) return 0;
    const ms: u128 = (@as(u128, ticks) * 1000) / @as(u128, tick_hz);
    return @truncate(ms);
}

/// Map a 4-band portable `fw_os_priority_t` (0=idle .. 3=high) onto
/// `fw_rtos` priority scale (0..31, lower is more urgent).
pub fn priorityForBand(band: u32) cfg_mod.Priority {
    return switch (band) {
        0 => cfg_mod.prio_idle,
        1 => cfg_mod.prio_low,
        3 => cfg_mod.prio_high,
        else => cfg_mod.prio_normal,
    };
}

/// Map an `RtosError` onto an `ra8_err_t` status code.
pub fn errForRtos(err: cfg_mod.RtosError, waited: bool) u16 {
    return switch (err) {
        error.InvalidArg, error.InvalidStack, error.OutOfRange => Err.invalid_arg,
        error.OutOfSlots => Err.no_mem,
        error.AlreadyStarted, error.NotStarted, error.InvalidState, error.Deadlock => Err.invalid_state,
        error.WouldBlock, error.QueueFull, error.QueueEmpty => if (waited) Err.timeout else Err.would_block,
        error.TimedOut, error.WaitAborted => Err.timeout,
        error.NotOwner, error.PermissionDenied => Err.access_denied,
        error.NotSupported => Err.not_supported,
    };
}

const thread_magic: u32 = 0x5A52_5448; // "ZRTH"
const mutex_magic: u32 = 0x5A52_4D58; // "ZRMX"
const sem_magic: u32 = 0x5A52_5345; // "ZRSE"
const min_stack_bytes: usize = 128;

pub fn FwOsRuntime(comptime cfg: cfg_mod.KernelConfig) type {
    const KernelType = sched_mod.Kernel(cfg);
    const MutexType = sync_mod.Mutex(cfg);
    const SemType = sync_mod.Semaphore(cfg);

    const InternalThread = struct {
        tid: cfg_mod.ThreadId = cfg_mod.invalid_tid,
        entry: ?*const fn (?*anyopaque) void = null,
        arg: ?*anyopaque = null,
        magic: u32 = 0,
    };

    const InternalMutex = struct {
        mtx: MutexType = undefined,
        magic: u32 = 0,
    };

    const InternalSem = struct {
        sem: SemType = undefined,
        magic: u32 = 0,
    };

    comptime {
        std.debug.assert(@sizeOf(InternalThread) <= @sizeOf(ThreadStorage));
        std.debug.assert(@sizeOf(InternalMutex) <= @sizeOf(MutexStorage));
        std.debug.assert(@sizeOf(InternalSem) <= @sizeOf(SemStorage));
        std.debug.assert(@alignOf(InternalThread) <= @alignOf(ThreadStorage));
        std.debug.assert(@alignOf(InternalMutex) <= @alignOf(MutexStorage));
        std.debug.assert(@alignOf(InternalSem) <= @alignOf(SemStorage));
    }

    return struct {
        pub var bound_kernel: ?*KernelType = null;

        pub fn bind(kernel: *KernelType) void {
            bound_kernel = kernel;
        }

        fn threadTrampoline(arg_word: usize) void {
            if (arg_word == 0) return;
            const self: *InternalThread = @ptrFromInt(arg_word);
            if (self.magic == thread_magic) {
                if (self.entry) |fn_ptr| {
                    fn_ptr(self.arg);
                }
            }
        }

        pub fn threadCreate(thread_opt: ?*ThreadStorage, tcfg_opt: ?*const ThreadCfgC) u16 {
            const k = bound_kernel orelse return Err.not_initialized;
            const thread_ptr = thread_opt orelse return Err.invalid_arg;
            const tcfg = tcfg_opt orelse return Err.invalid_arg;
            if (tcfg.entry == null or tcfg.stack == null or tcfg.stack_bytes < min_stack_bytes) {
                return Err.invalid_arg;
            }
            if (tcfg.priority > 3) return Err.invalid_arg;

            const self: *InternalThread = @ptrCast(@alignCast(thread_ptr));
            self.entry = tcfg.entry;
            self.arg = tcfg.arg;
            self.magic = thread_magic;

            const stack_ptr: [*]u8 = @ptrCast(tcfg.stack.?);
            const name_slice: []const u8 = if (tcfg.name) |n| std.mem.span(n) else "fw_os";
            const tid = k.createThread(.{
                .name = name_slice,
                .entry = &threadTrampoline,
                .arg = @intFromPtr(self),
                .priority = priorityForBand(tcfg.priority),
                .stack = stack_ptr[0..tcfg.stack_bytes],
                .auto_start = false,
            }) catch |err| {
                self.magic = 0;
                return errForRtos(err, false);
            };
            self.tid = tid;
            k.resumeThread(tid) catch |err| {
                self.magic = 0;
                self.tid = cfg_mod.invalid_tid;
                return errForRtos(err, false);
            };
            return Err.ok;
        }

        pub fn threadDelete(thread_opt: ?*ThreadStorage) u16 {
            const k = bound_kernel orelse return Err.not_initialized;
            const thread_ptr = thread_opt orelse return Err.invalid_arg;
            const self: *InternalThread = @ptrCast(@alignCast(thread_ptr));
            if (self.magic != thread_magic) return Err.invalid_state;
            if (k.currentThread()) |cur| {
                if (cur == self.tid) return Err.invalid_state;
            }
            k.terminateThread(self.tid) catch |err| return errForRtos(err, false);
            self.magic = 0;
            self.tid = cfg_mod.invalid_tid;
            return Err.ok;
        }

        pub fn threadSleepMs(ms: u32) void {
            const k = bound_kernel orelse return;
            if (ms == 0) {
                k.yield() catch {};
                return;
            }
            const ticks = ticksForMs(ms, cfg.tick_hz);
            k.sleep(ticks) catch {};
        }

        pub fn threadYield() void {
            const k = bound_kernel orelse return;
            k.yield() catch {};
        }

        pub fn mutexInit(mutex_opt: ?*MutexStorage, recursive: bool) u16 {
            const k = bound_kernel orelse return Err.not_initialized;
            const mutex_ptr = mutex_opt orelse return Err.invalid_arg;
            const self: *InternalMutex = @ptrCast(@alignCast(mutex_ptr));
            self.mtx = MutexType.init(k, recursive) catch |err| return errForRtos(err, false);
            self.magic = mutex_magic;
            return Err.ok;
        }

        pub fn mutexDeinit(mutex_opt: ?*MutexStorage) u16 {
            const mutex_ptr = mutex_opt orelse return Err.invalid_arg;
            const self: *InternalMutex = @ptrCast(@alignCast(mutex_ptr));
            if (self.magic != mutex_magic) return Err.invalid_state;
            self.mtx.deinit() catch |err| {
                if (err == error.WouldBlock) return Err.busy;
                return errForRtos(err, false);
            };
            self.magic = 0;
            return Err.ok;
        }

        pub fn mutexLock(mutex_opt: ?*MutexStorage, timeout_ms: u32) u16 {
            const k = bound_kernel orelse return Err.not_initialized;
            const mutex_ptr = mutex_opt orelse return Err.invalid_arg;
            const self: *InternalMutex = @ptrCast(@alignCast(mutex_ptr));
            if (self.magic != mutex_magic) return Err.invalid_state;
            if (!k.started or k.currentThread() == null) return Err.ok;
            const waited = timeout_ms != 0;
            const ticks = ticksForMs(timeout_ms, cfg.tick_hz);
            self.mtx.lock(ticks) catch |err| return errForRtos(err, waited);
            return Err.ok;
        }

        pub fn mutexUnlock(mutex_opt: ?*MutexStorage) u16 {
            const k = bound_kernel orelse return Err.not_initialized;
            const mutex_ptr = mutex_opt orelse return Err.invalid_arg;
            const self: *InternalMutex = @ptrCast(@alignCast(mutex_ptr));
            if (self.magic != mutex_magic) return Err.invalid_state;
            if (!k.started or k.currentThread() == null) return Err.ok;
            self.mtx.unlock() catch |err| return errForRtos(err, false);
            return Err.ok;
        }

        pub fn semInit(sem_opt: ?*SemStorage, initial_count: u32) u16 {
            const k = bound_kernel orelse return Err.not_initialized;
            const sem_ptr = sem_opt orelse return Err.invalid_arg;
            const self: *InternalSem = @ptrCast(@alignCast(sem_ptr));
            self.sem = SemType.init(k, initial_count, std.math.maxInt(u32)) catch |err| return errForRtos(err, false);
            self.magic = sem_magic;
            return Err.ok;
        }

        pub fn semDeinit(sem_opt: ?*SemStorage) u16 {
            const sem_ptr = sem_opt orelse return Err.invalid_arg;
            const self: *InternalSem = @ptrCast(@alignCast(sem_ptr));
            if (self.magic != sem_magic) return Err.invalid_state;
            self.sem.deinit() catch |err| {
                if (err == error.WouldBlock) return Err.busy;
                return errForRtos(err, false);
            };
            self.magic = 0;
            return Err.ok;
        }

        pub fn semTake(sem_opt: ?*SemStorage, timeout_ms: u32) u16 {
            const sem_ptr = sem_opt orelse return Err.invalid_arg;
            const self: *InternalSem = @ptrCast(@alignCast(sem_ptr));
            if (self.magic != sem_magic) return Err.invalid_state;
            const waited = timeout_ms != 0;
            const ticks = ticksForMs(timeout_ms, cfg.tick_hz);
            self.sem.acquire(ticks) catch |err| return errForRtos(err, waited);
            return Err.ok;
        }

        pub fn semGive(sem_opt: ?*SemStorage) u16 {
            const sem_ptr = sem_opt orelse return Err.invalid_arg;
            const self: *InternalSem = @ptrCast(@alignCast(sem_ptr));
            if (self.magic != sem_magic) return Err.invalid_state;
            self.sem.release() catch |err| return errForRtos(err, false);
            return Err.ok;
        }

        pub fn uptimeMs() u32 {
            const k = bound_kernel orelse return 0;
            return msForTicks(k.ticks, cfg.tick_hz);
        }

        pub fn tickHz() u32 {
            return cfg.tick_hz;
        }

        pub fn irqLock() u32 {
            return cfg_mod.enterCritical();
        }

        pub fn irqUnlock(key: u32) void {
            cfg_mod.exitCritical(key);
        }

        pub fn exportCSymbols() void {}
    };
}

test "module packImage and loadModuleInPlace executes entry_addr and handles module faults" {
    var k = TestKernel.init();
    var mgr = TestMgr.init(&k, null);
    mgr.fault_callback = &onFault;
    fault_count = 0;

    const nop_words: [16]u16 = @splat(0xBF00);
    const code: [32]u8 = @bitCast(nop_words); // Thumb NOPs
    const data = [_]u8{ 0x08, 0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x80 };
    const relocs = [_]rtos.module.RelocEntry{
        .{ .offset_in_data = 0 },
        .{ .offset_in_data = 4 },
    };

    var img_buf: [256]u8 = undefined;
    const img = try rtos.module.packImage(&img_buf, .{
        .flags = rtos.module_loader.flag_use_fp,
        .code = &code,
        .data = &data,
        .bss_size = 16,
        .entry_offset = 4,
        .stack_size = 512,
        .relocs = &relocs,
        .requested_caps = rtos.grant.Capabilities.all_standard,
        .priority = rtos.config.prio_normal,
    });

    var ram_arena: [1024]u8 align(32) = undefined;
    const image_flash_addr: u32 = 0x0204_0000;
    const ram_addr: u32 = 0x2204_0000;

    const mid = try mgr.loadModuleInPlace(
        img,
        image_flash_addr,
        &ram_arena,
        ram_addr,
        rtos.grant.Capabilities.all_standard,
        true,
    );
    const mod = &mgr.modules[mid];
    const code_start = @sizeOf(rtos.module_loader.ModuleHeader) + relocs.len * @sizeOf(rtos.module_loader.RelocEntry);
    try std.testing.expectEqual(image_flash_addr + @as(u32, @intCast(code_start)) + 4, mod.entry_addr);
    try std.testing.expectEqual(@as(u32, 2), mod.relocs_applied);
    try std.testing.expectEqual(image_flash_addr + @as(u32, @intCast(code_start)) + 8, std.mem.readInt(u32, ram_arena[0..4], .little));
    try std.testing.expectEqual(ram_addr + 4, std.mem.readInt(u32, ram_arena[4..8], .little));

    const tid = mod.entry_thread;
    const tcb = try k.tcbConst(tid);
    try std.testing.expect(tcb.use_fp);
    try std.testing.expectEqual(rtos.tcb.Privilege.unprivileged, tcb.privilege);

    // Create a privileged kernel thread to verify kernel survives module fault.
    const mgr_tid = try k.createThread(.{ .name = "mgr", .priority = rtos.config.prio_low });
    try std.testing.expectEqual(tid, try k.start());

    // Simulate MemManage fault on module thread -> terminated, callback fired, kernel continues on mgr_tid!
    const info = rtos.module_loader.FaultInfo{ .thread_id = tid, .module_id = mid, .pc = mod.entry_addr, .cfsr = 0x82, .mmfar = 0x2210_0040 };
    try std.testing.expect(mgr.handleMemoryFault(tid, &info));
    try std.testing.expectEqual(@as(u32, 1), fault_count);
    try std.testing.expectEqual(mid, fault_mid);
    try std.testing.expectEqual(rtos.tcb.ThreadState.terminated, (try k.tcbConst(tid)).state);
    try std.testing.expectEqual(@as(?rtos.ThreadId, mgr_tid), k.currentThread());

    // Privileged kernel fault is NOT swallowed as a module fault.
    try std.testing.expect(!mgr.handleMemoryFault(mgr_tid, &info));
}

test "fw_os_rtos mappings and runtime lifecycle satisfy fw_os contract" {
    try std.testing.expectEqual(@as(u32, 0), rtos.fw_os_rtos.ticksForMs(0, 1000));
    try std.testing.expectEqual(@as(u32, 1), rtos.fw_os_rtos.ticksForMs(5, 100));
    try std.testing.expectEqual(rtos.fw_os_rtos.wait_forever, rtos.fw_os_rtos.ticksForMs(std.math.maxInt(u32), 1000));
    try std.testing.expectEqual(@as(u32, 250), rtos.fw_os_rtos.msForTicks(25, 100));

    try std.testing.expectEqual(rtos.config.prio_idle, rtos.fw_os_rtos.priorityForBand(0));
    try std.testing.expectEqual(rtos.config.prio_low, rtos.fw_os_rtos.priorityForBand(1));
    try std.testing.expectEqual(rtos.config.prio_normal, rtos.fw_os_rtos.priorityForBand(2));
    try std.testing.expectEqual(rtos.config.prio_high, rtos.fw_os_rtos.priorityForBand(3));

    try std.testing.expectEqual(rtos.fw_os_rtos.Err.would_block, rtos.fw_os_rtos.errForRtos(error.WouldBlock, false));
    try std.testing.expectEqual(rtos.fw_os_rtos.Err.timeout, rtos.fw_os_rtos.errForRtos(error.WouldBlock, true));

    var k = TestKernel.init();
    TestFwOs.bind(&k);
    _ = try k.createThread(.{ .name = "boot", .priority = rtos.config.prio_high });
    _ = try k.start();

    var mtx = rtos.fw_os_rtos.MutexStorage{};
    try std.testing.expectEqual(rtos.fw_os_rtos.Err.ok, TestFwOs.mutexInit(&mtx, false));
    try std.testing.expectEqual(rtos.fw_os_rtos.Err.ok, TestFwOs.mutexLock(&mtx, 0));
    try std.testing.expectEqual(rtos.fw_os_rtos.Err.busy, TestFwOs.mutexDeinit(&mtx));
    try std.testing.expectEqual(rtos.fw_os_rtos.Err.ok, TestFwOs.mutexUnlock(&mtx));
    try std.testing.expectEqual(rtos.fw_os_rtos.Err.ok, TestFwOs.mutexDeinit(&mtx));

    var sem = rtos.fw_os_rtos.SemStorage{};
    try std.testing.expectEqual(rtos.fw_os_rtos.Err.ok, TestFwOs.semInit(&sem, 1));
    try std.testing.expectEqual(rtos.fw_os_rtos.Err.ok, TestFwOs.semTake(&sem, 0));
    try std.testing.expectEqual(rtos.fw_os_rtos.Err.would_block, TestFwOs.semTake(&sem, 0));
    try std.testing.expectEqual(rtos.fw_os_rtos.Err.ok, TestFwOs.semGive(&sem));
    try std.testing.expectEqual(rtos.fw_os_rtos.Err.ok, TestFwOs.semDeinit(&sem));
}

test "module IpcQueuePool and PIC r9 initial register binding" {
    var pool = rtos.module.IpcQueuePool(4, 16, 2).init();
    const q = pool.create(8);
    try std.testing.expect(q >= 0);
    const qid: u32 = @intCast(q);

    var info = rtos.module.QueueInfo{};
    try std.testing.expectEqual(rtos.module.QueueStatus.ok, pool.infoGet(qid, &info));
    try std.testing.expectEqual(@as(u32, 0), info.enqueued);
    try std.testing.expectEqual(@as(u32, 2), info.available);

    var msg_a = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8 };
    var msg_b = [_]u8{ 9, 8, 7, 6, 5, 4, 3, 2 };
    var rx: [8]u8 = @splat(0);

    try std.testing.expectEqual(rtos.module.QueueStatus.empty, pool.receive(qid, &rx, rx.len));
    try std.testing.expectEqual(rtos.module.QueueStatus.ok, pool.send(qid, &msg_a, msg_a.len));
    try std.testing.expectEqual(rtos.module.QueueStatus.ok, pool.send(qid, &msg_b, msg_b.len));
    try std.testing.expectEqual(rtos.module.QueueStatus.full, pool.send(qid, &msg_a, msg_a.len));

    try std.testing.expectEqual(rtos.module.QueueStatus.ok, pool.infoGet(qid, &info));
    try std.testing.expectEqual(@as(u32, 2), info.enqueued);
    try std.testing.expectEqual(@as(u32, 0), info.available);

    try std.testing.expectEqual(rtos.module.QueueStatus.ok, pool.receive(qid, &rx, rx.len));
    try std.testing.expectEqualSlices(u8, &msg_a, &rx);
    try std.testing.expectEqual(rtos.module.QueueStatus.ok, pool.receive(qid, &rx, rx.len));
    try std.testing.expectEqualSlices(u8, &msg_b, &rx);

    var stack_buf: [512]u8 align(8) = undefined;
    const init_res = try rtos.tcb.initStackFrameWithPic(&stack_buf, 0x0800_1001, 1, 0x0800_0200, false, 0x2204_0000);
    const sw: *const rtos.tcb.SoftwareFrame = @ptrFromInt(init_res.sp);
    try std.testing.expectEqual(@as(u32, 0x2204_0000), sw.r9);
}

test "fw_os_rtos msForTicks handles large u64 ticks without overflow and SVC rejects null queue buffer" {
    // Large u64 tick counts must not overflow u64 * 1000.
    const big_ticks: u64 = (std.math.maxInt(u64) / 1000) + 12345;
    _ = rtos.fw_os_rtos.msForTicks(big_ticks, 1000);
    try std.testing.expectEqual(@as(u32, 0x4000_0000), rtos.fw_os_rtos.msForTicks(0x2000_0000, 100));

    // Module SVC queue_send / queue_recv with null ptr (r2=0, r3=0) must return -3, not panic.
    var k = TestKernel.init();
    var mgr = TestMgr.init(&k, null);
    var pool = rtos.module.IpcQueuePool(2, 16, 2).init();
    const qid = pool.create(8);
    try std.testing.expect(qid >= 0);

    const Binding = rtos.ModulePortBinding(test_cfg);
    Binding.bind(&mgr);
    Binding.bindQueues(&pool);
    _ = try k.createThread(.{ .name = "svc_caller", .priority = rtos.config.prio_normal });
    _ = try k.start();

    const Port = rtos.Armv8mPort(test_cfg);
    var frame = rtos.tcb.HardwareFrame{
        .r0 = @backingInt(rtos.grant.SyscallKind.queue_send),
        .r1 = @intCast(qid),
        .r2 = 0,
        .r3 = 0,
        .r12 = 0,
        .lr = 0,
        .pc = 0,
        .xpsr = rtos.tcb.initial_xpsr,
    };
    Port.svc_callback.?(@backingInt(rtos.arch_armv8m.SvcNumber.module_syscall), &frame);
    try std.testing.expectEqual(@as(i32, -3), @as(i32, @bitCast(frame.r0)));

    frame.r0 = @backingInt(rtos.grant.SyscallKind.queue_recv);
    Port.svc_callback.?(@backingInt(rtos.arch_armv8m.SvcNumber.module_syscall), &frame);
    try std.testing.expectEqual(@as(i32, -3), @as(i32, @bitCast(frame.r0)));
}

const rtos = @import("root.zig");

const test_cfg = rtos.KernelConfig{
    .max_threads = 16,
    .max_timers = 8,
    .timer_wheel_slots = 16,
    .max_mutexes = 8,
    .max_mpu_regions = 8,
    .max_grants_per_module = 4,
    .max_modules = 4,
    .tick_hz = 1000,
};

const TestKernel = rtos.Kernel(test_cfg);
const TestMgr = rtos.ModuleManager(test_cfg);
const TestFwOs = rtos.FwOsRuntime(test_cfg);

var fault_mid: rtos.config.ModuleId = rtos.config.kernel_module_id;
var fault_count: u32 = 0;

fn onFault(mid: rtos.config.ModuleId, _: rtos.ThreadId, _: *const rtos.module_loader.FaultInfo) void {
    fault_mid = mid;
    fault_count += 1;
}
