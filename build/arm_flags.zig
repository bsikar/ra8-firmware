//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Cortex-M85 / Cortex-M33 target queries, linker flags, and TrustZone flags.

const std = @import("std");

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

pub const cpu_select_flags = [_][]const u8{
    "-mcpu=cortex-m85",
    "-mthumb",
    "-mfloat-abi=hard",
    "-mfpu=fpv5-sp-d16",
};

pub const cpu_flags = cpu_select_flags ++ [_][]const u8{
    "-fdata-sections",
    "-ffunction-sections",
};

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

pub const pinned_arm_gcc_versions = [_][]const u8{ "15.2", "13.3" };

pub fn isPinnedArmGccVersion(version: []const u8) bool {
    for (pinned_arm_gcc_versions) |prefix| {
        if (std.mem.startsWith(u8, version, prefix)) {
            if (version.len == prefix.len or version[prefix.len] == '.') return true;
        }
    }
    return false;
}

pub const global_defines = [_][]const u8{"-DRA8_FREESTANDING"};
pub const production_define = "-DRA8_PRODUCTION_BUILD";
const global_defines_production = [_][]const u8{ "-DRA8_FREESTANDING", production_define };

pub fn globalDefines(production_build: bool) []const []const u8 {
    return if (production_build) &global_defines_production else &global_defines;
}

pub const link_flags = [_][]const u8{
    "-nostdlib",
    "-Wl,--gc-sections",
    "-Wl,-z,noexecstack",
    "-Wl,--print-memory-usage",
};

pub const trust_zone = struct {
    pub const define = "-DRA8_TRUSTZONE_ENABLED=1";
    pub const cmse = "-mcmse";
};
