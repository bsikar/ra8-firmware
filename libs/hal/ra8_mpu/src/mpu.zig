//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig archive root for `ra8_mpu`. Core driver logic lives in
//! `mpu_driver.zig` (zero `export fn`); temporary C-ABI compatibility exports
//! are isolated in `compat_exports.zig`.

const drv = @import("mpu_driver.zig");
const compat = @import("compat_exports.zig");

pub const MmioBus = drv.MmioBus;
pub const Region = drv.Region;
pub const Config = drv.Config;
pub const MpuError = drv.MpuError;
pub const Regs = drv.Regs;
pub const Driver = drv.Driver;
pub const core_base_addr = drv.core_base_addr;
pub const shcsr_addr = drv.shcsr_addr;
pub const shcsr_memfaultena = drv.shcsr_memfaultena;
pub const testRegs = drv.testRegs;
pub const testShcsr = drv.testShcsr;
pub const setErrorLogHook = drv.setErrorLogHook;
pub const setBarrierHooks = drv.setBarrierHooks;

pub const configure = drv.configure;
pub const enable = drv.enable;
pub const disable = drv.disable;
pub const setRegion = drv.setRegion;
pub const bootMap = drv.bootMap;
pub const applyBootMap = drv.applyBootMap;
pub const isEnabled = drv.isEnabled;

pub const ra8_mpu_configure = compat.ra8_mpu_configure;
pub const ra8_mpu_enable = compat.ra8_mpu_enable;
pub const ra8_mpu_disable = compat.ra8_mpu_disable;
pub const ra8_mpu_set_region = compat.ra8_mpu_set_region;
pub const ra8_mpu_boot_map = compat.ra8_mpu_boot_map;
pub const ra8_mpu_apply_boot_map = compat.ra8_mpu_apply_boot_map;
pub const ra8_mpu_is_enabled = compat.ra8_mpu_is_enabled;

comptime {
    _ = compat;
}

test {
    _ = drv;
}
