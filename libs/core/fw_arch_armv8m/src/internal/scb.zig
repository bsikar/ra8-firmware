//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The Arm v8-M System Control Block register window, and nothing else.
//!
//! Every raw address the fault path and the trace gate touch lives here, so
//! the callers above read as a sequence of named register operations. The
//! host suites reach these same addresses through the fake MMIO map
//! (`tests/mocks/src/ra8_fake_mmap.zig`), which is why the accessors are plain
//! volatile loads and stores rather than anything conditional on the target.
//!
//! Arm v8-M ARM B3.2 "System Control Block" and the Debug / Security
//! Extension register views. The RA8D2 hardware manual defers the Cortex-M85
//! core registers to that document, so the citations here do too.

/// Register addresses in the PPB window at 0xE000EDxx.
pub const addr = struct {
    /// VTOR, vector table offset.
    pub const vtor: usize = 0xE000_ED08;
    /// AIRCR, application interrupt and reset control.
    pub const aircr: usize = 0xE000_ED0C;
    /// CCR, configuration and control.
    pub const ccr: usize = 0xE000_ED14;
    /// NVIC_ISER0, interrupt set-enable register bank base.
    pub const nvic_iser0: usize = 0xE000_E100;
    /// NVIC_ICER0, interrupt clear-enable register bank base.
    pub const nvic_icer0: usize = 0xE000_E180;
    /// FPCCR, floating-point context control.
    pub const fpccr: usize = 0xE000_EF34;
    /// CFSR, configurable fault status (MMFSR | BFSR | UFSR).
    pub const cfsr: usize = 0xE000_ED28;
    /// HFSR, HardFault status.
    pub const hfsr: usize = 0xE000_ED2C;
    /// DFSR, debug fault status.
    pub const dfsr: usize = 0xE000_ED30;
    /// MMFAR, MemManage fault address.
    pub const mmfar: usize = 0xE000_ED34;
    /// BFAR, BusFault address.
    pub const bfar: usize = 0xE000_ED38;
    /// AFSR, auxiliary fault status.
    pub const afsr: usize = 0xE000_ED3C;
    /// SFSR, SecureFault status, banked to the Secure state.
    pub const sfsr: usize = 0xE000_EDE4;
    /// SFAR, SecureFault address, banked to the Secure state.
    pub const sfar: usize = 0xE000_EDE8;
    /// DEMCR, debug exception and monitor control.
    pub const demcr: usize = 0xE000_EDFC;
};

/// Single bits these registers define.
pub const bits = struct {
    /// AIRCR.VECTKEY write key.
    pub const aircr_vectkey: u32 = 0x05FA_0000;
    /// AIRCR.SYSRESETREQ, bit 2: system reset request.
    pub const aircr_sysresetreq: u32 = 1 << 2;
    /// CCR.DIV_0_TRP, bit 4: trap integer divide by zero.
    pub const ccr_div_0_trp: u32 = 1 << 4;
    /// DEMCR.TRCENA, bit 24: trace subsystem power.
    pub const demcr_trcena: u32 = 1 << 24;
    /// FPCCR.LSPEN, bit 30: enable lazy floating-point state preservation.
    pub const fpccr_lspen: u32 = 1 << 30;
    /// FPCCR.ASPEN, bit 31: enable automatic floating-point state preservation.
    pub const fpccr_aspen: u32 = 1 << 31;
};

/// The eight fault-status registers, in SCB PPB register order.
/// Note this is NOT the order the exception record uses.
pub const FaultStatus = extern struct {
    cfsr: u32 = 0,
    hfsr: u32 = 0,
    dfsr: u32 = 0,
    mmfar: u32 = 0,
    bfar: u32 = 0,
    afsr: u32 = 0,
    sfsr: u32 = 0,
    sfar: u32 = 0,
};

fn at(address: usize) *volatile u32 {
    return @ptrFromInt(address);
}

pub fn read(address: usize) u32 {
    return at(address).*;
}

pub fn write(address: usize, value: u32) void {
    at(address).* = value;
}

/// Plain reads with no side effect: nothing here clears a status bit.
///
/// SFSR and SFAR are banked to the Secure state. Read from Secure they carry
/// the real cause and address; read from Non-secure they are architecturally
/// RAZ and never fault, so the capture needs no world guard.
pub fn readFaultStatus() FaultStatus {
    return .{
        .cfsr = read(addr.cfsr),
        .hfsr = read(addr.hfsr),
        .dfsr = read(addr.dfsr),
        .mmfar = read(addr.mmfar),
        .bfar = read(addr.bfar),
        .afsr = read(addr.afsr),
        .sfsr = read(addr.sfsr),
        .sfar = read(addr.sfar),
    };
}

/// Point the core at a new vector-table base. Hardware ignores the low
/// alignment bits.
pub fn setVtor(base: usize) void {
    write(addr.vtor, @truncate(base));
}

pub fn getVtor() usize {
    return read(addr.vtor);
}

pub fn traceEnabled() bool {
    return read(addr.demcr) & bits.demcr_trcena != 0;
}

/// Read-modify-write, so every other DEMCR bit an owner already set survives.
pub fn traceEnable() void {
    write(addr.demcr, read(addr.demcr) | bits.demcr_trcena);
}

pub fn readCcr() u32 {
    return read(addr.ccr);
}

pub fn divZeroTrapEnabled() bool {
    return (readCcr() & bits.ccr_div_0_trp) != 0;
}

pub fn readFpccr() u32 {
    return read(addr.fpccr);
}

/// Enable automatic and lazy floating-point context preservation (ASPEN | LSPEN).
pub fn enableFpLazyState() void {
    write(addr.fpccr, read(addr.fpccr) | bits.fpccr_aspen | bits.fpccr_lspen);
}

/// Request an architectural local system reset via SCB.AIRCR.SYSRESETREQ.
pub fn systemReset() noreturn {
    asm volatile ("dsb 0xF" ::: .{ .memory = true });
    write(addr.aircr, bits.aircr_vectkey | bits.aircr_sysresetreq);
    asm volatile ("dsb 0xF" ::: .{ .memory = true });
    while (true) asm volatile ("wfi");
}

pub inline fn nvicEnableIrq(irq: u16) void {
    const word: usize = @as(usize, irq >> 5) * @sizeOf(u32);
    const bit: u32 = @as(u32, 1) << @as(u5, @truncate(irq));
    write(addr.nvic_iser0 + word, bit);
}

pub inline fn nvicDisableIrq(irq: u16) void {
    const word: usize = @as(usize, irq >> 5) * @sizeOf(u32);
    const bit: u32 = @as(u32, 1) << @as(u5, @truncate(irq));
    write(addr.nvic_icer0 + word, bit);
}

test "SCB PPB register addresses, DEMCR.TRCENA, and FaultStatus layout match Armv8-M" {
    const std = @import("std");
    try std.testing.expectEqual(@as(usize, 0xE000_ED08), addr.vtor);
    try std.testing.expectEqual(@as(usize, 0xE000_ED28), addr.cfsr);
    try std.testing.expectEqual(@as(usize, 0xE000_ED34), addr.mmfar);
    try std.testing.expectEqual(@as(usize, 0xE000_ED38), addr.bfar);
    try std.testing.expectEqual(@as(usize, 0xE000_ED0C), addr.aircr);
    try std.testing.expectEqual(@as(usize, 0xE000_ED14), addr.ccr);
    try std.testing.expectEqual(@as(usize, 0xE000_E100), addr.nvic_iser0);
    try std.testing.expectEqual(@as(usize, 0xE000_E180), addr.nvic_icer0);
    try std.testing.expectEqual(@as(usize, 0xE000_EF34), addr.fpccr);
    try std.testing.expectEqual(@as(usize, 0xE000_EDFC), addr.demcr);
    try std.testing.expectEqual(@as(u32, 0x05FA_0004), bits.aircr_vectkey | bits.aircr_sysresetreq);
    try std.testing.expectEqual(@as(u32, 1 << 4), bits.ccr_div_0_trp);
    try std.testing.expectEqual(@as(u32, 1 << 24), bits.demcr_trcena);
    try std.testing.expectEqual(@as(u32, (1 << 31) | (1 << 30)), bits.fpccr_aspen | bits.fpccr_lspen);
    try std.testing.expectEqual(@as(usize, 32), @sizeOf(FaultStatus));
    try std.testing.expect(@offsetOf(FaultStatus, "mmfar") < @offsetOf(FaultStatus, "bfar"));
}
