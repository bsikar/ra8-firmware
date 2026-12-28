//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! MPU-isolated user-module fault containment torture suite:
//! - Armv8-M `PSPLIM` stack overflow & underflow quarantine
//! - Illegal MMIO / SCB / Secure / peer-module / W^X / XN fault trapping
//! - Module crash while holding a kernel mutex (deadlock-free release)
//! - 10,000-iteration deterministic SVC syscall fuzzer (`RA8FW-1752`).

const std = @import("std");
const rtos = @import("fw_rtos");
const mpu = rtos.mpu;
const tz = rtos.tz;
const grant = rtos.grant;
const loader = rtos.module_loader;
const fc = rtos.fault_contain;

const test_cfg = rtos.KernelConfig{
    .max_threads = 16,
    .max_timers = 8,
    .timer_wheel_slots = 16,
    .max_mutexes = 8,
    .max_modules = 4,
    .max_grants_per_module = 4,
};

const TestKernel = rtos.Kernel(test_cfg);
const TestMutex = rtos.Mutex(test_cfg);
const TestMgr = rtos.ModuleManager(test_cfg);
const TestContain = rtos.FaultContainment(test_cfg);

fn buildModuleImg(buf: []u8, caps: grant.Capabilities, prio: u8) []const u8 {
    var hdr = loader.ModuleHeader{
        .code_size = 32,
        .data_size = 32,
        .bss_size = 0,
        .stack_size = 512,
        .entry_offset = 0,
        .reloc_count = 0,
        .requested_caps = @bitCast(caps),
        .priority = prio,
    };
    const payload_off = @sizeOf(loader.ModuleHeader);
    @memset(buf[payload_off .. payload_off + 64], 0xA5);
    hdr.payload_crc32 = std.hash.Crc32.hash(buf[payload_off .. payload_off + 64]);
    @memcpy(buf[0..payload_off], std.mem.asBytes(&hdr));
    return buf[0 .. payload_off + 64];
}

test "stack overflow and underflow quarantine offending module while sibling survives" {
    var k = TestKernel.init();
    var mgr = TestMgr.init(&k, tz.TzBoundary.ekRa8d2Canonical());
    var contain = TestContain.init();

    const kernel_tid = try k.createThread(.{ .name = "kernel_svc", .priority = 20 });

    var img_buf: [256]u8 = undefined;
    const img = buildModuleImg(&img_buf, grant.Capabilities.all_standard, 10);
    var arena_a: [2048]u8 align(32) = undefined;
    var arena_b: [2048]u8 align(32) = undefined;

    const mid_a = try mgr.loadModule(img, &arena_a, 0x3214_0000, grant.Capabilities.all_standard, true);
    const mid_b = try mgr.loadModule(img, &arena_b, 0x3214_2000, grant.Capabilities.all_standard, true);

    const tid_a = mgr.modules[mid_a].entry_thread;
    const tid_b = mgr.modules[mid_b].entry_thread;
    _ = try k.start();

    // Valid SP inside module A's stack passes.
    const stack_a_base = mgr.modules[mid_a].stack_base;
    const stack_a_size = mgr.modules[mid_a].stack_size;
    const ok_rep = contain.enforceModuleStack(&mgr, tid_a, 64, stack_a_base + stack_a_size - 16);
    try std.testing.expectEqual(fc.FaultKind.none, ok_rep.kind);
    try std.testing.expect(mgr.modules[mid_a].active);

    // Module A overflows PSPLIM guard band -> quarantined immediately.
    const ovf_rep = contain.enforceModuleStack(&mgr, tid_a, 64, stack_a_base + 32);
    try std.testing.expectEqual(fc.FaultKind.usage_fault_stkof, ovf_rep.kind);
    try std.testing.expect(ovf_rep.contained);
    try std.testing.expect(!mgr.modules[mid_a].active);
    try std.testing.expectEqual(@as(u64, 1), contain.stack_overflow_faults);
    try std.testing.expectEqual(@as(u64, 1), contain.quarantined_modules);

    // Sibling module B and kernel thread remain healthy and runnable.
    try std.testing.expect(mgr.modules[mid_b].active);
    try std.testing.expectEqual(@as(i32, 0), mgr.dispatchSyscall(tid_b, .ticks, 0, 0, 0).status);
    try std.testing.expect((try k.tcbConst(kernel_tid)).state != .terminated);

    // Module B underflows past stack top -> also cleanly quarantined; kernel thread runs.
    const stack_b_top = mgr.modules[mid_b].stack_base + mgr.modules[mid_b].stack_size;
    const udf_rep = contain.enforceModuleStack(&mgr, tid_b, 64, stack_b_top + 4);
    try std.testing.expectEqual(fc.FaultKind.usage_fault_stkof, udf_rep.kind);
    try std.testing.expect(udf_rep.contained);
    try std.testing.expect(!mgr.modules[mid_b].active);
    try std.testing.expectEqual(@as(?rtos.ThreadId, kernel_tid), k.currentThread());

    // Quarantined module slot recycles cleanly.
    const mid_re = try mgr.loadModule(img, &arena_a, 0x3214_0000, grant.Capabilities.all_standard, false);
    try std.testing.expect(mgr.modules[mid_re].active);
    try mgr.unloadModule(mid_re);
}

test "illegal MMIO, SCB, Secure, shared-SRAM, W^X, XN, and peer-module accesses trapped" {
    var k = TestKernel.init();
    var mgr = TestMgr.init(&k, tz.TzBoundary.ekRa8d2Canonical());
    var contain = TestContain.init();

    var img_buf: [256]u8 = undefined;
    const img = buildModuleImg(&img_buf, grant.Capabilities.all_standard, 10);
    var arena_peer: [2048]u8 align(32) = undefined;
    const mid_peer = try mgr.loadModule(img, &arena_peer, 0x3215_0000, grant.Capabilities.all_standard, false);
    const peer_data = mgr.modules[mid_peer].data_base;

    const Attack = struct {
        addr: u32,
        size: u32,
        access: fc.AccessKind,
        expected: fc.FaultKind,
    };

    const attacks = [_]Attack{
        // SCB / MPU / NVIC PPB registers.
        .{ .addr = 0xE000_ED00, .size = 4, .access = .read, .expected = .bus_fault_mmio },
        .{ .addr = 0xE000_ED94, .size = 4, .access = .write, .expected = .bus_fault_mmio },
        // Secure peripheral MMIO & Secure kernel SRAM (bit 28 clear).
        .{ .addr = 0x4000_0000, .size = 4, .access = .write, .expected = .tz_secure_fault },
        .{ .addr = 0x2200_0000, .size = 4, .access = .read, .expected = .tz_secure_fault },
        // EK-RA8D2 M85<->M33 shared SRAM mailbox (Secure alias).
        .{ .addr = 0x2210_0000, .size = 4, .access = .write, .expected = .tz_secure_fault },
        // Ungranted NS peripheral MMIO.
        .{ .addr = 0x5000_1000, .size = 4, .access = .write, .expected = .bus_fault_mmio },
        // Peer module's private NS RAM.
        .{ .addr = peer_data, .size = 4, .access = .read, .expected = .mem_manage_dac },
        .{ .addr = peer_data, .size = 4, .access = .write, .expected = .mem_manage_dac },
        // W^X: write to own RX code region.
        .{ .addr = 0x3214_0000, .size = 4, .access = .write, .expected = .mem_manage_dac },
        // XN: execute from own RW data region.
        .{ .addr = 0x3214_0020, .size = 4, .access = .execute, .expected = .mem_manage_iac },
        // Address-space wraparound.
        .{ .addr = 0xFFFF_FFF8, .size = 16, .access = .read, .expected = .mem_manage_dac },
    };

    _ = try k.start();

    var arena_att: [2048]u8 align(32) = undefined;
    for (attacks) |atk| {
        const mid = try mgr.loadModule(img, &arena_att, 0x3214_0000, grant.Capabilities.all_standard, true);
        const tid = mgr.modules[mid].entry_thread;
        const mod = &mgr.modules[mid];

        // Sanity: legitimate own code execute & data RW succeed before attack.
        try std.testing.expectEqual(
            fc.FaultKind.none,
            contain.enforceModuleAccess(&mgr, tid, mod.code_base, 4, .execute).kind,
        );
        try std.testing.expectEqual(
            fc.FaultKind.none,
            contain.enforceModuleAccess(&mgr, tid, mod.data_base, 4, .write).kind,
        );

        const rep = contain.enforceModuleAccess(&mgr, tid, atk.addr, atk.size, atk.access);
        try std.testing.expectEqual(atk.expected, rep.kind);
        try std.testing.expect(rep.contained);
        try std.testing.expect(!mgr.modules[mid].active);
        // Peer module remains completely untouched across every fault.
        try std.testing.expect(mgr.modules[mid_peer].active);
    }

    try std.testing.expectEqual(@as(u64, attacks.len), contain.quarantined_modules);
    try mgr.unloadModule(mid_peer);
}

test "module faulting while holding kernel mutex releases lock and unblocks kernel waiter" {
    var k = TestKernel.init();
    var m = try TestMutex.init(&k, false);
    var mgr = TestMgr.init(&k, tz.TzBoundary.ekRa8d2Canonical());
    var contain = TestContain.init();

    const kernel_waiter = try k.createThread(.{ .name = "k_wait", .priority = 6, .auto_start = false });

    var img_buf: [256]u8 = undefined;
    const img = buildModuleImg(&img_buf, grant.Capabilities.all_standard, 12);
    var arena: [2048]u8 align(32) = undefined;
    const mid = try mgr.loadModule(img, &arena, 0x3214_0000, grant.Capabilities.all_standard, true);
    const mod_tid = mgr.modules[mid].entry_thread;

    try std.testing.expectEqual(mod_tid, try k.start());
    // Module thread acquires kernel mutex, then kernel waiter blocks on it (PI boosts mod_tid to 6).
    try m.lock(rtos.config.wait_forever);
    try k.resumeThread(kernel_waiter);
    try m.lock(rtos.config.wait_forever);
    try std.testing.expectEqual(@as(?rtos.ThreadId, mod_tid), k.currentThread());
    try std.testing.expectEqual(@as(?rtos.ThreadId, mod_tid), m.owner());

    // Module attempts illegal SCB write -> quarantined, mutex released automatically -> kernel_waiter runs!
    const rep = contain.enforceModuleAccess(&mgr, mod_tid, 0xE000_ED04, 4, .write);
    try std.testing.expectEqual(fc.FaultKind.bus_fault_mmio, rep.kind);
    try std.testing.expect(rep.contained);
    try std.testing.expectEqual(@as(?rtos.ThreadId, kernel_waiter), k.currentThread());
    try std.testing.expectEqual(@as(?rtos.ThreadId, kernel_waiter), m.owner());
    try m.unlock();
}

test "10,000-iteration deterministic SVC syscall fuzzer never panics or leaks access" {
    var prng = std.Random.DefaultPrng.init(0xF00D_1752_CAFE_BABE);
    const rng = prng.random();

    var k = TestKernel.init();
    var mgr = TestMgr.init(&k, tz.TzBoundary.ekRa8d2Canonical());

    var img_buf: [256]u8 = undefined;
    // Restricted module: only sys_queue + tz_nsc_call (NO sys_thread, NO sys_sync, NO sys_timer).
    const caps = grant.Capabilities{
        .sys_queue = true,
        .tz_nsc_call = true,
    };
    const img = buildModuleImg(&img_buf, caps, 10);
    var arena_a: [2048]u8 align(32) = undefined;
    var arena_b: [2048]u8 align(32) = undefined;

    const mid_a = try mgr.loadModule(img, &arena_a, 0x3214_0000, caps, true);
    const mid_b = try mgr.loadModule(img, &arena_b, 0x3215_0000, grant.Capabilities.all_standard, false);
    const tid_a = mgr.modules[mid_a].entry_thread;
    const mod_a = &mgr.modules[mid_a];
    const mod_b = &mgr.modules[mid_b];
    _ = try k.start();

    const kinds = [_]grant.SyscallKind{
        .yield,       .sleep,        .mutex_lock, .mutex_unlock,
        .sem_acquire, .sem_release,  .queue_send, .queue_recv,
        .timer_start, .nsc_gateway,  .ticks,      .app_request,
        .queue_info,  .queue_create,
    };

    const interesting_addrs = [_]u32{
        0x0000_0000,
        0x1000_0081, // valid NSC Thumb veneer
        0x1000_0080, // non-Thumb NSC
        0x2200_0000, // Secure kernel SRAM
        0x2210_0000, // shared SRAM
        0x4000_0000, // Secure peripheral
        0x5000_0000, // NS peripheral
        0xE000_ED00, // SCB
        0xFFFF_FFF0, // wraparound
        mod_a.code_base,
        mod_a.data_base,
        mod_a.data_base - 1,
        mod_a.data_base + mod_a.data_size,
        mod_b.data_base,
        mod_b.stack_base,
    };

    var allowed_count: u64 = 0;
    var denied_count: u64 = 0;

    for (0..10_000) |_| {
        const kind = kinds[rng.intRangeLessThan(usize, 0, kinds.len)];
        const addr = if (rng.boolean())
            interesting_addrs[rng.intRangeLessThan(usize, 0, interesting_addrs.len)]
        else
            rng.int(u32);
        const len: u32 = switch (rng.intRangeLessThan(u8, 0, 5)) {
            0 => 0,
            1 => 4,
            2 => 32,
            3 => 0xFFFF_FFFF,
            else => rng.intRangeAtMost(u32, 1, 256),
        };
        const arg0: u32 = if (kind == .nsc_gateway) addr else rng.int(u32);
        const caller: rtos.ThreadId = if (rng.intRangeLessThan(u8, 0, 20) == 0)
            @intCast(rng.intRangeLessThan(u8, 10, 16)) // invalid/unused TID
        else
            tid_a;

        const res = mgr.dispatchSyscall(caller, kind, arg0, addr, len);

        if (caller != tid_a) {
            try std.testing.expect(res.status < 0);
            denied_count += 1;
            continue;
        }

        // Capabilities we did NOT grant MUST always fail!
        if (kind == .yield or kind == .sleep or kind == .ticks or
            kind == .mutex_lock or kind == .mutex_unlock or
            kind == .sem_acquire or kind == .sem_release or
            kind == .timer_start)
        {
            try std.testing.expect(res.status < 0);
        }

        // Confused-deputy pointers into peer module, kernel Secure SRAM, or wraparound MUST always fail!
        if (((kind == .queue_send or kind == .queue_recv) and len > 0) or kind == .queue_info) {
            if (addr == 0x2200_0000 or addr == 0x2210_0000 or addr == mod_b.data_base or
                addr == mod_b.stack_base or addr == 0xFFFF_FFF0)
            {
                try std.testing.expect(res.status < 0);
            }
            // Write into RX code region MUST fail!
            if ((kind == .queue_recv or kind == .queue_info) and addr == mod_a.code_base) {
                try std.testing.expect(res.status < 0);
            }
        }

        if (res.status >= 0) {
            allowed_count += 1;
        } else {
            denied_count += 1;
        }
    }

    try std.testing.expect(allowed_count > 100);
    try std.testing.expect(denied_count > 5_000);
    try std.testing.expectEqual(@as(u64, 10_000), mgr.syscall_count);
    try std.testing.expect(mgr.modules[mid_a].active);
    try std.testing.expect(mgr.modules[mid_b].active);
}
