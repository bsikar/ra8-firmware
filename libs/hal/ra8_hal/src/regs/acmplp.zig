//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Low-Power Analog Comparator (`ACMPLP`, `0x4008_5E00` on RA4T1) register
//! definitions and NS-alias-aware MMIO accessors (`RA8FW-2683`).

const common = @import("common.zig");

pub const Ra8AcmplpAddr = usize;
pub const ns_alias_bit: usize = 0x1000_0000;
pub const ra4t1_acmplp_base_addr: Ra8AcmplpAddr = 0x4008_5E00;
pub const ra8_acmplp_base_addr: Ra8AcmplpAddr = ra4t1_acmplp_base_addr;
pub const ra8_acmplp_ns_base_addr: Ra8AcmplpAddr = ra8_acmplp_base_addr | ns_alias_bit;

pub const ra8_acmplp_channel_count: u8 = 2;

// Byte offsets from ACMPLP base
pub const off_compmdr: usize = 0x00;
pub const off_compfir: usize = 0x01;
pub const off_compocr: usize = 0x02;
pub const off_compsel0: usize = 0x04;
pub const off_compsel1: usize = 0x05;

// COMPMDR bits (Comparator Mode Setting Register)
pub const compmdr_c0enb: u8 = 1 << 0;
pub const compmdr_c0wde: u8 = 1 << 1;
pub const compmdr_c0vrf: u8 = 1 << 2;
pub const compmdr_c0mon: u8 = 1 << 3;
pub const compmdr_c1enb: u8 = 1 << 4;
pub const compmdr_c1wde: u8 = 1 << 5;
pub const compmdr_c1vrf: u8 = 1 << 6;
pub const compmdr_c1mon: u8 = 1 << 7;

// COMPFIR bits (Comparator Filter Control Register)
pub const compfir_c0fck_mask: u8 = 0x03;
pub const compfir_c0epo: u8 = 1 << 2;
pub const compfir_c0edg: u8 = 1 << 3;
pub const compfir_c1fck_shift: u3 = 4;
pub const compfir_c1fck_mask: u8 = 0x30;
pub const compfir_c1epo: u8 = 1 << 6;
pub const compfir_c1edg: u8 = 1 << 7;

// COMPOCR bits (Comparator Output Control Register)
pub const compocr_c0ie: u8 = 1 << 0;
pub const compocr_c0oe: u8 = 1 << 1;
pub const compocr_c0op: u8 = 1 << 2;
pub const compocr_c1ie: u8 = 1 << 4;
pub const compocr_c1oe: u8 = 1 << 5;
pub const compocr_c1op: u8 = 1 << 6;
pub const compocr_spdmd: u8 = 1 << 7;

pub const RAcmplpRegs = extern struct {
    COMPMDR: u8,
    COMPFIR: u8,
    COMPOCR: u8,
    _r0: u8,
    COMPSEL0: u8,
    COMPSEL1: u8,
};

comptime {
    if (@offsetOf(RAcmplpRegs, "COMPMDR") != off_compmdr) @compileError("ACMPLP COMPMDR offset mismatch");
    if (@offsetOf(RAcmplpRegs, "COMPFIR") != off_compfir) @compileError("ACMPLP COMPFIR offset mismatch");
    if (@offsetOf(RAcmplpRegs, "COMPOCR") != off_compocr) @compileError("ACMPLP COMPOCR offset mismatch");
    if (@offsetOf(RAcmplpRegs, "COMPSEL0") != off_compsel0) @compileError("ACMPLP COMPSEL0 offset mismatch");
    if (@offsetOf(RAcmplpRegs, "COMPSEL1") != off_compsel1) @compileError("ACMPLP COMPSEL1 offset mismatch");
}

/// Resolve the Secure or Non-Secure alias base address of `ACMPLP`.
pub inline fn baseAddr(ns: bool) usize {
    return if (ns) (ra8_acmplp_base_addr | ns_alias_bit) else ra8_acmplp_base_addr;
}

/// Resolve `ACMPLP` base for `dev` (only present on RA4T1), honoring `periph_ns_alias`.
pub inline fn baseFor(dev: common.Ra8Device, ns: bool) ?usize {
    return switch (dev) {
        .ra4t1 => baseAddr(ns),
        .ra8d2, .ra8p1, .ra8e1 => null,
    };
}

/// Volatile MMIO pointer to `ACMPLP` honoring `ns` (`periph_ns_alias`).
pub inline fn ra8_acmplp_at(ns: bool) *volatile RAcmplpRegs {
    return @ptrFromInt(baseAddr(ns));
}

/// Device- and NS-alias-aware pointer to `ACMPLP` (returns `null` on MCUs without ACMPLP).
pub inline fn ra8_acmplp_for(dev: common.Ra8Device, ns: bool) ?*volatile RAcmplpRegs {
    const base = baseFor(dev, ns) orelse return null;
    return @ptrFromInt(base);
}

/// Default Secure-world pointer to `ACMPLP`.
pub inline fn ra8_acmplp() *volatile RAcmplpRegs {
    return ra8_acmplp_at(false);
}
