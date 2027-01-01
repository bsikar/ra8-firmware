//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! What an RTOS module is built with and for: the Arm GNU toolchain, by
//! path, and the two cores.
//!
//! Normal firmware builds use Zig 0.17.0 + LLD (`-Dtoolchain=zigcc`).
//! Only the optional `rtos-module-check` relocation probe requires Arm GNU GCC
//! 13.3+ because `-msingle-pic-base` / `-mno-pic-data-is-text-relative` are
//! GCC-only flags not supported by Clang / `zig cc`.
//!
//! When `-Darm-gnu-toolchain=<dir>` is omitted, `findGnu` resolves
//! `arm-none-eabi-gcc` from `PATH` first and then checks common `/opt` install
//! paths.

const std = @import("std");
const arm_flags = @import("arm_flags.zig");
const cpu1_image = @import("cpu1_image.zig");
const cross_build = @import("cross_build.zig");
const src_tree = @import("src_tree.zig");

/// Optional fallback search directories when `arm-none-eabi-gcc` is not on PATH
/// and `-Darm-gnu-toolchain` was not specified.
pub const fallback_toolchain_dirs = [_][]const u8{
    "/opt/arm-gnu-toolchain-15.2/bin",
    "/opt/arm-gnu-toolchain-13.3/bin",
};
pub const toolchain_option = "arm-gnu-toolchain";

/// The tools this recipe drives, each by its full path.
pub const Gnu = struct {
    gcc: []const u8,
    ar: []const u8,
    objcopy: []const u8,
};

fn gnuInDir(b: *std.Build, dir: []const u8) ?Gnu {
    const gcc = b.pathJoin(&.{ dir, "arm-none-eabi-gcc" });
    if (!src_tree.existsOutside(b, gcc)) return null;
    return .{
        .gcc = gcc,
        .ar = b.pathJoin(&.{ dir, "arm-none-eabi-ar" }),
        .objcopy = b.pathJoin(&.{ dir, "arm-none-eabi-objcopy" }),
    };
}

/// Resolve the Arm GNU toolchain from explicit `dir`, else `PATH`, else `/opt`
/// fallbacks; returns null when unavailable.
pub fn findGnu(b: *std.Build, explicit_dir: ?[]const u8) ?Gnu {
    if (explicit_dir) |dir| return gnuInDir(b, dir);
    if (cross_build.findProgram(b, "arm-none-eabi-gcc")) |gcc| {
        const dir = std.fs.path.dirname(gcc) orelse return null;
        return .{
            .gcc = gcc,
            .ar = b.pathJoin(&.{ dir, "arm-none-eabi-ar" }),
            .objcopy = b.pathJoin(&.{ dir, "arm-none-eabi-objcopy" }),
        };
    }
    for (fallback_toolchain_dirs) |dir| {
        if (gnuInDir(b, dir)) |gnu| return gnu;
    }
    return null;
}

/// The two cores a module can be built for.
pub const Core = enum {
    cortex_m85,
    cortex_m33,

    pub fn suffix(core: Core) []const u8 {
        return switch (core) {
            .cortex_m85 => "m85",
            .cortex_m33 => "m33",
        };
    }

    /// What gcc is told to select the core. The M33 set leaves out the
    /// options of `cpu1_image.target_flags` that are not about the CPU.
    pub fn cpuFlags(core: Core) []const []const u8 {
        return switch (core) {
            .cortex_m85 => &arm_flags.cpu_select_flags,
            .cortex_m33 => cpu1_image.target_flags[0..m33_cpu_flag_count],
        };
    }

    /// The target Zig emits C for.
    pub fn zigQuery(core: Core) std.Target.Query {
        return arm_flags.hardFloatQuery(switch (core) {
            .cortex_m85 => &std.Target.arm.cpu.cortex_m85,
            .cortex_m33 => &std.Target.arm.cpu.cortex_m33,
        }, .c);
    }
};

/// `-mcpu`, `-mthumb`, `-mfloat-abi` and `-mfpu`, the first four of
/// `cpu1_image.target_flags`.
const m33_cpu_flag_count = 4;

/// What every generated C unit is compiled with after the CPU selection and
/// before the module flags: optimised for size, no hosted library assumed.
pub const c_flags = [_][]const u8{ "-Os", "-ffreestanding", "-fno-builtin" };

/// Position independent code, data through r9, no PLT, for relocatable RMOD modules.
pub const pic_flags = [_][]const u8{
    "-fpic",
    "-fno-plt",
    "-mno-pic-data-is-text-relative",
    "-msingle-pic-base",
};
