//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Target cores and ROPI/RWPI flags for native Zig + LLVM + LLD RMOD
//! relocatable RTOS modules.

const std = @import("std");
const arm_flags = @import("arm_flags.zig");
const lld_toolchain = @import("lld_toolchain.zig");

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

    pub fn rtCpu(core: Core) lld_toolchain.Cpu {
        return switch (core) {
            .cortex_m85 => .cortex_m85,
            .cortex_m33 => .cortex_m33,
        };
    }

    pub fn cpuTargetArg(core: Core) []const u8 {
        return switch (core) {
            .cortex_m85 => "-mcpu=cortex_m85+fp_armv8d16sp+mve_fp-lob",
            .cortex_m33 => lld_toolchain.cpuTargetArg(.cortex_m33),
        };
    }

    /// Native ARMv8-M Zig target query for LLVM IR emission.
    pub fn zigQuery(core: Core) std.Target.Query {
        var q = arm_flags.hardFloatQuery(switch (core) {
            .cortex_m85 => &std.Target.arm.cpu.cortex_m85,
            .cortex_m33 => &std.Target.arm.cpu.cortex_m33,
        }, null);
        if (core == .cortex_m85) {
            q.cpu_features_add.addFeature(@backingInt(std.Target.arm.Feature.mve_fp));
        }
        return q;
    }
};

/// Position-independent read-only (PC-relative) and read-write (r9 static-base)
/// codegen flags for LLVM ARMv8-M lowering of RMOD modules.
pub const ropi_rwpi_flags = [_][]const u8{
    "-target",
    "thumb-freestanding-eabihf",
    "-Os",
    "-fropi",
    "-frwpi",
    "-fno-unwind-tables",
    "-ffunction-sections",
    "-fdata-sections",
};
