//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig GT911 external capacitive touch controller register definitions.

pub const addr_low: u8 = 0x5D;
pub const addr_high: u8 = 0x14;

pub const reg_command: u16 = 0x8040;
pub const reg_config: u16 = 0x8047;
pub const reg_product: u16 = 0x8140;
pub const reg_firmware: u16 = 0x8144;
pub const reg_xres: u16 = 0x8146;
pub const reg_yres: u16 = 0x8148;
pub const reg_status: u16 = 0x814E;
pub const reg_point0: u16 = 0x814F;

pub const cmd_clear_status: u8 = 0x00;
pub const cmd_software_reset: u8 = 0x02;

pub const status_count_mask: u8 = 0x0F;
pub const status_large_mask: u8 = 0x40;
pub const status_ready_mask: u8 = 0x80;

pub const max_points: u8 = 5;
pub const point_bytes: u8 = 8;
pub const id_bytes: u8 = 4;
pub const reg_ptr_bytes: u8 = 2;

pub const point_off_track: u8 = 0;
pub const point_off_x_lsb: u8 = 1;
pub const point_off_x_msb: u8 = 2;
pub const point_off_y_lsb: u8 = 3;
pub const point_off_y_msb: u8 = 4;
pub const point_off_size_lsb: u8 = 5;
pub const point_off_size_msb: u8 = 6;
pub const point_off_reserved: u8 = 7;

// Compatibility aliases for external callers outside `libs/hal/*`.
pub const k_ra8_touch_gt911_addr_low = addr_low;
pub const k_ra8_touch_gt911_addr_high = addr_high;
pub const k_ra8_touch_gt911_reg_command = reg_command;
pub const k_ra8_touch_gt911_reg_config = reg_config;
pub const k_ra8_touch_gt911_reg_product = reg_product;
pub const k_ra8_touch_gt911_reg_firmware = reg_firmware;
pub const k_ra8_touch_gt911_reg_xres = reg_xres;
pub const k_ra8_touch_gt911_reg_yres = reg_yres;
pub const k_ra8_touch_gt911_reg_status = reg_status;
pub const k_ra8_touch_gt911_reg_point0 = reg_point0;
pub const k_ra8_touch_gt911_cmd_clear_status = cmd_clear_status;
pub const k_ra8_touch_gt911_cmd_software_reset = cmd_software_reset;
pub const k_ra8_touch_gt911_status_count_mask = status_count_mask;
pub const k_ra8_touch_gt911_status_large_mask = status_large_mask;
pub const k_ra8_touch_gt911_status_ready_mask = status_ready_mask;
pub const k_ra8_touch_gt911_max_points = max_points;
pub const k_ra8_touch_gt911_point_bytes = point_bytes;
pub const k_ra8_touch_gt911_id_bytes = id_bytes;
pub const k_ra8_touch_gt911_reg_ptr_bytes = reg_ptr_bytes;
pub const k_ra8_touch_gt911_point_off_track = point_off_track;
pub const k_ra8_touch_gt911_point_off_x_lsb = point_off_x_lsb;
pub const k_ra8_touch_gt911_point_off_x_msb = point_off_x_msb;
pub const k_ra8_touch_gt911_point_off_y_lsb = point_off_y_lsb;
pub const k_ra8_touch_gt911_point_off_y_msb = point_off_y_msb;
pub const k_ra8_touch_gt911_point_off_size_lsb = point_off_size_lsb;
pub const k_ra8_touch_gt911_point_off_size_msb = point_off_size_msb;
pub const k_ra8_touch_gt911_point_off_reserved = point_off_reserved;
