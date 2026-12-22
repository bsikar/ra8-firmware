//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_mpu` (zero `export fn` emissions).

pub const internal = @import("internal/root.zig");
pub const Region = internal.Region;
pub const Config = internal.Config;

pub const abi = struct {
    pub extern fn ra8_mpu_configure(cfg: ?*const Config) callconv(.c) u16;
    pub extern fn ra8_mpu_enable() callconv(.c) u16;
    pub extern fn ra8_mpu_disable() callconv(.c) u16;
    pub extern fn ra8_mpu_set_region(region: u8, region_cfg: ?*const Region) callconv(.c) u16;
    pub extern fn ra8_mpu_boot_map(out_count: ?*u8) callconv(.c) ?[*]const Region;
    pub extern fn ra8_mpu_apply_boot_map() callconv(.c) u16;
    pub extern fn ra8_mpu_is_enabled() callconv(.c) u8;
};
