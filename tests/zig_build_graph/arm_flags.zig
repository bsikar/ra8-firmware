//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! What a cross configure hands each kind of translation unit, and what
//! TrustZone adds on top.
//!
//! Extracted from build.zig because the root build file sits at the 1000-line
//! ceiling scripts/checks/check_file_size.py holds every Zig source to, and
//! this is the coherent piece: the FLAG sets, as opposed to the source-set
//! rules in cross_sources.zig and the step wiring that stays in build.zig.
//! Every set in here was measured from a real configure's own
//! compile_commands.json rather than read off a listfile, because CMake
//! composes a command line out of four scopes (toolchain file, directory,
//! target, source) and the listfile shows you only one of them at a time.

const std = @import("std");
const CrossApp = @import("cross_sources.zig").CrossApp;

pub const global_flags = cpu_flags ++ debug_flags ++ [_][]const u8{"-std=gnu2x"};

/// Single-precision VFPv5-SP-D16 query for thumb-freestanding-eabihf. In Zig
/// 0.17.0 neither `cortex_m85` nor `cortex_m33` enables `fp_armv8d16sp` by
/// default, so `.eabihf` without it emits GPR `f32` calling convention while
/// tagging `Tag_ABI_VFP_args=VFP`, mismatching GCC `-mfloat-abi=hard
/// -mfpu=fpv5-sp-d16`.
pub fn hardFloatQuery(
    cpu_model: *const std.Target.Cpu.Model,
    ofmt: ?std.Target.ObjectFormat,
) std.Target.Query {
    return .{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = cpu_model },
        .cpu_features_add = std.Target.arm.featureSet(&.{.fp_armv8d16sp}),
        .ofmt = ofmt,
    };
}

pub const cpu_flags = cpu_select_flags ++ [_][]const u8{
    "-fdata-sections",
    "-ffunction-sections",
};

pub const cpu_select_flags = [_][]const u8{
    "-mcpu=cortex-m85",
    "-mthumb",
    "-mfloat-abi=hard",
    "-mfpu=fpv5-sp-d16",
};

pub const asm_flags = cpu_select_flags ++ [_][]const u8{"-g3"};

pub const m33_cpu_select_flags = [_][]const u8{
    "-mcpu=cortex-m33",
    "-mthumb",
    "-mfloat-abi=hard",
    "-mfpu=fpv5-sp-d16",
};
pub const m33_cpu_flags = m33_cpu_select_flags ++ [_][]const u8{
    "-fdata-sections",
    "-ffunction-sections",
};
pub const m33_asm_flags = m33_cpu_select_flags ++ [_][]const u8{"-g3"};

pub const pinned_arm_gcc_versions = [_][]const u8{ "15.2", "13.3" };

/// True when `version` (e.g. `15.2.1` or `13.3.1`) matches a pinned Arm GNU Toolchain.
pub fn isPinnedArmGccVersion(version: []const u8) bool {
    for (pinned_arm_gcc_versions) |prefix| {
        if (std.mem.startsWith(u8, version, prefix)) {
            if (version.len == prefix.len or version[prefix.len] == '.') return true;
        }
    }
    return false;
}

pub const ra8p1_dp_fpu = struct {
    pub const flag = "-mfpu=fpv5-d16";
    pub const define = "-DRA8_FPU_DP_ENABLED";
};

pub const global_defines = [_][]const u8{"-DRA8_FREESTANDING"};
pub const production_define = "-DRA8_PRODUCTION_BUILD";
const global_defines_production = [_][]const u8{ "-DRA8_FREESTANDING", production_define };

/// Return directory-scope defines for normal or production (`-Dproduction-build`) builds.
pub fn globalDefines(production_build: bool) []const []const u8 {
    return if (production_build) &global_defines_production else &global_defines;
}

pub const debug_flags = [_][]const u8{ "-O0", "-g3", "-DDEBUG" };

pub const dialect_flags = [_][]const u8{
    "-std=gnu2x",
    "-DRA8_FREESTANDING",
};

pub const target_dialect_flags = [_][]const u8{
    "-ffreestanding",
    "-fshort-enums",
};

pub const cxx_dialect_flags = [_][]const u8{
    "-std=c++17",
    "-fno-rtti",
    "-fno-exceptions",
    "-fno-threadsafe-statics",
    "-fno-use-cxa-atexit",
};

pub const cxx_warning_flags = [_][]const u8{
    "-Wall",
    "-Wextra",
    "-Werror",
    "-Wconversion",
    "-Wcast-qual",
    "-Wcast-align",
    "-Wdouble-promotion",
    "-Wformat=2",
    "-Wpointer-arith",
    "-Wshadow",
    "-Wundef",
    "-Wvla",
    "-Wwrite-strings",
};

pub const warning_flags = [_][]const u8{
    "-Wall",
    "-Wextra",
    "-Werror",
    "-Wconversion",
    "-Wcast-qual",
    "-Wcast-align",
    "-Wdouble-promotion",
    "-Wformat=2",
    "-Wpointer-arith",
    "-Wshadow",
    "-Wundef",
    "-Wvla",
    "-Wwrite-strings",
    "-Wbad-function-cast",
    "-Wmissing-declarations",
    "-Wmissing-prototypes",
    "-Wnested-externs",
    "-Wold-style-definition",
    "-Wredundant-decls",
    "-Wstrict-prototypes",
    "-Wduplicated-branches",
    "-Wduplicated-cond",
    "-Wformat-overflow=2",
    "-Wformat-truncation=2",
    "-Wlogical-op",
};

pub fn warningFlags(allocator: std.mem.Allocator, app: CrossApp) []const []const u8 {
    return warningFlagsForStack(allocator, app.stack_bytes);
}

pub fn warningFlagsForStack(allocator: std.mem.Allocator, stack_bytes: u32) []const []const u8 {
    var flags: std.ArrayList([]const u8) = .empty;
    flags.appendSlice(allocator, &warning_flags) catch @panic("OOM");
    const gate = std.fmt.allocPrint(allocator, "-Wstack-usage={d}", .{stack_bytes}) catch @panic("OOM");
    flags.append(allocator, gate) catch @panic("OOM");
    flags.append(allocator, "-fstack-usage") catch @panic("OOM");
    return flags.toOwnedSlice(allocator) catch @panic("OOM");
}

/// Link flags from the toolchain file: no hosted runtime, prune unused
/// sections, mark non-executable stack (suppresses GNU ld 15.2's stderr warning
/// on libgcc `_dvmd_tls.o` and Zig Step.Run's failed-command stderr banner), and
/// report the region usage the map file details.
pub const link_flags = [_][]const u8{
    "-nostdlib",
    "-Wl,--gc-sections",
    "-Wl,-z,noexecstack",
    "-Wl,--print-memory-usage",
};

/// What `RA8_TRUSTZONE_ENABLE` adds, and where.
///
/// `define` lands with the directory-scope defines, immediately after
/// RA8_FREESTANDING, and gates the SAU programming and the secure-side entry
/// points in first-party headers.
pub const trust_zone = struct {
    pub const define = "-DRA8_TRUSTZONE_ENABLE";
    pub const cmse = "-mcmse";
    pub const implib_flag = "-Wl,--cmse-implib";
    pub const out_implib_prefix = "-Wl,--out-implib=";
};

pub fn hasWarningDemotion(flags: []const []const u8) bool {
    for (flags) |flag| {
        if (std.mem.eql(u8, flag, "-Wno-error")) return true;
        if (std.mem.startsWith(u8, flag, "-Wno-error=")) return true;
    }
    return false;
}

test "trustzone flags are the two GCC spells them, not an approximation" {
    try std.testing.expectEqualStrings("-DRA8_TRUSTZONE_ENABLE", trust_zone.define);
    try std.testing.expectEqualStrings("-mcmse", trust_zone.cmse);
}
