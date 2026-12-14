// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared fixture constants and flash model reset for `ra8_xspi*` tests.

pub const k_test_xspi_bad_instance: u8 = 99;
pub const k_test_xspi_valid_inst0: u8 = 0;
pub const k_test_xspi_valid_inst1: u8 = 1;
pub const k_test_xspi_too_many: u8 = 20;

pub const k_test_xspi_flash_addr_start: u32 = 0;
pub const k_test_xspi_flash_addr_middle: u32 = 128;
pub const k_test_xspi_flash_addr_pagetail: u32 = 250;
pub const k_test_xspi_flash_addr_overflow: u32 = 0x10000000;
pub const k_test_xspi_flash_addr_near_top: u32 = 0xFFFFF8;
pub const k_test_xspi_len_zero: u32 = 0;
pub const k_test_xspi_len_small: u32 = 16;
pub const k_test_xspi_len_multipage: u32 = 320;
pub const k_test_xspi_len_too_big: u32 = 8192;
pub const k_test_xspi_expected_jedec: u32 = 0x9D5A1A;
pub const k_test_xspi_expected_status: u8 = 0x02;
pub const k_test_xspi_wip_busy_polls: u32 = 3;
pub const k_test_xspi_nth_wren: u32 = 0;
pub const k_test_xspi_nth_pp_or_se: u32 = 1;
pub const k_test_xspi_nth_rdsr: u32 = 2;

pub fn prepFlash(comptime C: type) void {
    C.ra8_fake_mmap_reset();
    C.ra8_fake_mmio_reset();
    C.ra8_fake_xspi_flash_install();
}
