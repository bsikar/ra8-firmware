//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `touch_gt911` peripheral register definitions and MMIO accessors.

pub const Ra8TouchGt911Addr = u8;
pub const k_ra8_touch_gt911_addr_low: Ra8TouchGt911Addr = 0x5D;
pub const k_ra8_touch_gt911_addr_high: Ra8TouchGt911Addr = 0x14;

pub const Ra8TouchGt911Reg = u16;
pub const k_ra8_touch_gt911_reg_command: Ra8TouchGt911Reg = 0x8040;
pub const k_ra8_touch_gt911_reg_config: Ra8TouchGt911Reg = 0x8047;
pub const k_ra8_touch_gt911_reg_product: Ra8TouchGt911Reg = 0x8140;
pub const k_ra8_touch_gt911_reg_firmware: Ra8TouchGt911Reg = 0x8144;
pub const k_ra8_touch_gt911_reg_xres: Ra8TouchGt911Reg = 0x8146;
pub const k_ra8_touch_gt911_reg_yres: Ra8TouchGt911Reg = 0x8148;
pub const k_ra8_touch_gt911_reg_status: Ra8TouchGt911Reg = 0x814E;
pub const k_ra8_touch_gt911_reg_point0: Ra8TouchGt911Reg = 0x814F;

pub const Ra8TouchGt911Cmd = u8;
pub const k_ra8_touch_gt911_cmd_clear_status: Ra8TouchGt911Cmd = 0x00;
pub const k_ra8_touch_gt911_cmd_software_reset: Ra8TouchGt911Cmd = 0x02;

pub const Ra8TouchGt911StatusMask = u8;
pub const k_ra8_touch_gt911_status_count_mask: Ra8TouchGt911StatusMask = 0x0F;
pub const k_ra8_touch_gt911_status_large_mask: Ra8TouchGt911StatusMask = 0x40;
pub const k_ra8_touch_gt911_status_ready_mask: Ra8TouchGt911StatusMask = 0x80;

pub const Ra8TouchGt911Geometry = u8;
pub const k_ra8_touch_gt911_max_points: Ra8TouchGt911Geometry = 5;
pub const k_ra8_touch_gt911_point_bytes: Ra8TouchGt911Geometry = 8;
pub const k_ra8_touch_gt911_id_bytes: Ra8TouchGt911Geometry = 4;
pub const k_ra8_touch_gt911_reg_ptr_bytes: Ra8TouchGt911Geometry = 2;

pub const Ra8TouchGt911PointOffset = u8;
pub const k_ra8_touch_gt911_point_off_track: Ra8TouchGt911PointOffset = 0;
pub const k_ra8_touch_gt911_point_off_x_lsb: Ra8TouchGt911PointOffset = 1;
pub const k_ra8_touch_gt911_point_off_x_msb: Ra8TouchGt911PointOffset = 2;
pub const k_ra8_touch_gt911_point_off_y_lsb: Ra8TouchGt911PointOffset = 3;
pub const k_ra8_touch_gt911_point_off_y_msb: Ra8TouchGt911PointOffset = 4;
pub const k_ra8_touch_gt911_point_off_size_lsb: Ra8TouchGt911PointOffset = 5;
pub const k_ra8_touch_gt911_point_off_size_msb: Ra8TouchGt911PointOffset = 6;
pub const k_ra8_touch_gt911_point_off_reserved: Ra8TouchGt911PointOffset = 7;
