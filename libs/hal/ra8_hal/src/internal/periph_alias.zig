//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! IDAU bit[28]=1 Non-secure alias resolution for RA8 peripheral domains
//! (RA8FW-833, RA8FW-2682).
//!
//! A TrustZone Non-secure image reaches NS-eligible peripherals at the Secure
//! base plus `0x1000_0000` (`0x40xx_xxxx` -> `0x50xx_xxxx`). Explicitly
//! Secure-only attribution blocks (`R_PSCU` SAR/PAR words, `R_CPSCU`, `R_SYSTEM`
//! SAR words, `R_PMISC.PMSAR`, `R_ELC.ELCSAR*`) and Cortex-M SCS (`0xE000_0000+`)
//! remain unshifted.

const std = @import("std");

/// IDAU attribution bit: set on every Non-secure peripheral alias.
pub const ns_bit: usize = 0x1000_0000;

/// Secure peripheral address space `[0x4000_0000, 0x5000_0000)`.
pub const periph_secure_start: usize = 0x4000_0000;
pub const periph_secure_end: usize = 0x5000_0000;

/// Non-secure peripheral alias space `[0x5000_0000, 0x6000_0000)`.
pub const periph_ns_start: usize = 0x5000_0000;
pub const periph_ns_end: usize = 0x6000_0000;

/// Secure-only `R_PSCU` SAR/PAR register window (`PSARB..PSARE`, `MSSAR`,
/// `PPARB..PPARE`, `MSPAR`). `DLMMON` at `+0x38` remains NS-readable.
pub const pscu_sar_start: usize = 0x4020_4000;
pub const pscu_sar_end: usize = 0x4020_4030;

/// Secure-only `R_CPSCU` security attribution window (`0x4000_8000..0x4000_9000`).
pub const cpscu_start: usize = 0x4000_8000;
pub const cpscu_end: usize = 0x4000_9000;

/// Secure-only `R_SYSTEM` SAR register window (`CGFSAR..DPFSAR1`).
pub const sysc_sar_start: usize = 0x4001_E3C0;
pub const sysc_sar_end: usize = 0x4001_E3EC;

/// Secure-only `R_PMISC.PMSAR[0..14]` port security attribution window.
pub const pmisc_pmsar_start: usize = 0x4040_0D30;
pub const pmisc_pmsar_end: usize = 0x4040_0D6C;

/// Secure-only `R_ELC.ELCSARA..ELCSARC` security attribution window.
pub const elc_sar_start: usize = 0x4020_1100;
pub const elc_sar_end: usize = 0x4020_110C;

/// Cortex-M System Control Space (`SCS`: SAU, NVIC, SCB, MPU, SysTick).
pub const scs_start: usize = 0xE000_0000;
pub const scs_end: usize = 0xE010_0000;

/// Unconditional Non-secure alias of a Secure peripheral address.
pub inline fn nsAddr(secure_base: usize) usize {
    return secure_base | ns_bit;
}

/// The base an image uses: the Secure alias, or its Non-secure alias when `ns`.
pub inline fn of(secure_base: usize, ns: bool) usize {
    return if (ns) secure_base | ns_bit else secure_base;
}

/// True if `addr` lies in the Secure peripheral window `[0x4000_0000, 0x5000_0000)`.
pub inline fn isSecurePeriphRange(addr: usize) bool {
    return addr >= periph_secure_start and addr < periph_secure_end;
}

/// True if `addr` lies in the Non-secure peripheral alias window `[0x5000_0000, 0x6000_0000)`.
pub inline fn isNsPeriphRange(addr: usize) bool {
    return addr >= periph_ns_start and addr < periph_ns_end;
}

/// True if `addr` targets an explicitly Secure-only attribution block or Cortex-M SCS
/// that must never be shifted by `+0x1000_0000`.
pub inline fn isSecureOnly(addr: usize) bool {
    if (addr >= scs_start and addr < scs_end) return true;
    if (addr >= cpscu_start and addr < cpscu_end) return true;
    if (addr >= pscu_sar_start and addr < pscu_sar_end) return true;
    if (addr >= sysc_sar_start and addr < sysc_sar_end) return true;
    if (addr >= pmisc_pmsar_start and addr < pmisc_pmsar_end) return true;
    if (addr >= elc_sar_start and addr < elc_sar_end) return true;
    return false;
}

/// Resolve an MMIO address for the current security view:
/// - When `ns` is `false`, returns `addr` unchanged.
/// - When `ns` is `true`, shifts NS-eligible `0x40xx_xxxx` peripheral addresses
///   by `+0x1000_0000`, while leaving Secure-only SAR blocks, SCS (`0xE000_xxxx`),
///   already-NS aliases (`0x50xx_xxxx`), and non-peripheral addresses unchanged.
pub inline fn resolve(addr: usize, ns: bool) usize {
    if (!ns) return addr;
    if (!isSecurePeriphRange(addr)) return addr;
    if (isSecureOnly(addr)) return addr;
    return addr | ns_bit;
}

/// Alias for `resolve(base, periph_ns_alias)` used across peripheral drivers.
pub inline fn periphBase(base: usize, periph_ns_alias: bool) usize {
    return resolve(base, periph_ns_alias);
}

const test_sut = @This();

test "a Secure image keeps the Secure base" {
    try std.testing.expectEqual(@as(usize, 0x40203000), test_sut.of(0x40203000, false));
    try std.testing.expectEqual(@as(usize, 0x40250000), test_sut.of(0x40250000, false));
    try std.testing.expectEqual(@as(usize, 0x40358000), test_sut.periphBase(0x40358000, false));
}

test "a Non-secure image sets IDAU bit 28 on NS-eligible peripherals" {
    try std.testing.expectEqual(@as(usize, 0x50203000), test_sut.of(0x40203000, true));
    try std.testing.expectEqual(@as(usize, 0x50250000), test_sut.of(0x40250000, true));
    try std.testing.expectEqual(@as(usize, 0x50351000), test_sut.of(0x40351000, true));
    try std.testing.expectEqual(@as(usize, 0x50358000), test_sut.nsAddr(0x40358000));
    try std.testing.expectEqual(@as(usize, 0x50358000), test_sut.periphBase(0x40358000, true));
    try std.testing.expectEqual(@as(usize, 0x50400000), test_sut.resolve(0x40400000, true));
    try std.testing.expectEqual(@as(usize, 0x50006000), test_sut.resolve(0x40006000, true));
    try std.testing.expectEqual(@as(usize, 0x50204038), test_sut.resolve(0x40204038, true));
    try std.testing.expectEqual(@as(usize, 0x5001E3FA), test_sut.resolve(0x4001E3FA, true));
    try std.testing.expectEqual(@as(usize, 0x50358000), test_sut.resolve(0x50358000, true));
}

test "resolve keeps Secure-only SAR blocks, SCS, and RAM unshifted" {
    try std.testing.expectEqual(@as(usize, 0x40204004), test_sut.resolve(0x40204004, true));
    try std.testing.expectEqual(@as(usize, 0x40204014), test_sut.resolve(0x40204014, true));
    try std.testing.expectEqual(@as(usize, 0x40008010), test_sut.resolve(0x40008010, true));
    try std.testing.expectEqual(@as(usize, 0x40008030), test_sut.resolve(0x40008030, true));
    try std.testing.expectEqual(@as(usize, 0x40008040), test_sut.resolve(0x40008040, true));
    try std.testing.expectEqual(@as(usize, 0x40008100), test_sut.resolve(0x40008100, true));
    try std.testing.expectEqual(@as(usize, 0x40008610), test_sut.resolve(0x40008610, true));
    try std.testing.expectEqual(@as(usize, 0x4001E3C0), test_sut.resolve(0x4001E3C0, true));
    try std.testing.expectEqual(@as(usize, 0x4001E3D0), test_sut.resolve(0x4001E3D0, true));
    try std.testing.expectEqual(@as(usize, 0x40400D30), test_sut.resolve(0x40400D30, true));
    try std.testing.expectEqual(@as(usize, 0x40201100), test_sut.resolve(0x40201100, true));
    try std.testing.expectEqual(@as(usize, 0xE000E380), test_sut.resolve(0xE000E380, true));
    try std.testing.expectEqual(@as(usize, 0xE000EDD0), test_sut.resolve(0xE000EDD0, true));
    try std.testing.expectEqual(@as(usize, 0x22000000), test_sut.resolve(0x22000000, true));
}
