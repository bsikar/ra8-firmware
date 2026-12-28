//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig module facade for `ra8_mpu` (zero `export fn` / `extern fn` emissions).
//! W5C wiring note: wire `fw_core`, `ra8_hal`, and `build_config` into `ra8_mpu`
//! `mod_deps` in `build/workspace/simple_pkgs.zig` to import `mpu.zig` directly.

pub const internal = @import("internal/root.zig");
pub const Region = internal.Region;
pub const Config = internal.Config;

pub const abi = struct {
    pub fn ra8_mpu_configure(cfg: ?*const Config) u16 {
        return @extern(*const fn (?*const Config) callconv(.c) u16, .{ .name = "ra8_mpu_configure" })(cfg);
    }

    pub fn ra8_mpu_enable() u16 {
        return @extern(*const fn () callconv(.c) u16, .{ .name = "ra8_mpu_enable" })();
    }

    pub fn ra8_mpu_disable() u16 {
        return @extern(*const fn () callconv(.c) u16, .{ .name = "ra8_mpu_disable" })();
    }

    pub fn ra8_mpu_set_region(region: u8, region_cfg: ?*const Region) u16 {
        return @extern(*const fn (u8, ?*const Region) callconv(.c) u16, .{ .name = "ra8_mpu_set_region" })(region, region_cfg);
    }

    pub fn ra8_mpu_boot_map(out_count: ?*u8) ?[*]const Region {
        return @extern(*const fn (?*u8) callconv(.c) ?[*]const Region, .{ .name = "ra8_mpu_boot_map" })(out_count);
    }

    pub fn ra8_mpu_apply_boot_map() u16 {
        return @extern(*const fn () callconv(.c) u16, .{ .name = "ra8_mpu_apply_boot_map" })();
    }

    pub fn ra8_mpu_is_enabled() u8 {
        return @extern(*const fn () callconv(.c) u8, .{ .name = "ra8_mpu_is_enabled" })();
    }
};
