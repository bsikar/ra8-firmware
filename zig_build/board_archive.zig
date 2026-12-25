//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static archive wiring for the selected board layer (`libs/ra8_board_*`) and
//! its RA8 chip adapters (`if_ra8_cgc`, `if_ra8_gpt`).
//!
//! Apps import the board's typed Zig facade natively via `@import("ra8_board")`
//! (wired in `cross_image_zig.zig`), while these static archives retain the
//! single-instance `export fn` backing symbols during Stage-2 migration and for
//! C-ABI runtime boundaries. Each archive is built for the consuming image's
//! CPU target (Cortex-M85 vs. Cortex-M33).

const std = @import("std");
const workspace = @import("workspace/all.zig");
const src_tree = @import("src_tree.zig");

/// `libs/boards/ra8_board_ek_ra8d2` -> `ra8_board_ek_ra8d2`. The directory basename
/// is the workspace dependency name and archive artifact name.
pub fn nameFor(board_dir: []const u8) []const u8 {
    return std.fs.path.basename(board_dir);
}

/// Whether this board layer ships a `build.zig` archive package.
pub fn has(b: *std.Build, board_dir: []const u8) bool {
    const build_file = b.fmt("{s}/build.zig", .{board_dir});
    return src_tree.exists(b, build_file);
}

/// The board archive for an image whose target the caller already resolved.
pub fn forTarget(
    b: *std.Build,
    board_dir: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const name = nameFor(board_dir);
    const dependency = workspace.dependency(b, name, .{
        .target = target,
        .optimize = optimize,
    });
    return dependency.artifact(name).getEmittedBin();
}

/// The RA8 chip clock adapter that resolves `fw_clock_ra8_iface` for the board
/// clock profile (`libs/hal/if_ra8_cgc`).
pub const chip_clock_adapter = "if_ra8_cgc";

/// Whether the chip clock adapter is present as a Zig package to link.
pub fn hasChipClockAdapter(b: *std.Build) bool {
    const build_file = b.fmt("libs/hal/{s}/build.zig", .{chip_clock_adapter});
    return src_tree.exists(b, build_file);
}

/// The chip clock adapter archive, built for the consuming image's target.
pub fn chipClockAdapterForTarget(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const dependency = workspace.dependency(b, chip_clock_adapter, .{
        .target = target,
        .optimize = optimize,
    });
    return dependency.artifact(chip_clock_adapter).getEmittedBin();
}

/// The RA8 chip GPT adapter that binds the board GPT profile (`libs/hal/if_ra8_gpt`).
pub const chip_gpt_adapter = "if_ra8_gpt";

/// Whether the chip GPT adapter is present as a Zig package to link.
pub fn hasChipGptAdapter(b: *std.Build) bool {
    const build_file = b.fmt("libs/hal/{s}/build.zig", .{chip_gpt_adapter});
    return src_tree.exists(b, build_file);
}

/// The chip GPT adapter archive, built for the consuming image's target.
pub fn chipGptAdapterForTarget(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) std.Build.LazyPath {
    const dependency = workspace.dependency(b, chip_gpt_adapter, .{
        .target = target,
        .optimize = optimize,
    });
    return dependency.artifact(chip_gpt_adapter).getEmittedBin();
}
