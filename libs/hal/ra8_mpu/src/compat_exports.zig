//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility exports for `ra8_mpu` (needed by
//! `tests/support/zig/*`, `ra8_hal/src/boot/system_init.zig`, and C-ABI
//! callers until W5B/W5C completes direct Zig migration).

const drv = @import("mpu_driver.zig");

pub export fn ra8_mpu_configure(cfg: ?*const drv.Config) callconv(.c) u16 {
    return drv.configure(cfg);
}

pub export fn ra8_mpu_enable() callconv(.c) u16 {
    return drv.enable();
}

pub export fn ra8_mpu_disable() callconv(.c) u16 {
    return drv.disable();
}

pub export fn ra8_mpu_set_region(region: u8, region_cfg: ?*const drv.Region) callconv(.c) u16 {
    return drv.setRegion(region, region_cfg);
}

pub export fn ra8_mpu_boot_map(out_count: ?*u8) callconv(.c) ?[*]const drv.Region {
    return drv.bootMap(out_count);
}

pub export fn ra8_mpu_apply_boot_map() callconv(.c) u16 {
    return drv.applyBootMap();
}

pub export fn ra8_mpu_is_enabled() callconv(.c) u8 {
    return drv.isEnabled();
}
