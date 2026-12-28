//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The ITM trace transport: the debugger-backed sink the log backend uses on
//! target when no byte sink is installed.
//!
//! Everything here is target-only. A host build has no ITM and no MMIO to
//! reach, so `ready` reports unavailable and `put` drops the byte.

const builtin = @import("builtin");

/// True on a freestanding image, false in a host test binary.
pub const on_target = builtin.target.os.tag == .freestanding;

/// ITM and CoreDebug register addresses from the Armv8-M ARM.
pub const window = struct {
    /// Stimulus port 0.
    pub const stim0: usize = 0xE000_0000;
    /// Trace Control Register; bit 0 is ITMENA.
    pub const tcr: usize = 0xE000_0E80;
    /// Trace Enable Register; bit 0 enables stimulus port 0.
    pub const tenr: usize = 0xE000_0E00;
    /// Debug Exception and Monitor Control Register; bit 24 is TRCENA.
    pub const demcr: usize = 0xE000_EDFC;
};

/// How many times `put` checks for stimulus-port space before dropping the
/// byte. A disconnected debugger must never stall the firmware.
pub const poll_limit: u32 = 1000;

const enable_bit: u32 = 1;
const demcr_trcena_bit: u32 = 1 << 24;

fn reg(comptime address: usize) *volatile u32 {
    return @ptrFromInt(address);
}

/// Optional DI override for trace-enabled checks in host/board tests.
pub var trace_enabled_hook: ?*const fn () bool = null;

fn traceEnabled() bool {
    if (trace_enabled_hook) |hook| return hook();
    if (!on_target) return false;
    return switch (builtin.cpu.arch) {
        .thumb => (reg(window.demcr).* & demcr_trcena_bit) != 0,
        else => false,
    };
}

/// Whether the ITM block can be written right now.
///
/// The DEMCR.TRCENA pre-check is load-bearing: reading any ITM register with
/// the block powered down bus-faults, and a fault handler that logs would
/// fault a second time and escalate to LOCKUP, hiding the original PC.
pub fn ready() bool {
    if (!on_target) return false;

    if (!traceEnabled()) return false;

    // Never poke ITM from an exception context. Dropping a log line beats a
    // second fault masking the first one's PC.
    if (inException()) return false;

    if (reg(window.tcr).* & enable_bit == 0) return false;
    if (reg(window.tenr).* & enable_bit == 0) return false;
    return reg(window.stim0).* != 0;
}

/// Inside any exception handler: IPSR is non-zero on Arm, mcause has
/// its interrupt bit set on RISC-V. fw_core builds for both, so the
/// question dispatches at comptime on the target architecture.
fn inException() bool {
    switch (builtin.cpu.arch) {
        .thumb => {
            const ipsr = asm volatile ("mrs %[out], ipsr"
                : [out] "=r" (-> u32),
            );
            return ipsr != 0;
        },
        .riscv32 => {
            const mcause = asm volatile ("csrr %[out], mcause"
                : [out] "=r" (-> u32),
            );
            return (mcause >> 31) == 1;
        },
        .riscv64 => {
            const mcause = asm volatile ("csrr %[out], mcause"
                : [out] "=r" (-> u64),
            );
            return (mcause >> 63) == 1;
        },
        else => @compileError("inException: no implementation for this architecture"),
    }
}

/// Write one byte to stimulus port 0, dropping it if the port stays full.
pub fn put(byte: u8) void {
    if (!on_target) return;

    var spins: u32 = 0;
    while (spins < poll_limit) : (spins += 1) {
        if (reg(window.stim0).* != 0) {
            @as(*volatile u8, @ptrFromInt(window.stim0)).* = byte;
            return;
        }
    }
}
