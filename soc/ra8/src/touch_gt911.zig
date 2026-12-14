//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `touch_gt911` peripheral register definitions and MMIO accessors.

pub const ra8_touch_gt911_addr_t = u8;
pub const k_ra8_touch_gt911_addr_low: ra8_touch_gt911_addr_t = 0x5D;
pub const k_ra8_touch_gt911_addr_high: ra8_touch_gt911_addr_t = 0x14;

pub const ra8_touch_gt911_reg_t = u16;
pub const k_ra8_touch_gt911_reg_command: ra8_touch_gt911_reg_t = 0x8040;
pub const k_ra8_touch_gt911_reg_config: ra8_touch_gt911_reg_t = 0x8047;
pub const k_ra8_touch_gt911_reg_product: ra8_touch_gt911_reg_t = 0x8140;
pub const k_ra8_touch_gt911_reg_firmware: ra8_touch_gt911_reg_t = 0x8144;
pub const k_ra8_touch_gt911_reg_xres: ra8_touch_gt911_reg_t = 0x8146;
pub const k_ra8_touch_gt911_reg_yres: ra8_touch_gt911_reg_t = 0x8148;
pub const k_ra8_touch_gt911_reg_status: ra8_touch_gt911_reg_t = 0x814E;
pub const k_ra8_touch_gt911_reg_point0: ra8_touch_gt911_reg_t = 0x814F;

pub const ra8_touch_gt911_cmd_t = u8;
pub const k_ra8_touch_gt911_cmd_clear_status: ra8_touch_gt911_cmd_t = 0x00;
pub const k_ra8_touch_gt911_cmd_software_reset: ra8_touch_gt911_cmd_t = 0x02;

pub const ra8_touch_gt911_status_mask_t = u8;
pub const k_ra8_touch_gt911_status_count_mask: ra8_touch_gt911_status_mask_t = 0x0F;
pub const k_ra8_touch_gt911_status_large_mask: ra8_touch_gt911_status_mask_t = 0x40;
pub const k_ra8_touch_gt911_status_ready_mask: ra8_touch_gt911_status_mask_t = 0x80;

pub const ra8_touch_gt911_geometry_t = u8;
pub const k_ra8_touch_gt911_max_points: ra8_touch_gt911_geometry_t = 5;
pub const k_ra8_touch_gt911_point_bytes: ra8_touch_gt911_geometry_t = 8;
pub const k_ra8_touch_gt911_id_bytes: ra8_touch_gt911_geometry_t = 4;
pub const k_ra8_touch_gt911_reg_ptr_bytes: ra8_touch_gt911_geometry_t = 2;

pub const ra8_touch_gt911_point_offset_t = u8;
pub const k_ra8_touch_gt911_point_off_track: ra8_touch_gt911_point_offset_t = 0;
pub const k_ra8_touch_gt911_point_off_x_lsb: ra8_touch_gt911_point_offset_t = 1;
pub const k_ra8_touch_gt911_point_off_x_msb: ra8_touch_gt911_point_offset_t = 2;
pub const k_ra8_touch_gt911_point_off_y_lsb: ra8_touch_gt911_point_offset_t = 3;
pub const k_ra8_touch_gt911_point_off_y_msb: ra8_touch_gt911_point_offset_t = 4;
pub const k_ra8_touch_gt911_point_off_size_lsb: ra8_touch_gt911_point_offset_t = 5;
pub const k_ra8_touch_gt911_point_off_size_msb: ra8_touch_gt911_point_offset_t = 6;
pub const k_ra8_touch_gt911_point_off_reserved: ra8_touch_gt911_point_offset_t = 7;
