//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical RA8 Peripheral Security Control Unit (`R_PSCU` @ `0x4020_4000`)
//! register definitions (RA8D2/RA8P1 HUM Ch 51.8, `R7KA8D2KF_core0.h`).
//!
//! `PSARB..PSARE`, `MSSAR`, `PPARB..PPARE`, and `MSPAR` are Secure-only and
//! write-protected behind `R_SYSTEM.PRCR.PRC4`. `DLMMON` (`+0x38`) also exposes
//! a Non-secure read alias at `0x5020_4038`.

const std = @import("std");

pub const Ra8PscuAddr = usize;
pub const ra8_pscu_base_addr: Ra8PscuAddr = 0x4020_4000;
pub const ra8_pscu_ns_base_addr: Ra8PscuAddr = 0x5020_4000;

pub const off_psarb: usize = 0x0004;
pub const off_psarc: usize = 0x0008;
pub const off_psard: usize = 0x000C;
pub const off_psare: usize = 0x0010;
pub const off_mssar: usize = 0x0014;
pub const off_pparb: usize = 0x001C;
pub const off_pparc: usize = 0x0020;
pub const off_ppard: usize = 0x0024;
pub const off_ppare: usize = 0x0028;
pub const off_mspar: usize = 0x002C;
pub const off_cfsamona: usize = 0x0030;
pub const off_cmsamon: usize = 0x0030;
pub const off_dlmmon: usize = 0x0038;
pub const off_sfsamon: usize = 0x003C;

pub const psarb_addr: usize = ra8_pscu_base_addr + off_psarb;
pub const psarc_addr: usize = ra8_pscu_base_addr + off_psarc;
pub const psard_addr: usize = ra8_pscu_base_addr + off_psard;
pub const psare_addr: usize = ra8_pscu_base_addr + off_psare;
pub const mssar_addr: usize = ra8_pscu_base_addr + off_mssar;
pub const pparb_addr: usize = ra8_pscu_base_addr + off_pparb;
pub const pparc_addr: usize = ra8_pscu_base_addr + off_pparc;
pub const ppard_addr: usize = ra8_pscu_base_addr + off_ppard;
pub const ppare_addr: usize = ra8_pscu_base_addr + off_ppare;
pub const mspar_addr: usize = ra8_pscu_base_addr + off_mspar;
pub const cfsamona_addr: usize = ra8_pscu_base_addr + off_cfsamona;
pub const dlmmon_addr: usize = ra8_pscu_base_addr + off_dlmmon;
pub const dlmmon_ns_addr: usize = ra8_pscu_ns_base_addr + off_dlmmon;
pub const sfsamon_addr: usize = ra8_pscu_base_addr + off_sfsamon;

/// Peripheral Security Attribution Register banks (`PSARB..PSARE`, matching `MSTPCRB..MSTPCRE`).
pub const PsarBank = enum(u8) {
    b = 0,
    c = 1,
    d = 2,
    e = 3,

    pub inline fn offset(self: PsarBank) usize {
        return off_psarb + @as(usize, @backingInt(self)) * @sizeOf(u32);
    }

    pub inline fn addr(self: PsarBank) usize {
        return ra8_pscu_base_addr + self.offset();
    }
};

/// Commonly delegated PSAR bit masks (HUM Ch 51.8).
pub const psarb_usbfs_ns: u32 = @as(u32, 1) << 11;
pub const psarb_usbhs_ns: u32 = @as(u32, 1) << 12;
pub const psarc_sdhi1_ns: u32 = @as(u32, 1) << 11;
pub const psarc_sdhi0_ns: u32 = @as(u32, 1) << 12;
pub const mssar_all_ns: u32 = 0xFFFF_FFFF;

pub const RPscuRegs = extern struct {
    _r0: u32 = 0,
    PSARB: u32 = 0,
    PSARC: u32 = 0,
    PSARD: u32 = 0,
    PSARE: u32 = 0,
    MSSAR: u32 = 0,
    _r1: u32 = 0,
    PPARB: u32 = 0,
    PPARC: u32 = 0,
    PPARD: u32 = 0,
    PPARE: u32 = 0,
    MSPAR: u32 = 0,
    CFSAMONA: u32 = 0,
    _r2: u32 = 0,
    DLMMON: u32 = 0,
    SFSAMON: u32 = 0,
};

comptime {
    if (@offsetOf(RPscuRegs, "PSARB") != off_psarb) @compileError("PSARB offset mismatch");
    if (@offsetOf(RPscuRegs, "PSARC") != off_psarc) @compileError("PSARC offset mismatch");
    if (@offsetOf(RPscuRegs, "PSARD") != off_psard) @compileError("PSARD offset mismatch");
    if (@offsetOf(RPscuRegs, "PSARE") != off_psare) @compileError("PSARE offset mismatch");
    if (@offsetOf(RPscuRegs, "MSSAR") != off_mssar) @compileError("MSSAR offset mismatch");
    if (@offsetOf(RPscuRegs, "PPARB") != off_pparb) @compileError("PPARB offset mismatch");
    if (@offsetOf(RPscuRegs, "MSPAR") != off_mspar) @compileError("MSPAR offset mismatch");
    if (@offsetOf(RPscuRegs, "CFSAMONA") != off_cfsamona) @compileError("CFSAMONA offset mismatch");
    if (@offsetOf(RPscuRegs, "DLMMON") != off_dlmmon) @compileError("DLMMON offset mismatch");
    if (@offsetOf(RPscuRegs, "SFSAMON") != off_sfsamon) @compileError("SFSAMON offset mismatch");
    if (@sizeOf(RPscuRegs) != 0x40) @compileError("RPscuRegs size mismatch");
}

/// Secure-only pointer to `R_PSCU`.
pub inline fn ra8_pscu() *volatile RPscuRegs {
    return @ptrFromInt(ra8_pscu_base_addr);
}

/// Secure-only pointer to `PSARB..PSARE` by bank.
pub inline fn ra8_pscu_psar(bank: PsarBank) *volatile u32 {
    return @ptrFromInt(bank.addr());
}

test "PSCU register layout and bank addresses match RA8D2/RA8P1 HUM" {
    try std.testing.expectEqual(@as(usize, 0x4020_4000), ra8_pscu_base_addr);
    try std.testing.expectEqual(@as(usize, 0x5020_4000), ra8_pscu_ns_base_addr);
    try std.testing.expectEqual(@as(usize, 0x4020_4004), PsarBank.b.addr());
    try std.testing.expectEqual(@as(usize, 0x4020_4008), PsarBank.c.addr());
    try std.testing.expectEqual(@as(usize, 0x4020_400C), PsarBank.d.addr());
    try std.testing.expectEqual(@as(usize, 0x4020_4010), PsarBank.e.addr());
    try std.testing.expectEqual(@as(usize, 0x4020_4014), mssar_addr);
    try std.testing.expectEqual(@as(usize, 0x4020_4038), dlmmon_addr);
    try std.testing.expectEqual(@as(usize, 0x5020_4038), dlmmon_ns_addr);
    try std.testing.expectEqual(@as(usize, 0x40), @sizeOf(RPscuRegs));
}
