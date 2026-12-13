//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host apps (`apps/host/*`) and developer tools (`tools/*`) with standalone
//! `build.zig` graphs, aggregated under root `zig build tools` (RA8FW-1489).

const std = @import("std");

pub const step_name = "tools";
pub const step_description = "Build and test every host app and developer tool with a build.zig";

pub const ToolTarget = struct {
    name: []const u8,
    dir: []const u8,
};

pub const targets = [_]ToolTarget{
    .{ .name = "alphabet_soup", .dir = "apps/host/alphabet_soup" },
    .{ .name = "cbz2jof", .dir = "apps/host/cbz2jof" },
    .{ .name = "firmware_fingerprint", .dir = "apps/host/firmware_fingerprint" },
    .{ .name = "firmware_pipeline", .dir = "apps/host/firmware_pipeline" },
    .{ .name = "firmware_pipeline_zig", .dir = "apps/host/firmware_pipeline/zig" },
    .{ .name = "firmware_report", .dir = "apps/host/firmware_report" },
    .{ .name = "image_pyramid", .dir = "apps/host/image_pyramid" },
    .{ .name = "reg_gen", .dir = "apps/host/reg_gen" },
    .{ .name = "cache_bench", .dir = "tools/cache_bench" },
    .{ .name = "check_txm_module_relocs", .dir = "tools/check_txm_module_relocs" },
    .{ .name = "exfat_mkimage", .dir = "tools/exfat_mkimage" },
    .{ .name = "font_to_c", .dir = "tools/font_to_c" },
    .{ .name = "gen_jlink_w4", .dir = "tools/gen_jlink_w4" },
    .{ .name = "glyph_bench", .dir = "tools/glyph_bench" },
    .{ .name = "list_tests", .dir = "tools/list_tests" },
    .{ .name = "marian_zig_runner", .dir = "tools/marian_conv/zig_runner" },
    .{ .name = "merge_ihex", .dir = "tools/merge_ihex" },
    .{ .name = "mkbookimg", .dir = "tools/mkbookimg" },
    .{ .name = "mkfontimg", .dir = "tools/mkfontimg" },
    .{ .name = "rabook_imagepack", .dir = "tools/rabook_imagepack" },
    .{ .name = "rabook_viewer", .dir = "tools/rabook_viewer" },
    .{ .name = "reader_vmem", .dir = "tools/reader_vmem" },
    .{ .name = "roadmap_stats", .dir = "tools/roadmap_stats" },
    .{ .name = "translate_eval", .dir = "tools/translate_eval" },
    .{ .name = "translate_models", .dir = "tools/translate_models" },
    .{ .name = "zig_build", .dir = "tools/zig_build" },
};

pub fn add(
    b: *std.Build,
    tools_step: *std.Build.Step,
    tool_filter: ?[]const u8,
) void {
    var matched: usize = 0;
    var firmware_pipeline_step: ?*std.Build.Step = null;

    for (targets) |entry| {
        if (tool_filter) |wanted| {
            if (!std.mem.eql(u8, wanted, entry.name) and !std.mem.eql(u8, wanted, entry.dir)) {
                continue;
            }
        }
        matched += 1;

        const cmd = b.addSystemCommand(&.{ b.graph.zig_exe, "build", "install", "test" });
        cmd.setName(b.fmt("tools {s}", .{entry.dir}));
        cmd.setCwd(b.path(entry.dir));
        if (std.mem.eql(u8, entry.name, "firmware_pipeline")) {
            firmware_pipeline_step = &cmd.step;
        } else if (std.mem.eql(u8, entry.name, "firmware_pipeline_zig")) {
            if (firmware_pipeline_step) |dep_step| cmd.step.dependOn(dep_step);
        }
        tools_step.dependOn(&cmd.step);
    }

    if (tool_filter != null and matched == 0) {
        tools_step.dependOn(&b.addFail(b.fmt("ra8: -Dtool={s} is not in host_tools", .{tool_filter.?})).step);
    }
}
