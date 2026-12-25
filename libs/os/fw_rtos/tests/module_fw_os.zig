//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `module` in-place loading, module fault isolation, and
//! `fw_os_rtos` mappings & lifecycle (`RA8FW-1621`).

const std = @import("std");
const rtos = @import("fw_rtos");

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

var g_fault_mid: rtos.config.ModuleId = rtos.config.kernel_module_id;
var g_fault_count: u32 = 0;

fn onFault(mid: rtos.config.ModuleId, _: rtos.ThreadId, _: *const rtos.module_loader.FaultInfo) void {
    g_fault_mid = mid;
    g_fault_count += 1;
}

test "module packImage and loadModuleInPlace executes entry_addr and handles module faults" {
    var k = TestKernel.init();
    var mgr = TestMgr.init(&k, null);
    mgr.fault_callback = &onFault;
    g_fault_count = 0;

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
    try std.testing.expectEqual(@as(u32, 1), g_fault_count);
    try std.testing.expectEqual(mid, g_fault_mid);
    try std.testing.expectEqual(rtos.tcb.ThreadState.terminated, (try k.tcbConst(tid)).state);
    try std.testing.expectEqual(@as(?rtos.ThreadId, mgr_tid), k.currentThread());

    // Privileged kernel fault is NOT swallowed as a module fault.
    try std.testing.expect(!mgr.handleMemoryFault(mgr_tid, &info));
}

test "fw_os_rtos mappings and runtime lifecycle satisfy fw_os contract" {
    try std.testing.expectEqual(@as(u32, 0), rtos.fw_os_rtos.ticksForMs(0, 1000));
    try std.testing.expectEqual(@as(u32, 1), rtos.fw_os_rtos.ticksForMs(5, 100));
    try std.testing.expectEqual(rtos.fw_os_rtos.k_fw_os_wait_forever, rtos.fw_os_rtos.ticksForMs(std.math.maxInt(u32), 1000));
    try std.testing.expectEqual(@as(u32, 250), rtos.fw_os_rtos.msForTicks(25, 100));

    try std.testing.expectEqual(rtos.config.prio_idle, rtos.fw_os_rtos.priorityForBand(0));
    try std.testing.expectEqual(rtos.config.prio_low, rtos.fw_os_rtos.priorityForBand(1));
    try std.testing.expectEqual(rtos.config.prio_normal, rtos.fw_os_rtos.priorityForBand(2));
    try std.testing.expectEqual(rtos.config.prio_high, rtos.fw_os_rtos.priorityForBand(3));

    try std.testing.expectEqual(rtos.fw_os_rtos.k_ra8_err_would_block, rtos.fw_os_rtos.errForRtos(error.WouldBlock, false));
    try std.testing.expectEqual(rtos.fw_os_rtos.k_ra8_err_timeout, rtos.fw_os_rtos.errForRtos(error.WouldBlock, true));

    var k = TestKernel.init();
    TestFwOs.bind(&k);
    _ = try k.createThread(.{ .name = "boot", .priority = rtos.config.prio_high });
    _ = try k.start();

    var mtx = rtos.fw_os_rtos.MutexStorage{};
    try std.testing.expectEqual(rtos.fw_os_rtos.k_ra8_ok, TestFwOs.mutexInit(&mtx, false));
    try std.testing.expectEqual(rtos.fw_os_rtos.k_ra8_ok, TestFwOs.mutexLock(&mtx, 0));
    try std.testing.expectEqual(rtos.fw_os_rtos.k_ra8_err_busy, TestFwOs.mutexDeinit(&mtx));
    try std.testing.expectEqual(rtos.fw_os_rtos.k_ra8_ok, TestFwOs.mutexUnlock(&mtx));
    try std.testing.expectEqual(rtos.fw_os_rtos.k_ra8_ok, TestFwOs.mutexDeinit(&mtx));

    var sem = rtos.fw_os_rtos.SemStorage{};
    try std.testing.expectEqual(rtos.fw_os_rtos.k_ra8_ok, TestFwOs.semInit(&sem, 1));
    try std.testing.expectEqual(rtos.fw_os_rtos.k_ra8_ok, TestFwOs.semTake(&sem, 0));
    try std.testing.expectEqual(rtos.fw_os_rtos.k_ra8_err_would_block, TestFwOs.semTake(&sem, 0));
    try std.testing.expectEqual(rtos.fw_os_rtos.k_ra8_ok, TestFwOs.semGive(&sem));
    try std.testing.expectEqual(rtos.fw_os_rtos.k_ra8_ok, TestFwOs.semDeinit(&sem));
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
