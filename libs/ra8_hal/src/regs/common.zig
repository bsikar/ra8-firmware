//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `common` peripheral register definitions and MMIO accessors.

pub const ra8_port_t = u8;
pub const k_ra8_port_0: ra8_port_t = 0;
pub const k_ra8_port_1: ra8_port_t = 1;
pub const k_ra8_port_2: ra8_port_t = 2;
pub const k_ra8_port_3: ra8_port_t = 3;
pub const k_ra8_port_4: ra8_port_t = 4;
pub const k_ra8_port_5: ra8_port_t = 5;
pub const k_ra8_port_6: ra8_port_t = 6;
pub const k_ra8_port_7: ra8_port_t = 7;
pub const k_ra8_port_8: ra8_port_t = 8;
pub const k_ra8_port_9: ra8_port_t = 9;
pub const k_ra8_port_10: ra8_port_t = 10;
pub const k_ra8_port_11: ra8_port_t = 11;
pub const k_ra8_port_12: ra8_port_t = 12;
pub const k_ra8_port_13: ra8_port_t = 13;
pub const k_ra8_port_14: ra8_port_t = 14;
pub const k_ra8_port_count: ra8_port_t = 15;
pub const k_ra8_port_max: ra8_port_t = 14;

pub const ra8_pin_t = u8;
pub const k_ra8_pin_0: ra8_pin_t = 0;
pub const k_ra8_pin_1: ra8_pin_t = 1;
pub const k_ra8_pin_2: ra8_pin_t = 2;
pub const k_ra8_pin_3: ra8_pin_t = 3;
pub const k_ra8_pin_4: ra8_pin_t = 4;
pub const k_ra8_pin_5: ra8_pin_t = 5;
pub const k_ra8_pin_6: ra8_pin_t = 6;
pub const k_ra8_pin_7: ra8_pin_t = 7;
pub const k_ra8_pin_8: ra8_pin_t = 8;
pub const k_ra8_pin_9: ra8_pin_t = 9;
pub const k_ra8_pin_10: ra8_pin_t = 10;
pub const k_ra8_pin_11: ra8_pin_t = 11;
pub const k_ra8_pin_12: ra8_pin_t = 12;
pub const k_ra8_pin_13: ra8_pin_t = 13;
pub const k_ra8_pin_14: ra8_pin_t = 14;
pub const k_ra8_pin_15: ra8_pin_t = 15;
pub const k_ra8_pin_count: ra8_pin_t = 16;
pub const k_ra8_pin_max: ra8_pin_t = 15;

pub const ra8_port_pin_t = u16;
pub const k_ra8_pin_none: ra8_port_pin_t = 0xFFFF;
pub const k_ra8_pin_led1: ra8_port_pin_t = 0x0600;
pub const k_ra8_pin_led2: ra8_port_pin_t = 0x0303;
pub const k_ra8_pin_led3: ra8_port_pin_t = 0x0A07;
pub const k_ra8_pin_lcd_reset_l: ra8_port_pin_t = 0x0606;
pub const k_ra8_pin_lcd_blen: ra8_port_pin_t = 0x050E;

pub const ra8_pin_dir_t = u8;
pub const k_ra8_dir_input: ra8_pin_dir_t = 0;
pub const k_ra8_dir_output: ra8_pin_dir_t = 1;

pub const ra8_level_t = u8;
pub const k_ra8_level_low: ra8_level_t = 0;
pub const k_ra8_level_high: ra8_level_t = 1;

pub const ra8_pin_pull_t = u8;
pub const k_ra8_pull_none: ra8_pin_pull_t = 0;
pub const k_ra8_pull_up: ra8_pin_pull_t = 1;
pub const k_ra8_pull_down: ra8_pin_pull_t = 2;

pub const ra8_pin_drive_t = u8;
pub const k_ra8_drive_low: ra8_pin_drive_t = 0;
pub const k_ra8_drive_medium: ra8_pin_drive_t = 1;
pub const k_ra8_drive_high: ra8_pin_drive_t = 2;
pub const k_ra8_drive_highest: ra8_pin_drive_t = 3;
