// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Fixed-address RA8D2 host MMIO/memory backing windows and reset helper.
//!
//! Shared between the standalone `.init_array`/`.CRT$XCU` constructor object
//! (`ra8_fake_mmap.zig`) and the pure-Zig `ra8_test_mocks` module (`root.zig`)
//! so test binaries can call `reset()` without duplicating the init-section
//! constructor symbol.

pub const Region = struct {
    base: usize,
    size: usize,
    asan_shadow_gap: bool = false,
};

// RA8D2 board memmap & target bus addresses (matches `ra8_board_ek_ra8d2` / `ra8_target_model`).
pub const ra8_board_mram_base: usize = 0x0200_0000;
pub const ra8_board_mram_size: u32 = 0x0010_0000;
pub const ra8_board_ofs_otp_base: usize = 0x02E0_7000;
pub const ra8_board_ofs_otp_size: u32 = 0x0001_1000;
pub const ra8_board_sram_base: usize = 0x2200_0000;
pub const ra8_board_sram_size: u32 = 0x000F_FF00;
pub const ra8_board_noinit_size: u32 = 0x0000_0100;
pub const ra8_board_sdram_base: usize = 0x6800_0000;
pub const ra8_board_sdram_size: u32 = 0x0400_0000;
pub const ra8_board_ns_mram_base: usize = 0x1208_0000;
pub const ra8_board_ns_mram_size: u32 = 0x0008_0000;
pub const ra8_board_ns_sram_base: usize = 0x3210_0000;
pub const ra8_board_ns_sram_size: u32 = 0x000A_0000;

pub const ra8_periph_bus_base_addr: usize = 0x4000_0000;
pub const ra8_periph_bus_ns_base_addr: usize = 0x5000_0000;
pub const ra8_core_ppb_base_addr: usize = 0xE000_0000;

pub const fake_peri_size: usize = 0x0080_0000;
pub const fake_core_size: usize = 0x0010_0000;
pub const fake_mram_size: usize = 0x0010_0000;
pub const fake_sram_size: usize = 0x0020_0000;
pub const fake_sdram_size: usize = 0x0010_0000;
pub const fake_code_mram_size: usize = 0x0010_0000;
pub const fake_extra_mram_size: usize = 0x0001_1000;

pub const fake_peri_base: usize = ra8_periph_bus_base_addr;
pub const fake_core_base: usize = ra8_core_ppb_base_addr;
pub const fake_mram_base: usize = 0x02C0_0000;
pub const fake_sram_base: usize = ra8_board_sram_base;
pub const fake_sdram_base: usize = ra8_board_sdram_base;
pub const fake_code_mram_base: usize = ra8_board_mram_base;
pub const fake_extra_mram_base: usize = ra8_board_ofs_otp_base;
pub const fake_peri_ns_base: usize = ra8_periph_bus_ns_base_addr;

fn dealiasNs(addr: usize) usize {
    return addr & ~(@as(usize, 1) << 28);
}

comptime {
    if (fake_sram_size < ra8_board_sram_size + ra8_board_noinit_size) {
        @compileError("SRAM window must cover the board SRAM region and its NOINIT tail");
    }
    if (dealiasNs(ra8_board_ns_sram_base) + ra8_board_ns_sram_size > fake_sram_base + fake_sram_size) {
        @compileError("SRAM window must cover the Non-Secure SRAM placeholder");
    }
    if (fake_code_mram_size < ra8_board_mram_size) {
        @compileError("Code-MRAM window must cover the board MRAM region");
    }
    if (dealiasNs(ra8_board_ns_mram_base) + ra8_board_ns_mram_size > fake_code_mram_base + fake_code_mram_size) {
        @compileError("Code-MRAM window must cover the Non-Secure MRAM placeholder");
    }
    if (fake_extra_mram_size < ra8_board_ofs_otp_size) {
        @compileError("Extra-MRAM window must cover the board OFS/OTP region");
    }
    if (fake_sdram_size > ra8_board_sdram_size) {
        @compileError("SDRAM window must be a head of the board SDRAM region, not larger than it");
    }
}

pub const regions = [_]Region{
    .{ .base = fake_peri_base, .size = fake_peri_size },
    .{ .base = fake_core_base, .size = fake_core_size, .asan_shadow_gap = true },
    .{ .base = fake_mram_base, .size = fake_mram_size },
    .{ .base = fake_sram_base, .size = fake_sram_size },
    .{ .base = fake_sdram_base, .size = fake_sdram_size },
    .{ .base = fake_code_mram_base, .size = fake_code_mram_size },
    .{ .base = fake_extra_mram_base, .size = fake_extra_mram_size },
    .{ .base = fake_peri_ns_base, .size = fake_peri_size },
};

pub fn regionMappable(under_asan: bool, asan_shadow_gap: bool) bool {
    if (under_asan) return !asan_shadow_gap;
    return true;
}

pub fn resetFor(under_asan: bool) void {
    for (regions) |region| {
        if (!regionMappable(under_asan, region.asan_shadow_gap)) continue;
        const slice: [*]u8 = @ptrFromInt(region.base);
        @memset(slice[0..region.size], 0);
    }
}

pub fn reset() void {
    resetFor(false);
}

pub const ra8_fake_mmap_reset = reset;
