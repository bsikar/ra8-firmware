//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RISC-V RV32IMC M-mode trap handler, `TrapFrame` ABI, `mcause` decoder, and
//! CSR control helpers for `libs/fw_board_rv32_virt` (RA8FW-1830).
//!
//! Pure freestanding Zig: inline assembly is gated on `is_riscv32_target` so
//! trap decoding and dispatch run deterministically on the host under `zig test`.

const std = @import("std");
const builtin = @import("builtin");

pub const is_riscv32_target: bool =
    builtin.target.cpu.arch == .riscv32 and builtin.target.os.tag == .freestanding;

/// RISC-V M-mode CSR bit masks (Privileged Architecture Spec).
pub const csr = struct {
    pub const mstatus_mie: u32 = 1 << 3;
    pub const mstatus_mpie: u32 = 1 << 7;
    pub const mstatus_mpp_m: u32 = 0b11 << 11;

    pub const mie_msie: u32 = 1 << 3;
    pub const mie_mtie: u32 = 1 << 7;
    pub const mie_meie: u32 = 1 << 11;
};

/// Decoded RV32 `mcause` value.
pub const Mcause = struct {
    is_interrupt: bool,
    code: u31,

    pub const irq_machine_soft: u31 = 3;
    pub const irq_machine_timer: u31 = 7;
    pub const irq_machine_ext: u31 = 11;

    pub const exc_insn_misaligned: u31 = 0;
    pub const exc_illegal_insn: u31 = 2;
    pub const exc_breakpoint: u31 = 3;
    pub const exc_load_access: u31 = 5;
    pub const exc_store_access: u31 = 7;
    pub const exc_ecall_u: u31 = 8;
    pub const exc_ecall_m: u31 = 11;

    pub fn decode(raw: u32) Mcause {
        return .{
            .is_interrupt = (raw & 0x8000_0000) != 0,
            .code = @truncate(raw & 0x7FFF_FFFF),
        };
    }

    pub fn encode(is_interrupt: bool, code: u31) u32 {
        return (if (is_interrupt) @as(u32, 0x8000_0000) else 0) | @as(u32, code);
    }
};

/// Full M-mode trap/context frame saved on the interrupted stack (144 bytes,
/// 16-byte aligned per RV32 calling convention).
pub const TrapFrame = extern struct {
    regs: [32]u32 = @splat(0),
    mepc: u32 = 0,
    mstatus: u32 = csr.mstatus_mpp_m | csr.mstatus_mpie,
    mcause: u32 = 0,
    mtval: u32 = 0,
};

comptime {
    std.debug.assert(@sizeOf(TrapFrame) == 144);
    std.debug.assert(@offsetOf(TrapFrame, "mepc") == 128);
    std.debug.assert(@offsetOf(TrapFrame, "mstatus") == 132);
    std.debug.assert(@offsetOf(TrapFrame, "mcause") == 136);
    std.debug.assert(@offsetOf(TrapFrame, "mtval") == 140);
}

pub const DispatchFn = *const fn (*TrapFrame) callconv(.c) *TrapFrame;

var g_dispatch: ?DispatchFn = null;

pub fn setDispatcher(handler: DispatchFn) void {
    g_dispatch = handler;
}

/// C-ABI bridge invoked by `rv32TrapEntry`. Returns the `TrapFrame` pointer
/// to restore (either the same frame or another task's frame after a switch).
pub export fn rv32TrapDispatch(frame: *TrapFrame) callconv(.c) *TrapFrame {
    if (g_dispatch) |handler| {
        return handler(frame);
    }
    const cause = Mcause.decode(frame.mcause);
    if (!cause.is_interrupt and cause.code == Mcause.exc_ecall_m) {
        frame.mepc +%= 4;
    }
    return frame;
}

/// Write `mtvec` in Direct mode (bit 1:0 = 0b00, handler 4-byte aligned).
pub fn installMtvec(handler_addr: usize) void {
    if (comptime is_riscv32_target) {
        const aligned: u32 = @as(u32, @truncate(handler_addr)) & ~@as(u32, 3);
        asm volatile ("csrw mtvec, %[val]"
            :
            : [val] "r" (aligned),
            : .{ .memory = true });
    }
}

pub fn enableTimerInterrupt() void {
    if (comptime is_riscv32_target) {
        asm volatile ("csrs mie, %[bits]"
            :
            : [bits] "r" (csr.mie_mtie),
            : .{ .memory = true });
    }
}

pub fn enableGlobalInterrupts() void {
    if (comptime is_riscv32_target) {
        asm volatile ("csrs mstatus, %[bits]"
            :
            : [bits] "r" (csr.mstatus_mie),
            : .{ .memory = true });
    }
}

pub fn disableGlobalInterrupts() void {
    if (comptime is_riscv32_target) {
        asm volatile ("csrc mstatus, %[bits]"
            :
            : [bits] "r" (csr.mstatus_mie),
            : .{ .memory = true });
    }
}

pub fn ecallYield() void {
    if (comptime is_riscv32_target) {
        asm volatile ("ecall" ::: .{ .memory = true });
    }
}

/// 4-byte-aligned M-mode direct trap vector entry. Saves all 31 GP registers
/// and trap CSRs into `TrapFrame`, invokes `rv32TrapDispatch`, restores the
/// returned `TrapFrame` (supporting transparent context switching), and executes `mret`.
pub export fn rv32TrapEntry() align(4) callconv(.naked) void {
    if (comptime is_riscv32_target) {
        asm volatile (
            \\addi sp, sp, -144
            \\sw x1,   4(sp)
            \\sw x3,  12(sp)
            \\sw x4,  16(sp)
            \\sw x5,  20(sp)
            \\sw x6,  24(sp)
            \\sw x7,  28(sp)
            \\sw x8,  32(sp)
            \\sw x9,  36(sp)
            \\sw x10, 40(sp)
            \\sw x11, 44(sp)
            \\sw x12, 48(sp)
            \\sw x13, 52(sp)
            \\sw x14, 56(sp)
            \\sw x15, 60(sp)
            \\sw x16, 64(sp)
            \\sw x17, 68(sp)
            \\sw x18, 72(sp)
            \\sw x19, 76(sp)
            \\sw x20, 80(sp)
            \\sw x21, 84(sp)
            \\sw x22, 88(sp)
            \\sw x23, 92(sp)
            \\sw x24, 96(sp)
            \\sw x25, 100(sp)
            \\sw x26, 104(sp)
            \\sw x27, 108(sp)
            \\sw x28, 112(sp)
            \\sw x29, 116(sp)
            \\sw x30, 120(sp)
            \\sw x31, 124(sp)
            \\addi t0, sp, 144
            \\sw t0,   8(sp)
            \\csrr t0, mepc
            \\sw t0, 128(sp)
            \\csrr t0, mstatus
            \\sw t0, 132(sp)
            \\csrr t0, mcause
            \\sw t0, 136(sp)
            \\csrr t0, mtval
            \\sw t0, 140(sp)
            \\mv a0, sp
            \\call rv32TrapDispatch
            \\mv sp, a0
            \\lw t0, 128(sp)
            \\csrw mepc, t0
            \\lw t0, 132(sp)
            \\csrw mstatus, t0
            \\lw x1,   4(sp)
            \\lw x3,  12(sp)
            \\lw x4,  16(sp)
            \\lw x5,  20(sp)
            \\lw x6,  24(sp)
            \\lw x7,  28(sp)
            \\lw x8,  32(sp)
            \\lw x9,  36(sp)
            \\lw x10, 40(sp)
            \\lw x11, 44(sp)
            \\lw x12, 48(sp)
            \\lw x13, 52(sp)
            \\lw x14, 56(sp)
            \\lw x15, 60(sp)
            \\lw x16, 64(sp)
            \\lw x17, 68(sp)
            \\lw x18, 72(sp)
            \\lw x19, 76(sp)
            \\lw x20, 80(sp)
            \\lw x21, 84(sp)
            \\lw x22, 88(sp)
            \\lw x23, 92(sp)
            \\lw x24, 96(sp)
            \\lw x25, 100(sp)
            \\lw x26, 104(sp)
            \\lw x27, 108(sp)
            \\lw x28, 112(sp)
            \\lw x29, 116(sp)
            \\lw x30, 120(sp)
            \\lw x31, 124(sp)
            \\addi sp, sp, 144
            \\mret
        );
    } else {
        asm volatile ("");
    }
}

// --- tests ---

test "Mcause encodes and decodes interrupts and exceptions" {
    const timer = Mcause.decode(Mcause.encode(true, Mcause.irq_machine_timer));
    try std.testing.expect(timer.is_interrupt);
    try std.testing.expectEqual(Mcause.irq_machine_timer, timer.code);

    const ecall = Mcause.decode(Mcause.encode(false, Mcause.exc_ecall_m));
    try std.testing.expect(!ecall.is_interrupt);
    try std.testing.expectEqual(Mcause.exc_ecall_m, ecall.code);
}

test "default rv32TrapDispatch advances mepc by 4 on M-mode ecall" {
    g_dispatch = null;
    var frame: TrapFrame = .{
        .mepc = 0x8000_0100,
        .mcause = Mcause.encode(false, Mcause.exc_ecall_m),
    };
    const next = rv32TrapDispatch(&frame);
    try std.testing.expectEqual(&frame, next);
    try std.testing.expectEqual(@as(u32, 0x8000_0104), next.mepc);
}
