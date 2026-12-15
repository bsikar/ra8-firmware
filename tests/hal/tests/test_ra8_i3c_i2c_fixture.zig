// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Named addresses, payloads, channels, and budgets for IIC_B tests.

pub const k_ra8_i3c_i2c_test_target: u8 = 0x50;
pub const k_ra8_i3c_i2c_test_byte_a: u8 = 0xA5;
pub const k_ra8_i3c_i2c_test_byte_b: u8 = 0x5A;
pub const k_ra8_i3c_i2c_test_byte_c: u8 = 0x33;
pub const k_ra8_i3c_i2c_test_rx_byte: u8 = 0xC3;
pub const k_ra8_i3c_i2c_test_addr_w: u8 = k_ra8_i3c_i2c_test_target << 1;
pub const k_ra8_i3c_i2c_test_addr_r: u8 = (k_ra8_i3c_i2c_test_target << 1) | 1;

pub const k_ra8_i3c_i2c_test_ch_zero: u8 = 0;
pub const k_ra8_i3c_i2c_test_ch_oor: u8 = 1;
pub const k_ra8_i3c_i2c_test_ch_huge: u8 = 200;

pub const k_ra8_i3c_i2c_test_long_len: u32 = 1000000;
