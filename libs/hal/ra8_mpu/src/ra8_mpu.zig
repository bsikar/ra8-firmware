//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig module facade for `ra8_mpu` (zero `export fn`, zero `extern fn`).

pub const internal = @import("internal/root.zig");
const mpu = @import("mpu.zig");

pub const MmioBus = mpu.MmioBus;
pub const Region = mpu.Region;
pub const Config = mpu.Config;
pub const BootProfile = mpu.BootProfile;
pub const MpuError = mpu.MpuError;
pub const Driver = mpu.Driver;
pub const setErrorLogHook = mpu.setErrorLogHook;
pub const setBarrierHooks = mpu.setBarrierHooks;

pub const configure = mpu.configure;
pub const enable = mpu.enable;
pub const disable = mpu.disable;
pub const setRegion = mpu.setRegion;
pub const bootMap = mpu.bootMap;
pub const bootMapFor = mpu.bootMapFor;
pub const applyBootMap = mpu.applyBootMap;
pub const applyBootMapFor = mpu.applyBootMapFor;
pub const isEnabled = mpu.isEnabled;

pub const abi = struct {
    pub const ra8_mpu_configure = mpu.configure;
    pub const ra8_mpu_enable = mpu.enable;
    pub const ra8_mpu_disable = mpu.disable;
    pub const ra8_mpu_set_region = mpu.setRegion;
    pub const ra8_mpu_boot_map = mpu.bootMap;
    pub const ra8_mpu_boot_map_for = mpu.bootMapFor;
    pub const ra8_mpu_apply_boot_map = mpu.applyBootMap;
    pub const ra8_mpu_apply_boot_map_for = mpu.applyBootMapFor;
    pub const ra8_mpu_is_enabled = mpu.isEnabled;
};
