//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility exports and weak `@extern` log/barrier
//! fallbacks for `ra8_mpu`.
//!
//! W5C wiring note:
//! - In `build/workspace/simple_pkgs.zig` (`ra8_mpu` entry), wire `fw_core` and
//!   `ra8_hal` into `mod_deps` + `build_config` so `src/ra8_mpu.zig` re-exports
//!   `src/mpu.zig` directly without `@extern`, migrate
//!   `libs/hal/ra8_hal/src/boot/system_init.zig`, `examples/*`, and
//!   `tests/support/zig/mocks_part2_api.zig` to call `ra8_mpu` directly, then
//!   delete this file.

pub const ErrorLogFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8) void;
pub const BarrierFn = *const fn () void;

var error_log_hook: ?ErrorLogFn = null;
var dsb_hook: ?BarrierFn = null;
var isb_hook: ?BarrierFn = null;

pub fn setErrorLogHook(hook: ?ErrorLogFn) void {
    error_log_hook = hook;
}

pub fn setBarrierHooks(dsb_fn: ?BarrierFn, isb_fn: ?BarrierFn) void {
    dsb_hook = dsb_fn;
    isb_hook = isb_fn;
}

pub fn emitError(tag: [*:0]const u8, message: [*:0]const u8) void {
    if (error_log_hook) |hook| {
        hook(tag, message);
        return;
    }
    if (comptime !@import("builtin").is_test) {
        const sym = @extern(?*const fn ([*:0]const u8, [*:0]const u8) callconv(.c) void, .{
            .name = "ra8_log_emit_error",
            .linkage = .weak,
        });
        if (sym) |f| f(tag, message);
    }
}

pub fn offTargetDsb() void {
    if (dsb_hook) |hook| {
        hook();
        return;
    }
    if (comptime !@import("builtin").is_test) {
        const sym = @extern(?*const fn () callconv(.c) void, .{
            .name = "ra8_hw_dsb",
            .linkage = .weak,
        });
        if (sym) |f| f();
    }
}

pub fn offTargetIsb() void {
    if (isb_hook) |hook| {
        hook();
        return;
    }
    if (comptime !@import("builtin").is_test) {
        const sym = @extern(?*const fn () callconv(.c) void, .{
            .name = "ra8_hw_isb",
            .linkage = .weak,
        });
        if (sym) |f| f();
    }
}

pub fn Export(comptime mpu: type) type {
    return struct {
        pub export fn ra8_mpu_configure(cfg: ?*const mpu.Config) callconv(.c) u16 {
            return mpu.configure(cfg);
        }

        pub export fn ra8_mpu_enable() callconv(.c) u16 {
            return mpu.enable();
        }

        pub export fn ra8_mpu_disable() callconv(.c) u16 {
            return mpu.disable();
        }

        pub export fn ra8_mpu_set_region(region: u8, region_cfg: ?*const mpu.Region) callconv(.c) u16 {
            return mpu.setRegion(region, region_cfg);
        }

        pub export fn ra8_mpu_boot_map(out_count: ?*u8) callconv(.c) ?[*]const mpu.Region {
            return mpu.bootMap(out_count);
        }

        pub export fn ra8_mpu_apply_boot_map() callconv(.c) u16 {
            return mpu.applyBootMap();
        }

        pub export fn ra8_mpu_is_enabled() callconv(.c) u8 {
            return mpu.isEnabled();
        }
    };
}
