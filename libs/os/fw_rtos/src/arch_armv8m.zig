//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Armv8-M (Cortex-M85 & Cortex-M33) hardware context switch, `PendSV`/`SVC`/
//! `SysTick` inline assembly handlers, `PSP`+`PSPLIM` hardware stack bounds,
//! FPU lazy stacking, and PMSAv8 MPU context switching (`RA8FW-1619`/`RA8FW-1620`).
//!
//! Retires legacy `.S` assembly files completely: all low-level exception
//! entries live in pure Zig `asm volatile` gated on `is_armv8m_target`.

const std = @import("std");
const builtin = @import("builtin");
const cfg_mod = @import("config.zig");
const tcb_mod = @import("tcb.zig");
const timer_mod = @import("timer.zig");
const sched_mod = @import("scheduler.zig");
const mpu = @import("mpu.zig");
const hooks = @import("hooks.zig");

/// True when compiling for freestanding Armv8-M Thumb (Cortex-M85 / Cortex-M33).
pub const is_armv8m_target: bool = cfg_mod.is_armv8m_target;

/// True when the Armv8-M target exposes hardware FP registers (`s0`-`s31`).
pub const has_fpu: bool = is_armv8m_target and
    std.Target.arm.featureSetHas(builtin.cpu.features, .fpregs);

/// System Control Space / NVIC / SCB / FPU register addresses.
pub const scs = struct {
    pub const syst_csr: usize = 0xE000_E010;
    pub const syst_rvr: usize = 0xE000_E014;
    pub const syst_cvr: usize = 0xE000_E018;

    pub const icsr: usize = 0xE000_ED04;
    pub const shpr2: usize = 0xE000_ED1C;
    pub const shpr3: usize = 0xE000_ED20;
    pub const shcsr: usize = 0xE000_ED24;
    pub const fpccr: usize = 0xE000_EF34;

    /// ICSR.PENDSVSET (bit 28).
    pub const icsr_pendsvset: u32 = 1 << 28;
    /// SHCSR MemManage (16) | BusFault (17) | UsageFault (18) enable.
    pub const shcsr_fault_enables: u32 = 0x0007_0000;
    /// FPCCR.ASPEN (bit 31) | FPCCR.LSPEN (bit 30): automatic lazy FP stacking.
    pub const fpccr_lazy_stack: u32 = (1 << 31) | (1 << 30);

    /// SYST_CSR: ENABLE | TICKINT | CLKSOURCE (processor clock).
    pub const syst_csr_run: u32 = 0x0000_0007;

    /// System handler priorities matching RA8 ThreadX port conventions:
    /// SVC (slot 11 in SHPR2[31:24]) = 0xE0 (above PendSV, below SysTick),
    /// PendSV (slot 14 in SHPR3[23:16]) = 0xFF (lowest possible),
    /// SysTick (slot 15 in SHPR3[31:24]) = 0x40.
    pub const shpr2_svc_prio: u32 = 0xE000_0000;
    pub const shpr3_systick_pendsv_prio: u32 = 0x40FF_0000;
};

/// Architectural `SVC` immediate numbers recognized by `SVC_Handler`.
pub const SvcNumber = enum(u8) {
    start_first_thread = 0,
    yield = 1,
    module_syscall = 2,
    return_unprivileged = 3,
};

/// Pure helper: compute the Thread-mode `CONTROL` register word (`SPSEL=1` PSP,
/// `nPRIV` from privilege, `FPCA=0`).
pub fn computeControlWord(priv: tcb_mod.Privilege) u32 {
    return 0x0000_0002 | @backingInt(priv);
}

/// Pure helper: extract the 8-bit `SVC #imm` number from a 16-bit Thumb
/// `SVC` instruction encoding (`0xDFxx`).
pub fn decodeSvcImmediate(thumb_insn: u16) ?u8 {
    if ((thumb_insn & 0xFF00) != 0xDF00) return null;
    return @truncate(thumb_insn & 0x00FF);
}

inline fn mmioRead(addr: usize) u32 {
    return @as(*volatile u32, @ptrFromInt(addr)).*;
}

inline fn mmioWrite(addr: usize, val: u32) void {
    @as(*volatile u32, @ptrFromInt(addr)).* = val;
}

/// Data & instruction synchronization barriers.
pub inline fn dsbIsb() void {
    if (comptime is_armv8m_target) {
        asm volatile ("dsb sy\nisb" ::: .{ .memory = true });
    }
}

/// Trigger `PendSV` via `SCB.ICSR.PENDSVSET`.
pub fn pendContextSwitch() void {
    if (comptime is_armv8m_target) {
        mmioWrite(scs.icsr, scs.icsr_pendsvset);
        dsbIsb();
    }
}

/// Save `PRIMASK` and disable interrupts; returns previous `PRIMASK`.
pub fn enterCritical() u32 {
    return cfg_mod.enterCritical();
}

/// Restore `PRIMASK` returned by `enterCritical()`.
pub fn exitCritical(saved_primask: u32) void {
    cfg_mod.exitCritical(saved_primask);
}

/// Program SysTick reload from live `cpuclk_hz` and `tick_hz`, enable lazy FPU
/// stacking (`FPCCR.ASPEN | LSPEN`), and set `SHPR2`/`SHPR3` priorities.
const initLowLevelCore = initLowLevel;

pub fn initLowLevel(cpuclk_hz: u32, tick_hz: u32) cfg_mod.RtosError!void {
    const reload = try timer_mod.systickReloadFor(cpuclk_hz, tick_hz);
    if (comptime is_armv8m_target) {
        mmioWrite(scs.shpr2, scs.shpr2_svc_prio);
        mmioWrite(scs.shpr3, scs.shpr3_systick_pendsv_prio);
        mmioWrite(scs.shcsr, mmioRead(scs.shcsr) | scs.shcsr_fault_enables);
        if (comptime has_fpu) {
            mmioWrite(scs.fpccr, mmioRead(scs.fpccr) | scs.fpccr_lazy_stack);
        }

        mmioWrite(scs.syst_rvr, reload);
        mmioWrite(scs.syst_cvr, 0);
        mmioWrite(scs.syst_csr, scs.syst_csr_run);
        dsbIsb();
    }
}

/// Snapshot the board's existing MPU regions 0..7 + `MPU_CTRL` once before any
/// module thread overwrites them (`RA8FW-481` board-map preservation).
pub fn snapshotBoardMpu(board_map: *mpu.BoardMpuMap) void {
    if (board_map.captured != 0) return;
    if (comptime is_armv8m_target) {
        board_map.ctrl = mmioRead(mpu.regs.mpu_ctrl);
        var i: u32 = 0;
        while (i < 8) : (i += 1) {
            mmioWrite(mpu.regs.mpu_rnr, i);
            board_map.regions[i] = .{
                .rbar = mmioRead(mpu.regs.mpu_rbar),
                .rlar = mmioRead(mpu.regs.mpu_rlar),
            };
        }
    }
    board_map.captured = 1;
}

/// Load a pre-validated PMSAv8 region table (for a module thread) or restore
/// the board's kernel MPU map (when `table_ptr == 0`).
pub fn switchMpuForContext(ctx: *const tcb_mod.ArchContext, board_map: *mpu.BoardMpuMap) void {
    snapshotBoardMpu(board_map);
    if (comptime !is_armv8m_target) return;

    // Disable MPU during atomic region reprogramming.
    mmioWrite(mpu.regs.mpu_ctrl, 0);
    dsbIsb();

    if (ctx.mpu_table_ptr == 0 or ctx.mpu_region_count == 0) {
        // Restore kernel / board MPU map verbatim.
        var i: u32 = 0;
        while (i < 8) : (i += 1) {
            mmioWrite(mpu.regs.mpu_rnr, i);
            mmioWrite(mpu.regs.mpu_rbar, board_map.regions[i].rbar);
            mmioWrite(mpu.regs.mpu_rlar, board_map.regions[i].rlar);
        }
        mmioWrite(mpu.regs.mpu_ctrl, board_map.ctrl);
    } else {
        const regions: [*]const mpu.EncodedRegion = @ptrFromInt(ctx.mpu_table_ptr);
        const count: u32 = @min(ctx.mpu_region_count, 8);
        var i: u32 = 0;
        while (i < 8) : (i += 1) {
            mmioWrite(mpu.regs.mpu_rnr, i);
            if (i < count) {
                mmioWrite(mpu.regs.mpu_rbar, regions[i].rbar);
                mmioWrite(mpu.regs.mpu_rlar, regions[i].rlar);
            } else {
                mmioWrite(mpu.regs.mpu_rbar, 0);
                mmioWrite(mpu.regs.mpu_rlar, 0);
            }
        }
        // Enable MPU with PRIVDEFENA=1 (privileged kernel still sees background map,
        // unprivileged module sees strictly its granted regions).
        mmioWrite(mpu.regs.mpu_ctrl, mpu.buildCtrl(true, true, false));
    }
    dsbIsb();
}

/// Bind a concrete `Kernel(cfg)` to the Armv8-M vector handlers (`PendSV`,
/// `SVC`, `SysTick`) and export the naked inline-assembly entry points on
/// freestanding Cortex-M85 / Cortex-M33 builds.
pub fn Armv8mPort(comptime cfg: cfg_mod.KernelConfig) type {
    const KernelType = sched_mod.Kernel(cfg);
    return struct {
        pub var active_kernel: ?*KernelType = null;
        pub var board_mpu_map: mpu.BoardMpuMap = .{};
        pub var svc_callback: ?*const fn (svc_num: u8, frame: *tcb_mod.HardwareFrame) void = null;

        /// Program SysTick reload and Armv8-M exception priorities for this port.
        pub fn initLowLevel(cpuclk_hz: u32, tick_hz: u32) cfg_mod.RtosError!void {
            return initLowLevelCore(cpuclk_hz, tick_hz);
        }

        /// Attach `kernel` as the active hardware scheduler target.
        pub fn bind(kernel: *KernelType) void {
            active_kernel = kernel;
            kernel.pend_switch_hook = &pendContextSwitch;
        }

        /// Called from `PendSV_Handler` on MSP: saves outgoing PSP, selects next
        /// thread, switches PMSAv8 MPU map, and returns incoming `ArchContext`.
        pub var fault_handler: ?*const fn (frame: *tcb_mod.HardwareFrame, cfsr: u32, mmfar: u32, bfar: u32, shcsr: u32) bool = null;
        pub var switch_notify_hook: ?*const fn (new_tid: cfg_mod.ThreadId) void = null;
        /// Optional host-test hook invoked when `faultDispatch` clears faulting `PSP`/`PSPLIM`.
        pub var fault_psp_reset_hook: ?*const fn () void = null;

        pub fn pendsvSelect(outgoing_psp: usize, entry_lr: u32) callconv(.c) *const tcb_mod.ArchContext {
            const k = active_kernel orelse unreachable;
            if (outgoing_psp != 0 and k.current_tid != cfg_mod.invalid_tid and k.tcbs[k.current_tid].state != .unused) {
                k.tcbs[k.current_tid].arch.sp = outgoing_psp;
            }
            _ = k.commitSwitch();
            if (switch_notify_hook) |hook| hook(k.current_tid);
            hooks.notifyThreadSwitch(k.current_tid);
            const next_ctx = &k.tcbs[k.current_tid].arch;
            if (comptime is_armv8m_target) {
                if ((entry_lr & 1) == 0 and next_ctx.sp != 0) {
                    // Non-Secure PendSV cannot EXC_RETURN with S=1 or ES=1; clear bits 6 & 0.
                    @as(*volatile u32, @ptrFromInt(next_ctx.sp + 32)).* &= ~@as(u32, 0x41);
                }
            }
            if (comptime cfg.max_grants_per_module > 0) switchMpuForContext(next_ctx, &board_mpu_map);
            return next_ctx;
        }

        /// Called from `SVC_Handler` on MSP with the stacked `HardwareFrame`.
        pub fn svcDispatch(frame: *tcb_mod.HardwareFrame) callconv(.c) void {
            const svc_addr: usize = @as(usize, frame.pc) -% 2;
            const insn: u16 = if (comptime is_armv8m_target)
                @as(*const u16, @ptrFromInt(svc_addr)).*
            else
                0xDF00;
            const svc_num = decodeSvcImmediate(insn) orelse 0xFF;

            if (svc_callback) |cb| {
                cb(svc_num, frame);
                return;
            }

            const k = active_kernel orelse return;
            switch (svc_num) {
                @backingInt(SvcNumber.yield) => {
                    k.yield() catch {};
                },
                else => {},
            }
        }

        /// Called from `SysTick_Handler`: advances `ra8_time` (if linked),
        /// runs any USB IRQ re-enable hook (if linked), and ticks the RTOS kernel.
        pub fn systickHandler() callconv(.c) void {
            hooks.invokeTick();
            hooks.invokeUsbIrqReenable();
            if (active_kernel) |k| {
                if (k.started) k.tick();
            }
        }

        /// Called from `MemManage_Handler` / `BusFault_Handler` / `UsageFault_Handler`
        /// on MSP with stacked `HardwareFrame`.
        pub fn faultDispatch(frame: *tcb_mod.HardwareFrame) callconv(.c) void {
            const shcsr = if (comptime is_armv8m_target) mmioRead(scs.shcsr) else 0;
            const cfsr = if (comptime is_armv8m_target) mmioRead(0xE000_ED28) else 0;
            const mmfar = if (comptime is_armv8m_target) mmioRead(0xE000_ED34) else 0;
            const bfar = if (comptime is_armv8m_target) mmioRead(0xE000_ED38) else 0;

            if (fault_handler) |cb| {
                if (cb(frame, cfsr, mmfar, bfar, shcsr)) {
                    if (fault_psp_reset_hook) |hook| hook();
                    if (comptime is_armv8m_target) {
                        mmioWrite(0xE000_ED28, cfsr);
                        if (comptime has_fpu) {
                            mmioWrite(scs.fpccr, mmioRead(scs.fpccr) & ~@as(u32, 1));
                        }
                        // Zero PSP (and PSPLIM) after terminating the faulting thread so
                        // `PendSV_Handler`'s `cbz r0, 1f` skips pushing onto the corrupt PSP.
                        asm volatile (
                            \\mov r0, #0
                            \\msr psplim, r0
                            \\msr psp, r0
                            \\dsb sy
                            \\isb
                            ::: .{ .r0 = true, .memory = true });
                        pendContextSwitch();
                    }
                    return;
                }
            }
            while (true) {}
        }

        /// Naked `MemManage_Handler` / `BusFault_Handler` / `UsageFault_Handler`
        /// isolating faulting modules (including `PSPLIM` `UFSR.STKOF` stack overflows).
        pub fn faultHandler() callconv(.naked) void {
            if (comptime is_armv8m_target) {
                asm volatile (
                    \\mrs r12, primask
                    \\cpsid i
                    \\tst lr, #4
                    \\ite eq
                    \\mrseq r0, msp
                    \\mrsne r0, psp
                    \\push {r4, lr}
                    \\mov r4, r12
                    \\bl ra8_rtos_fault_dispatch
                    \\msr primask, r4
                    \\pop {r4, pc}
                );
            }
        }

        pub fn exportModuleFaultHandlers() void {
            if (comptime is_armv8m_target) {
                @export(&faultDispatch, .{ .name = "ra8_rtos_fault_dispatch" });
                @export(&faultHandler, .{ .name = "MemManage_Handler" });
                @export(&faultHandler, .{ .name = "BusFault_Handler" });
                @export(&faultHandler, .{ .name = "UsageFault_Handler" });
            }
        }

        /// Bootstraps the first thread on Cortex-M85/M33: clears `CONTROL.FPCA`
        /// and `PSP` (`PSP=0` signals first-start to `PendSV`), enables IRQs,
        /// and pends `PendSV`.
        pub fn startFirstThread() noreturn {
            if (comptime is_armv8m_target) {
                asm volatile (
                    \\mov r0, #0
                    \\msr psp, r0
                    \\msr psplim, r0
                    \\mrs r0, control
                    \\bic r0, r0, #4
                    \\msr control, r0
                    \\dsb sy
                    \\isb
                    \\cpsie i
                    \\movw r1, #0xED04
                    \\movt r1, #0xE000
                    \\mov r0, #0x10000000
                    \\str r0, [r1]
                    \\dsb sy
                    \\isb
                    \\1:
                    \\wfi
                    \\b 1b
                    ::: .{ .memory = true });
            }
            while (true) {}
        }

        /// Naked Cortex-M85 / Cortex-M33 `PendSV_Handler` using inline Zig asm:
        /// - Lazy FP stacking (`EXC_RETURN[4] == 0` -> `vstmdbeq` / `vldmiaeq` `s16-s31`)
        /// - Hardware `PSPLIM` stack-overflow protection armed per thread
        /// - Unprivileged/privileged `CONTROL.nPRIV` switching for isolated modules
        pub fn pendsvHandler() callconv(.naked) void {
            if (comptime is_armv8m_target) {
                const fp_save = if (comptime has_fpu)
                    "tst lr, #0x10\nit eq\nvstmdbeq r0!, {s16-s31}\n"
                else
                    "";
                const fp_restore = if (comptime has_fpu)
                    "tst lr, #0x10\nit eq\nvldmiaeq r1!, {s16-s31}\n"
                else
                    "";
                asm volatile ("cpsid i\n" ++
                        "mrs r0, psp\n" ++
                        "cbz r0, 1f\n" ++
                        fp_save ++
                        "stmdb r0!, {r4-r11, lr}\n" ++
                        "1:\n" ++
                        "mov r1, lr\n" ++
                        "bl ra8_rtos_pendsv_select\n" ++
                        "ldr r1, [r0, #0]\n" ++
                        "ldr r2, [r0, #4]\n" ++
                        "ldr r3, [r0, #8]\n" ++
                        "mov r12, #0\n" ++
                        "msr psplim, r12\n" ++
                        "ldmia r1!, {r4-r11, lr}\n" ++
                        fp_restore ++
                        "msr psp, r1\n" ++
                        "msr psplim, r2\n" ++
                        "mrs r12, control\n" ++
                        "bic r12, r12, #1\n" ++
                        "orr r12, r12, r3\n" ++
                        "msr control, r12\n" ++
                        "dsb sy\n" ++
                        "isb\n" ++
                        "cpsie i\n" ++
                        "bx lr\n");
            }
        }

        /// Naked Cortex-M85 / Cortex-M33 `SVC_Handler` extracting active stack
        /// (`MSP` vs `PSP`) and dispatching to `ra8_rtos_svc_dispatch`.
        pub fn svcHandler() callconv(.naked) void {
            if (comptime is_armv8m_target) {
                asm volatile (
                    \\tst lr, #4
                    \\ite eq
                    \\mrseq r0, msp
                    \\mrsne r0, psp
                    \\push {r4, lr}
                    \\bl ra8_rtos_svc_dispatch
                    \\pop {r4, pc}
                );
            }
        }

        /// Export PendSV and SVC handlers without claiming `SysTick_Handler`
        /// (used when the application or `fw_core` owns `SysTick_Handler`).
        pub fn exportContextHandlers() void {
            if (comptime is_armv8m_target) {
                @export(&pendsvSelect, .{ .name = "ra8_rtos_pendsv_select" });
                @export(&svcDispatch, .{ .name = "ra8_rtos_svc_dispatch" });
                @export(&pendsvHandler, .{ .name = "PendSV_Handler" });
                @export(&svcHandler, .{ .name = "SVC_Handler" });
            }
        }

        /// Export strong Armv8-M vector symbols into the linking firmware image.
        pub fn exportHandlers() void {
            exportContextHandlers();
            if (comptime is_armv8m_target) {
                @export(&systickHandler, .{ .name = "SysTick_Handler" });
            }
        }
    };
}

test "faultDispatch zeroes faulting PSP and pendsvSelect skips saving when PSP is zero" {
    const TestCfg = cfg_mod.KernelConfig{
        .max_threads = 4,
        .max_modules = 2,
        .max_grants_per_module = 0,
    };
    const Port = Armv8mPort(TestCfg);
    var kernel = sched_mod.Kernel(TestCfg).init();
    Port.bind(&kernel);
    defer {
        Port.active_kernel = null;
        Port.fault_handler = null;
        Port.fault_psp_reset_hook = null;
    }

    var stack_a: [512]u8 align(8) = @splat(0);
    var stack_b: [512]u8 align(8) = @splat(0);
    const tid_a = try kernel.createThread(.{
        .name = "faulting",
        .entry_addr = 0x1000,
        .priority = 1,
        .stack = &stack_a,
        .auto_start = true,
    });
    const tid_b = try kernel.createThread(.{
        .name = "healthy",
        .entry_addr = 0x2000,
        .priority = 2,
        .stack = &stack_b,
        .auto_start = true,
    });
    kernel.started = true;
    _ = kernel.commitSwitch();
    try std.testing.expectEqual(tid_a, kernel.current_tid);

    const State = struct {
        var reset_called: bool = false;
        var k: ?*sched_mod.Kernel(TestCfg) = null;
        var bad_tid: cfg_mod.ThreadId = 0;

        fn onFault(_: *tcb_mod.HardwareFrame, _: u32, _: u32, _: u32, _: u32) bool {
            k.?.terminateThread(bad_tid) catch {};
            return true;
        }
        fn onPspReset() void {
            reset_called = true;
        }
    };
    State.reset_called = false;
    State.k = &kernel;
    State.bad_tid = tid_a;
    Port.fault_handler = State.onFault;
    Port.fault_psp_reset_hook = State.onPspReset;

    var frame: tcb_mod.HardwareFrame = .{
        .r0 = 0,
        .r1 = 0,
        .r2 = 0,
        .r3 = 0,
        .r12 = 0,
        .lr = 0,
        .pc = 0x1004,
        .xpsr = 0x0100_0000,
    };
    Port.faultDispatch(&frame);
    try std.testing.expect(State.reset_called);

    // Passing outgoing_psp = 0 (from msr psp, #0) skips saving onto the dead thread
    // and switches cleanly to the healthy thread.
    const next_ctx = Port.pendsvSelect(0, 0xFFFF_FFFD);
    try std.testing.expectEqual(tid_b, kernel.current_tid);
    try std.testing.expectEqual(kernel.tcbs[tid_b].arch.sp, next_ctx.sp);
}
