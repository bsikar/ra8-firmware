//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host-testable mock register banks for RA8P1 RTC (`0x4020_2000`) and
//! System/CGC/VBATT (`0x4001_E000`) enforcing PRCR write-protection, W0C flags,
//! VBAE backup-RAM gating, and deterministic clock delays.

const std = @import("std");
const bus = @import("bus.zig");
const rtc_regs = @import("rtc.zig").regs;

pub const Error = bus.Error;

/// Deterministic host clock tracking elapsed `delayMs` calls.
pub const MockClock = struct {
    now_ms: u64 = 0,
    total_delay_ms: u64 = 0,

    pub fn clock(self: *MockClock) bus.Clock {
        return .{
            .ptr = self,
            .vtable = &vtable,
        };
    }

    const vtable: bus.Clock.VTable = .{
        .nowMs = nowMsImpl,
        .delayMs = delayMsImpl,
    };

    fn nowMsImpl(ctx: *anyopaque) u64 {
        const self: *const MockClock = @ptrCast(@alignCast(ctx));
        return self.now_ms;
    }

    fn delayMsImpl(ctx: *anyopaque, ms: u32) void {
        const self: *MockClock = @ptrCast(@alignCast(ctx));
        self.now_ms += ms;
        self.total_delay_ms += ms;
    }
};

/// Host mock for the RA8P1 RTC peripheral block (`0x4020_2000`, `0x80` bytes).
pub const MockRtcRegs = struct {
    mem: [0x80]u8 = @splat(0),
    write_count: u32 = 0,
    inject_fault: bool = false,
    stall_reset: bool = false,
    /// When non-zero, increments `RSECCNT` by 1 BCD second on the next read of `RSECCNT`
    /// to test rollover tearing retry logic.
    tearing_bumps_remaining: u8 = 0,
    /// When true, increments `R64CNT` (64 Hz counter) on each read to model a live crystal.
    auto_tick_r64cnt: bool = false,

    pub fn busView(self: *MockRtcRegs) bus.RegBus {
        return .{
            .ptr = self,
            .vtable = &vtable,
        };
    }

    const vtable: bus.RegBus.VTable = .{
        .read8 = read8Impl,
        .write8 = write8Impl,
        .read16 = read16Impl,
        .write16 = write16Impl,
        .read32 = read32Impl,
        .write32 = write32Impl,
    };

    fn read8Impl(ctx: *anyopaque, offset: usize) Error!u8 {
        const self: *MockRtcRegs = @ptrCast(@alignCast(ctx));
        if (self.inject_fault) return error.BusFault;
        if (offset >= self.mem.len) return error.InvalidArg;
        const val = self.mem[offset];
        if (offset == rtc_regs.off_r64cnt and self.auto_tick_r64cnt) {
            self.mem[offset] = (val +% 1) & 0x7F;
        }
        if (offset == rtc_regs.off_rseccnt and self.tearing_bumps_remaining > 0) {
            self.tearing_bumps_remaining -= 1;
            const sec_bin = ((val >> 4) & 0x07) * 10 + (val & 0x0F);
            const next_sec = (sec_bin + 1) % 60;
            self.mem[offset] = ((next_sec / 10) << 4) | (next_sec % 10);
        }
        return val;
    }

    fn write8Impl(ctx: *anyopaque, offset: usize, value: u8) Error!void {
        const self: *MockRtcRegs = @ptrCast(@alignCast(ctx));
        if (self.inject_fault) return error.BusFault;
        if (offset >= self.mem.len) return error.InvalidArg;
        self.write_count += 1;
        if (offset == rtc_regs.off_rcr2 and (value & rtc_regs.rcr2_reset) != 0 and !self.stall_reset) {
            // Hardware soft-reset clears RESET automatically once complete.
            self.mem[offset] = value & ~rtc_regs.rcr2_reset;
            return;
        }
        self.mem[offset] = value;
    }

    fn read16Impl(ctx: *anyopaque, offset: usize) Error!u16 {
        const self: *MockRtcRegs = @ptrCast(@alignCast(ctx));
        if (self.inject_fault) return error.BusFault;
        if (offset + 2 > self.mem.len) return error.InvalidArg;
        return std.mem.readInt(u16, self.mem[offset..][0..2], .little);
    }

    fn write16Impl(ctx: *anyopaque, offset: usize, value: u16) Error!void {
        const self: *MockRtcRegs = @ptrCast(@alignCast(ctx));
        if (self.inject_fault) return error.BusFault;
        if (offset + 2 > self.mem.len) return error.InvalidArg;
        self.write_count += 1;
        std.mem.writeInt(u16, self.mem[offset..][0..2], value, .little);
    }

    fn read32Impl(ctx: *anyopaque, offset: usize) Error!u32 {
        const self: *MockRtcRegs = @ptrCast(@alignCast(ctx));
        if (self.inject_fault) return error.BusFault;
        if (offset + 4 > self.mem.len) return error.InvalidArg;
        return std.mem.readInt(u32, self.mem[offset..][0..4], .little);
    }

    fn write32Impl(ctx: *anyopaque, offset: usize, value: u32) Error!void {
        const self: *MockRtcRegs = @ptrCast(@alignCast(ctx));
        if (self.inject_fault) return error.BusFault;
        if (offset + 4 > self.mem.len) return error.InvalidArg;
        self.write_count += 1;
        std.mem.writeInt(u32, self.mem[offset..][0..4], value, .little);
    }
};

/// Host mock for RA8P1 System/CGC/VBATT (`0x4001_E000`) registers.
/// Enforces real silicon PRCR unlock keys, W0C flags, and VBAE backup RAM gating.
pub const MockSyscRegs = struct {
    prcr_bits: u16 = 0, // low bits PRC0..PRC3 currently unlocked
    sosccr: u8 = rtc_regs.sosccr_sostp, // stopped at cold reset
    somcr: u8 = 0, // standard drive at cold reset
    vbtber: u8 = 0,
    vbtbpcr1: u8 = 0x01,
    vbtbpcr2: u8 = 0x06,
    /// Power-on reset state: SWM=1 (VCC), VBPORM=1 (VBATT_R OK), VBPORF=1 (POR detected).
    vbtbpsr: u8 = rtc_regs.vbtbpsr_swm | rtc_regs.vbtbpsr_vbporm | rtc_regs.vbtbpsr_vbporf,
    vbtadsr: u8 = 0,
    vbtbkr: [32]u32 = @splat(0),

    inject_fault: bool = false,
    force_sostp_stuck: bool = false,
    dropped_protected_writes: u32 = 0,

    pub fn busView(self: *MockSyscRegs) bus.RegBus {
        return .{
            .ptr = self,
            .vtable = &vtable,
        };
    }

    pub fn simulatePor(self: *MockSyscRegs) void {
        self.vbtbpsr |= rtc_regs.vbtbpsr_vbporf;
        self.vbtbkr = @splat(0);
        self.sosccr = rtc_regs.sosccr_sostp;
        self.somcr = 0;
    }

    pub fn setSupplySource(self: *MockSyscRegs, on_vcc: bool) void {
        if (on_vcc) {
            self.vbtbpsr |= rtc_regs.vbtbpsr_swm;
        } else {
            self.vbtbpsr &= ~rtc_regs.vbtbpsr_swm;
        }
    }

    pub fn tripTamper(self: *MockSyscRegs, mask: u8) void {
        self.vbtadsr |= (mask & rtc_regs.vbtadsr_adf_all);
    }

    fn cgcUnlocked(self: *const MockSyscRegs) bool {
        return (self.prcr_bits & 0x0001) != 0;
    }

    fn lpmUnlocked(self: *const MockSyscRegs) bool {
        return (self.prcr_bits & 0x0002) != 0;
    }

    const vtable: bus.RegBus.VTable = .{
        .read8 = read8Impl,
        .write8 = write8Impl,
        .read16 = read16Impl,
        .write16 = write16Impl,
        .read32 = read32Impl,
        .write32 = write32Impl,
    };

    fn read8Impl(ctx: *anyopaque, offset: usize) Error!u8 {
        const self: *const MockSyscRegs = @ptrCast(@alignCast(ctx));
        if (self.inject_fault) return error.BusFault;
        return switch (offset) {
            rtc_regs.off_sosccr => self.sosccr,
            rtc_regs.off_somcr => self.somcr,
            rtc_regs.off_vbtber => self.vbtber,
            rtc_regs.off_vbtbpcr1 => self.vbtbpcr1,
            rtc_regs.off_vbtbpcr2 => self.vbtbpcr2,
            rtc_regs.off_vbtbpsr => self.vbtbpsr,
            rtc_regs.off_vbtadsr => self.vbtadsr,
            else => error.InvalidArg,
        };
    }

    fn write8Impl(ctx: *anyopaque, offset: usize, value: u8) Error!void {
        const self: *MockSyscRegs = @ptrCast(@alignCast(ctx));
        if (self.inject_fault) return error.BusFault;
        switch (offset) {
            rtc_regs.off_sosccr => {
                if (!self.cgcUnlocked()) {
                    self.dropped_protected_writes += 1;
                    return;
                }
                if (self.force_sostp_stuck) {
                    self.sosccr = rtc_regs.sosccr_sostp;
                } else {
                    self.sosccr = value & rtc_regs.sosccr_sostp;
                }
            },
            rtc_regs.off_somcr => {
                if (!self.cgcUnlocked()) {
                    self.dropped_protected_writes += 1;
                    return;
                }
                self.somcr = value & 0x03;
            },
            rtc_regs.off_vbtber => {
                if (!self.lpmUnlocked()) {
                    self.dropped_protected_writes += 1;
                    return;
                }
                self.vbtber = value & rtc_regs.vbtber_vbae;
            },
            rtc_regs.off_vbtbpcr1 => {
                if (!self.lpmUnlocked()) {
                    self.dropped_protected_writes += 1;
                    return;
                }
                self.vbtbpcr1 = value;
            },
            rtc_regs.off_vbtbpcr2 => {
                if (!self.lpmUnlocked()) {
                    self.dropped_protected_writes += 1;
                    return;
                }
                self.vbtbpcr2 = value;
            },
            rtc_regs.off_vbtbpsr => {
                if (!self.lpmUnlocked()) {
                    self.dropped_protected_writes += 1;
                    return;
                }
                // W0C on VBPORF (bit 0); monitor bits (VBPORM, SWM) are read-only.
                if ((value & rtc_regs.vbtbpsr_vbporf) == 0) {
                    self.vbtbpsr &= ~rtc_regs.vbtbpsr_vbporf;
                }
            },
            rtc_regs.off_vbtadsr => {
                if (!self.lpmUnlocked()) {
                    self.dropped_protected_writes += 1;
                    return;
                }
                // W0C on VBTADF0..2 (bits 0..2).
                self.vbtadsr &= (value & rtc_regs.vbtadsr_adf_all);
            },
            else => return error.InvalidArg,
        }
    }

    fn read16Impl(ctx: *anyopaque, offset: usize) Error!u16 {
        const self: *const MockSyscRegs = @ptrCast(@alignCast(ctx));
        if (self.inject_fault) return error.BusFault;
        if (offset == rtc_regs.off_prcr) return self.prcr_bits;
        return error.InvalidArg;
    }

    fn write16Impl(ctx: *anyopaque, offset: usize, value: u16) Error!void {
        const self: *MockSyscRegs = @ptrCast(@alignCast(ctx));
        if (self.inject_fault) return error.BusFault;
        if (offset != rtc_regs.off_prcr) return error.InvalidArg;
        if ((value & 0xFF00) == 0xA500) {
            self.prcr_bits = value & 0x000F;
        }
    }

    fn read32Impl(ctx: *anyopaque, offset: usize) Error!u32 {
        const self: *const MockSyscRegs = @ptrCast(@alignCast(ctx));
        if (self.inject_fault) return error.BusFault;
        if (offset >= rtc_regs.off_vbtbkr0 and offset < rtc_regs.off_vbtbkr0 + 128 and (offset % 4) == 0) {
            if ((self.vbtber & rtc_regs.vbtber_vbae) == 0) return 0;
            const idx = (offset - rtc_regs.off_vbtbkr0) / 4;
            return self.vbtbkr[idx];
        }
        return error.InvalidArg;
    }

    fn write32Impl(ctx: *anyopaque, offset: usize, value: u32) Error!void {
        const self: *MockSyscRegs = @ptrCast(@alignCast(ctx));
        if (self.inject_fault) return error.BusFault;
        if (offset >= rtc_regs.off_vbtbkr0 and offset < rtc_regs.off_vbtbkr0 + 128 and (offset % 4) == 0) {
            if (!self.lpmUnlocked() or (self.vbtber & rtc_regs.vbtber_vbae) == 0) {
                self.dropped_protected_writes += 1;
                return;
            }
            const idx = (offset - rtc_regs.off_vbtbkr0) / 4;
            self.vbtbkr[idx] = value;
            return;
        }
        return error.InvalidArg;
    }
};

test "MockSyscRegs enforces PRCR write protection and W0C status clears" {
    var sysc = MockSyscRegs{};
    const b = sysc.busView();

    // Writing SOMCR without PRCR unlock must be dropped.
    try b.write8(rtc_regs.off_somcr, 0x02);
    try std.testing.expectEqual(@as(u8, 0x00), try b.read8(rtc_regs.off_somcr));
    try std.testing.expectEqual(@as(u32, 1), sysc.dropped_protected_writes);

    // Unlock CGC (0xA501), write SOMCR = 0b10, relock.
    try b.write16(rtc_regs.off_prcr, rtc_regs.prcr_unlock_cgc);
    try b.write8(rtc_regs.off_somcr, 0x02);
    try b.write16(rtc_regs.off_prcr, rtc_regs.prcr_lock_all);
    try std.testing.expectEqual(@as(u8, 0x02), try b.read8(rtc_regs.off_somcr));

    // W0C on VBTBPSR.VBPORF leaves read-only SWM/VBPORM intact.
    try b.write16(rtc_regs.off_prcr, rtc_regs.prcr_unlock_lpm);
    try b.write8(rtc_regs.off_vbtbpsr, ~rtc_regs.vbtbpsr_vbporf);
    try b.write16(rtc_regs.off_prcr, rtc_regs.prcr_lock_all);
    try std.testing.expectEqual(
        rtc_regs.vbtbpsr_swm | rtc_regs.vbtbpsr_vbporm,
        try b.read8(rtc_regs.off_vbtbpsr),
    );
}
