//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Renesas External Bus Controller (`BUS` / `BSC` @ `0x4000_3000`, HUM Ch 15,
//! `RA8FW-2470`): CS0..CS7 async/SRAM areas (`0x6000_0000..0x67FF_FFFF`),
//! bus arbitration, `BUSSAR`, and `BUSERRADD`/`BUSERRSTAT` fault diagnostics.

pub const ra8_bus_base_addr: usize = 0x4000_3000;
pub const ra8_bus_ns_base_addr: usize = 0x5000_3000;
pub const ra8_bus_cs_count: u8 = 8;
pub const ra8_bus_err_master_count: u8 = 11;
pub const ra8_bus_cs0_mem_base: usize = 0x6000_0000;
pub const ra8_bus_cs_window_bytes: usize = 0x0100_0000;

// CS0..CS7 area configuration registers (HUM Ch 15.2)
pub const off_cs0cr: usize = 0x0002; // CSnCR (u16), stride 0x10
pub const off_cs0rec: usize = 0x000A; // CSnREC (u16), stride 0x10
pub const off_cs0mod: usize = 0x0802; // CSnMOD (u16), stride 0x10
pub const off_cs0wcr1: usize = 0x0804; // CSnWCR1 (u32), stride 0x10
pub const off_cs0wcr2: usize = 0x0808; // CSnWCR2 (u32), stride 0x10
pub const cs_stride: usize = 0x0010;

// Bus priority arbitration, security attribution, and bus error monitors
pub const off_bussar: usize = 0x0040; // BUSSAR (u32)
pub const off_busmcnt_base: usize = 0x0100; // BUSMCNTm (u16), stride 0x04
pub const off_buserradd_base: usize = 0x0800 + 0x100; // BUSERRADDn (u32), stride 0x10
pub const off_buserrstat_base: usize = 0x0800 + 0x104; // BUSERRSTATn (u8), stride 0x10
pub const buserr_stride: usize = 0x0010;

pub const cscr_op_enable: u16 = 1 << 0;
pub const cscr_bsiz_16bit: u16 = 0 << 4;
pub const cscr_bsiz_8bit: u16 = 2 << 4;
pub const cscr_mpxen: u16 = 1 << 12;

pub const buserrstat_accstat_write: u8 = 1 << 0;
pub const buserrstat_errstat: u8 = 1 << 7;

pub inline fn csMemBase(cs: u8) ?usize {
    if (cs >= ra8_bus_cs_count) return null;
    return ra8_bus_cs0_mem_base + @as(usize, cs) * ra8_bus_cs_window_bytes;
}

pub inline fn ra8_bus_reg32(off: usize) *volatile u32 {
    return @ptrFromInt(ra8_bus_base_addr + off);
}
pub inline fn ra8_bus_reg16(off: usize) *volatile u16 {
    return @ptrFromInt(ra8_bus_base_addr + off);
}
pub inline fn ra8_bus_reg8(off: usize) *volatile u8 {
    return @ptrFromInt(ra8_bus_base_addr + off);
}
