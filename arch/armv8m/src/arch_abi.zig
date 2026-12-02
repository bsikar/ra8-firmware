//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI implementation of the `arch/arch.h` MUST contract for Armv8-M.
//!
//! Every ungated MUST symbol in `arch/arch.h` is exported here:
//!   - Core bring-up and idle: `arch_runtime_init`, `arch_cpu_early_init`,
//!     `arch_cpu_idle`, `arch_fault_report`
//!   - CPU-side interrupt controller (NVIC + PRIMASK): `arch_irq_*`
//!   - Memory/instruction barriers: `arch_barrier_*`
//!   - Monotonic timebase (SysTick + DWT CYCCNT): `arch_timebase_*`
//!   - Native 32-bit atomics: `arch_atomic_*`
//!
//! Optional capability-gated blocks (`ARCH_HAS_RTOS_CONTEXT`,
//! `ARCH_HAS_MEM_PROTECT`, `ARCH_HAS_CACHE`, `ARCH_HAS_TRUSTZONE_M`) remain
//! tracked by `arch/core/*/caps.h` MIGRATION notes until their respective
//! slices move here.

const builtin = @import("builtin");

const classify = @import("fault_classify");
const nvic = @import("nvic");
const scb = @import("fault_scb");
const systick_regs = @import("systick_regs");
const systick_reload = @import("systick_reload");

const on_target = builtin.target.os.tag == .freestanding and builtin.cpu.arch == .thumb;

/// Arm v8-M ARM B3.2.20 "CPACR" (Coprocessor Access Control Register).
const cpacr_addr: usize = 0xE000_ED88;
/// Full access to CP10 and CP11 (FPU / MVE).
const cpacr_cp10_cp11_full: u32 = (0x3 << 20) | (0x3 << 22);

/// Most recent clock rate passed to `arch_timebase_configure`, in Hz.
/// Defaults to 1 Hz on host if queried before configure so `arch_timebase_hz`
/// never returns 0 (the `arch/arch.h` postcondition).
var g_timebase_hz: u32 = 1;

/// Host-only simulated PRIMASK bit for `arch_irq_lock` / `arch_irq_unlock`.
var g_host_primask: u32 = 0;

/// Host-only cell used to issue a sequentially consistent memory barrier.
var g_host_barrier: u32 = 0;

pub export fn arch_runtime_init() callconv(.c) void {
    // On RA8D2/RA8P1 the board Reset_Handler performs .data copy and .bss zero
    // before SystemInit; this entry point is the portable hook for backends
    // that delegate C-runtime init through arch.h.
}

pub export fn arch_cpu_early_init() callconv(.c) void {
    if (comptime on_target) {
        // Arm v8-M ARM B3.2.20 "CPACR": enable CP10/CP11 full access.
        const cpacr: *volatile u32 = @ptrFromInt(cpacr_addr);
        cpacr.* |= cpacr_cp10_cp11_full;
        asm volatile ("dsb sy" ::: .{ .memory = true });
        asm volatile ("isb" ::: .{ .memory = true });
    }
}

pub export fn arch_cpu_idle() callconv(.c) void {
    if (comptime on_target) {
        asm volatile ("wfi" ::: .{ .memory = true });
    }
}

pub export fn arch_fault_report(info: ?*classify.Info) callconv(.c) void {
    const slot = info orelse return;
    const fs = scb.readFaultStatus();
    slot.* = classify.fromScb(fs, 0);
}

pub export fn arch_irq_priority_bits() callconv(.c) u8 {
    return nvic.limits.priority_bits;
}

pub export fn arch_irq_enable(irq: u32) callconv(.c) void {
    nvic.enable(irq);
}

pub export fn arch_irq_disable(irq: u32) callconv(.c) void {
    nvic.disable(irq);
}

pub export fn arch_irq_set_priority(irq: u32, priority: u32) callconv(.c) void {
    nvic.setPriority(irq, priority);
}

pub export fn arch_irq_set_pending(irq: u32) callconv(.c) void {
    nvic.setPending(irq);
}

pub export fn arch_irq_is_active(irq: u32) callconv(.c) bool {
    return nvic.isActive(irq);
}

pub export fn arch_irq_lock() callconv(.c) u32 {
    if (comptime on_target) {
        const prev = asm volatile ("mrs %[out], primask"
            : [out] "=r" (-> u32),
        );
        asm volatile ("cpsid i" ::: .{ .memory = true });
        return prev;
    }
    const prev = g_host_primask;
    g_host_primask = 1;
    return prev;
}

pub export fn arch_irq_unlock(key: u32) callconv(.c) void {
    if (comptime on_target) {
        asm volatile ("msr primask, %[in]"
            :
            : [in] "r" (key),
            : .{ .memory = true }
        );
        return;
    }
    g_host_primask = key;
}

pub export fn arch_barrier_data_sync() callconv(.c) void {
    if (comptime on_target) {
        asm volatile ("dsb sy" ::: .{ .memory = true });
    } else {
        _ = @atomicRmw(u32, &g_host_barrier, .Add, 0, .seq_cst);
    }
}

pub export fn arch_barrier_mem() callconv(.c) void {
    if (comptime on_target) {
        asm volatile ("dmb sy" ::: .{ .memory = true });
    } else {
        _ = @atomicRmw(u32, &g_host_barrier, .Add, 0, .seq_cst);
    }
}

pub export fn arch_barrier_inst_sync() callconv(.c) void {
    if (comptime on_target) {
        asm volatile ("isb" ::: .{ .memory = true });
    } else {
        _ = @atomicRmw(u32, &g_host_barrier, .Add, 0, .seq_cst);
    }
}

pub export fn arch_timebase_configure(source_hz: u32, tick_hz: u32) callconv(.c) u32 {
    const reload = systick_reload.reloadFor(source_hz, tick_hz) catch return 0;

    // Arm v8-M ARM B3.3.3..B3.3.5: stop counter, load RVR, clear CVR, start
    // on processor clock with TICKINT enabled.
    systick_regs.write(systick_regs.addr.syst_csr, 0);
    systick_regs.write(systick_regs.addr.syst_rvr, reload);
    systick_regs.write(systick_regs.addr.syst_cvr, 0);
    systick_regs.write(
        systick_regs.addr.syst_csr,
        systick_regs.bits.csr_enable | systick_regs.bits.csr_tickint | systick_regs.bits.csr_clksource,
    );

    // Enable DWT cycle counter for monotonic arch_timebase_now().
    scb.traceEnable();
    systick_regs.setBits(systick_regs.addr.dwt_ctrl, systick_regs.bits.dwt_cyccntena);

    g_timebase_hz = source_hz;
    return source_hz / (reload + 1);
}

pub export fn arch_timebase_now() callconv(.c) u32 {
    return systick_regs.read(systick_regs.addr.dwt_cyccnt);
}

pub export fn arch_timebase_hz() callconv(.c) u32 {
    return g_timebase_hz;
}

pub export fn arch_atomic_cas(target: ?*volatile u32, expected: u32, desired: u32) callconv(.c) bool {
    const ptr = target orelse return false;
    return @cmpxchgStrong(u32, @volatileCast(ptr), expected, desired, .seq_cst, .seq_cst) == null;
}

pub export fn arch_atomic_add(target: ?*volatile u32, delta: u32) callconv(.c) u32 {
    const ptr = target orelse return 0;
    return @atomicRmw(u32, @volatileCast(ptr), .Add, delta, .seq_cst);
}

pub export fn arch_atomic_load(target: ?*const volatile u32) callconv(.c) u32 {
    const ptr = target orelse return 0;
    return @atomicLoad(u32, @volatileCast(ptr), .seq_cst);
}

pub export fn arch_atomic_store(target: ?*volatile u32, value: u32) callconv(.c) void {
    const ptr = target orelse return;
    @atomicStore(u32, @volatileCast(ptr), value, .seq_cst);
}
